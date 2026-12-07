# The official Drupal image (core from drupal/recommended-project, PHP 8.4, Apache), pinned
# to a release. The wrapper adds Drush and the Postgres client, reads every setting from
# Railway variables, installs the site from the CLI on the first boot with a generated admin
# password (the web installer is never reachable), and keeps uploads, private files and
# config sync on the volume. Code stays in the image, so an upgrade is a redeploy.
FROM drupal:11.4.14-php8.4-apache-trixie

RUN set -eux; \
	apt-get update; \
	apt-get install -y --no-install-recommends postgresql-client; \
	rm -rf /var/lib/apt/lists/*

# Drush runs the install, database updates and cache rebuilds. Extra modules and themes go
# in modules.txt (composer package names, one per line), so a fork can add them to the image.
COPY modules.txt /tmp/modules.txt
RUN set -eux; \
	cd /opt/drupal; \
	extra="$(grep -v -e '^#' -e '^[[:space:]]*$' /tmp/modules.txt || true)"; \
	COMPOSER_HOME=/tmp/composer composer require --no-interaction --no-progress --update-with-dependencies drush/drush:^13 $extra; \
	rm -rf /tmp/composer /tmp/modules.txt; \
	head -1 vendor/drush/drush/drush | grep -q php; php vendor/drush/drush/drush --version

COPY settings.php /opt/drupal/web/sites/default/settings.php
RUN set -eux; \
	php -l /opt/drupal/web/sites/default/settings.php; \
	chmod 444 /opt/drupal/web/sites/default/settings.php; \
	mkdir -p /opt/drupal/data; \
	rm -rf /opt/drupal/web/sites/default/files; \
	ln -s /opt/drupal/data/files /opt/drupal/web/sites/default/files

# Drupal's recommended PHP settings; uploads up to 64 MB.
RUN printf '%s\n' 'memory_limit = 256M' 'upload_max_filesize = 64M' 'post_max_size = 64M' \
		'max_execution_time = 120' 'expose_php = Off' 'opcache.max_accelerated_files = 20000' \
		'opcache.interned_strings_buffer = 16' \
	> /usr/local/etc/php/conf.d/railway.ini

# Apache on Railway's $PORT, IPv6 and IPv4. Errors go to stdout: Railway paints all of
# stderr red, including Apache's startup notices.
ENV PORT=8080
RUN set -eux; \
	printf 'Listen [::]:${PORT}\nListen 0.0.0.0:${PORT}\n' > /etc/apache2/ports.conf; \
	ln -sfT /dev/stdout /var/log/apache2/error.log; \
	sed -i 's/^ServerTokens OS/ServerTokens Prod/; s/^ServerSignature On/ServerSignature Off/' /etc/apache2/conf-available/security.conf; \
	mkdir -p /usr/local/share/railway; \
	echo ok > /usr/local/share/railway/healthz; \
	a2enmod remoteip headers >/dev/null
COPY drupal.conf /etc/apache2/sites-available/000-default.conf
COPY notice.conf /etc/apache2/notice.conf

COPY --chmod=0755 railway-entrypoint.sh /railway-entrypoint.sh
WORKDIR /opt/drupal
ENTRYPOINT ["/railway-entrypoint.sh"]
# The PHP image stops Apache with SIGWINCH; the entrypoint handles SIGTERM, which is also
# what Railway sends.
STOPSIGNAL SIGTERM
