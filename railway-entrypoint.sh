#!/bin/bash
# Railway entrypoint for Drupal: checks the settings, installs the site from the CLI on the
# first boot with a generated admin password (before Apache opens, so nobody else can claim
# it), applies database updates when the image brings a new release, sizes Apache from the
# plan's memory, then serves.
set -uo pipefail
log() { echo "railway: $*"; }

# Railway flattens the image layers, which brings back the mpm_event links the PHP image
# deleted, and Apache then refuses to start: "AH00534: More than one MPM loaded".
rm -f /etc/apache2/mods-enabled/mpm_event.* /etc/apache2/mods-enabled/mpm_worker.*

case "${PORT:-}" in
'' | *[!0-9]*) export PORT=8080 ;;
esac

# Anything that would crash-loop or run unprotected gets this page instead: the deploy
# stays up and the owner can read why. Nothing in the database or on the volume is touched.
notice() {
	local title=$1 body=$2
	log "$title. $body" | sed 's/<[^>]*>//g'
	mkdir -p /tmp/notice
	cat >/tmp/notice/index.html <<PAGE
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Drupal: ${title}</title>
<body style="font:16px/1.5 system-ui,sans-serif;max-width:40em;margin:4em auto;padding:0 1em">
<h1>${title}</h1>
<p>${body}</p>
<p>Drupal was not started, and the database and the volume are untouched.</p>
</body>
PAGE
	cp /etc/apache2/notice.conf /etc/apache2/sites-available/000-default.conf
	exec apache2-foreground
}

data=/opt/drupal/data
if [ -n "${RAILWAY_ENVIRONMENT:-}" ] && [ "${VOLUME_CHECK:-true}" != false ] \
	&& ! awk -v d="$data" '$2 == d { found = 1 } END { exit !found }' /proc/self/mounts; then
	notice "Attach a volume at $data" "Drupal keeps uploaded files, private files and config exports under <code>$data</code>, and this service has no volume there, so they would be lost at the next redeploy. Right-click the service on the Railway canvas, choose <b>Attach volume</b>, set the mount path to <code>$data</code>, and redeploy. (<code>VOLUME_CHECK=false</code> skips this check.)"
fi

