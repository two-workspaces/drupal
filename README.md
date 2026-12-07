# Deploy and Host Drupal on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/drupal?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=drupal)

[Drupal](https://git.drupalcode.org/project/drupal) is the open-source content management system behind government, university, media and company sites: structured content types, fine-grained roles and permissions, multilingual sites, views and a REST/JSON:API out of the box. This template runs Drupal 11 (the official image, pinned) with its own PostgreSQL database. The site is installed for you on the first boot, and uploads are kept on a volume.

## About Hosting Drupal

- **Installed and locked before it opens.** On the first boot the site is installed from the command line with Drush, before the web server starts. The first administrator gets the generated `DRUPAL_ADMIN_PASSWORD`. The web installer is never reachable, and new accounts are created only by an administrator (the standard profile would let visitors sign up for approval).
- **Two services.** Drupal on Apache with PHP 8.4, and Railway's PostgreSQL. Uploaded files, private files and config exports are kept in `/opt/drupal/data`, which is a Railway volume. The code stays in the image, so an upgrade is a redeploy, and pending database updates run on the next boot.
- **Sized for the plan.** Apache's worker count follows the service's memory limit, so the site runs within the 0.5 GB Free plan limit.
- **A clear page instead of a crash loop.** If the volume is missing, a secret is too short or the database isn't wired, the service shows a page that says what to fix and touches nothing.

## Common Use Cases

- Organisation, university and government websites with many editors and roles
- Content-heavy sites: news, magazines, documentation, knowledge bases
- Multilingual sites, with core's translation modules
- A headless CMS that serves content to a separate frontend over JSON:API or REST

## Dependencies for Drupal Hosting

- PostgreSQL (included)

### Deployment Dependencies

- [Drupal source (drupal.org GitLab)](https://git.drupalcode.org/project/drupal)
- [Official Drupal Docker image](https://hub.docker.com/_/drupal)
- [Drupal user guide](https://www.drupal.org/docs/user_guide/en/index.html)
- [Template source on GitHub](https://github.com/two-workspaces/drupal)

### Implementation Details

**Sign in.** Wait for the first deploy to finish (the install takes a minute or two), open the service's domain and go to `/user/login`. The username is `admin` (`DRUPAL_ADMIN_USER`) and the password is `DRUPAL_ADMIN_PASSWORD` from the Drupal service's **Variables** tab. Change it in Drupal afterwards: editing the variable later has no effect.

**Content types.** Since Drupal 11.3 the Standard install comes without content types, and core adds them as recipes. This template applies the Basic page, Article (with tags and image) and Article comments recipes at install, so the site starts the way older Drupal sites did. Set `DRUPAL_RECIPES` before the first deploy to choose others from `core/recipes` (for example `page_content_type editorial_workflow`), or `none`.

**Custom domain.** Add it to the service in Railway, then list it in `DRUPAL_TRUSTED_HOSTS` (comma-separated, e.g. `example.com,www.example.com`) and redeploy. Drupal answers any other Host with a 400.

**Email.** Set `DRUPAL_MAILER_DSN` to an SMTP address such as `smtp://user:password@smtp.example.com:587` (URL-encode special characters in the password) to send password resets and notifications through core's mailer. Without it the site sends no email. Railway opens outbound SMTP on the Pro plan only; on Free, Trial and Hobby, send through an email provider's Drupal module that uses its HTTPS API (add it in `modules.txt`, below).

**Modules and themes.** Drupal installs extra modules with Composer, and anything added to a running container is lost at the next redeploy. To add some, eject the template's repo to your own GitHub (the service's **Settings > Source**), list the Composer packages in `modules.txt` (for example `drupal/admin_toolbar` or `drupal/pathauto`), and push. Then enable them under **Extend**.

**Settings.** `/opt/drupal/data/settings.local.php` on the volume is read after the template's settings, for anything the variables don't cover.

Notes and limits:

- Back up the Postgres database and the volume before upgrades: Railway volumes aren't a portable backup.
- Each template update pins a newer Drupal 11 release. Database updates run automatically on the next boot.
- Cron runs through core's Automated Cron (on page visits, every three hours by default).
- Drupal is GPL-2.0-or-later. This template's wrapper files are MIT.

## Why Deploy Drupal on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying Drupal on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.