salt="${DRUPAL_HASH_SALT:-}"
if [ ${#salt} -lt 32 ]; then
	notice "Set DRUPAL_HASH_SALT" "The service variable <b>DRUPAL_HASH_SALT</b> is empty or shorter than 32 characters. Drupal signs logins, password-reset links and forms with it. Set it to a long random value (the template generates one) and redeploy. Changing it later signs everyone out."
fi

for v in PGHOST PGUSER PGPASSWORD PGDATABASE; do
	if [ -z "${!v:-}" ]; then
		notice "Connect the database" "The service variable <b>$v</b> is empty. The template wires <code>PGHOST</code>, <code>PGPORT</code>, <code>PGUSER</code>, <code>PGPASSWORD</code> and <code>PGDATABASE</code> to its Postgres service (<code>\${{Postgres.PGHOST}}</code> and so on). Set them back and redeploy."
	fi
done

# Railway mounts the volume owned by root; Apache runs as www-data.
mkdir -p "$data/files" "$data/private" "$data/config/sync"
chown www-data: "$data" "$data/files" "$data/private" "$data/config" "$data/config/sync"

# On a fresh deploy Postgres may still be initializing. psql reads the PG* variables.
q() { psql -qtAX -v ON_ERROR_STOP=1 -c "$1"; }
for i in $(seq 150); do
	q 'select 1' >/dev/null 2>&1 && break
	if [ "$i" = 150 ]; then log "database at $PGHOST not reachable after 5 minutes; restarting"; exit 1; fi
	sleep 2
done

# Drush runs as Apache's user so the files it creates stay writable for the site.
drush() { (cd /opt/drupal && HOME=/tmp/drush runuser -u www-data -- php -d memory_limit=512M vendor/drush/drush/drush.php "$@"); }
mkdir -p /tmp/drush && chown www-data: /tmp/drush

# Drupal records the end of an install as install_task = done in its state. Tables without
# it are an install that was cut short (a redeploy during the first boot): no content yet,
# so clear them and start over.
installed=$(q "select to_regclass('public.key_value') is not null")
if [ "$installed" = t ]; then
	done_=$(q "select count(*) from key_value where collection = 'state' and name = 'install_task' and convert_from(value, 'UTF8') like '%\"done\"%'")
	if [ "$done_" = 0 ]; then
		log "an earlier install did not finish; clearing its tables and starting over"
		q "select format('drop table if exists public.%I cascade;', tablename) from pg_tables where schemaname = 'public'" \
			| psql -q -v ON_ERROR_STOP=1 >/dev/null
		installed=f
	fi
fi

if [ "$installed" != t ]; then
	pass="${DRUPAL_ADMIN_PASSWORD:-}"
	if [ ${#pass} -lt 12 ]; then
		notice "Set DRUPAL_ADMIN_PASSWORD" "The service variable <b>DRUPAL_ADMIN_PASSWORD</b> is empty or shorter than 12 characters. It becomes the password of the first administrator when the site is installed. Set a long one (the template generates one) and redeploy."
	fi
	# Core needs the pg_trgm extension on PostgreSQL; the template's user is the superuser.
	PGOPTIONS='-c client_min_messages=warning' q 'create extension if not exists pg_trgm' >/dev/null
	log "first boot: installing Drupal ${DRUPAL_VERSION} (a minute or two)"
	if ! drush site:install "${DRUPAL_PROFILE:-standard}" -y \
		--site-name="${DRUPAL_SITE_NAME:-Drupal}" \
		--site-mail="${DRUPAL_ADMIN_EMAIL:-admin@example.com}" \
		--account-name="${DRUPAL_ADMIN_USER:-admin}" \
		--account-mail="${DRUPAL_ADMIN_EMAIL:-admin@example.com}" \
		--account-pass="$pass" \
		--locale="${DRUPAL_LOCALE:-en}" 2>&1 | grep -v -e '^ *\[notice\] Performed install task' ; then
		:
	fi
	if [ "$(q "select count(*) from key_value where collection = 'state' and name = 'install_task' and convert_from(value, 'UTF8') like '%\"done\"%'" 2>/dev/null)" != 1 ]; then
		notice "The install did not finish" "Drupal's installer stopped before the end; the deploy logs show why. Redeploy to try again: an unfinished install is cleared first."
	fi
	# Since Drupal 11.3 the Standard profile ships no content types: core adds them as
	# recipes. Apply the ones the old Standard install had (Basic page, Article with tags,
	# images and comments), or the list in DRUPAL_RECIPES ("none" skips them).
	recipes="${DRUPAL_RECIPES:-page_content_type article_tags article_comment}"
	if [ "$recipes" != none ]; then
		for r in $recipes; do
			case "$r" in */*) path=$r ;; *) path=core/recipes/$r ;; esac
			log "applying recipe $path"
			drush recipe "$path" 2>&1 | grep -v -e '^ *$' | tail -n 3 || true
		done
		drush cache:rebuild >/dev/null 2>&1 || true
	fi
	# Only the admin creates accounts (the standard profile lets visitors register and wait
	# for approval, which invites spam sign-ups).
	drush config:set user.settings register admin_only -y >/dev/null
	log "installed; sign in at /user/login as ${DRUPAL_ADMIN_USER:-admin} with DRUPAL_ADMIN_PASSWORD"
else
	# A new release in the image: apply its database updates before serving it.
	log "applying any pending database updates"
	drush updatedb -y 2>&1 | grep -v -e '^ *$' | tail -n 20
	drush cache:rebuild >/dev/null 2>&1 || true
fi

# Prefork runs one process per concurrent request and a Drupal page takes 30-60 MB of PHP
# memory. Budget 64 MB a worker after 192 MB for Apache and OPcache, sized from the plan's
# memory limit (Railway sets the cgroup limit to it), never from the host's CPU count.
mem=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
[ "$mem" = max ] && mem=$((8 << 30))
workers=$(( (mem / 1048576 - 192) / 64 ))
workers=${DRUPAL_APACHE_WORKERS:-$(( workers < 3 ? 3 : workers > 64 ? 64 : workers ))}
printf '<IfModule mpm_prefork_module>\n\tMaxRequestWorkers %s\n\tServerLimit %s\n\tStartServers 2\n\tMinSpareServers 1\n\tMaxSpareServers 3\n\tMaxConnectionsPerChild 500\n</IfModule>\n' "$workers" "$workers" \
	> /etc/apache2/conf-enabled/zz-workers.conf
log "Drupal ${DRUPAL_VERSION} is up; Apache with up to $workers workers"

trap 'kill $(jobs -p) 2>/dev/null; wait; exit 0' TERM INT
apache2-foreground &
wait -n
exit 1
