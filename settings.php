<?php

/**
 * Drupal settings for Railway. Everything comes from service variables, so this file is
 * part of the image and never changes at runtime. Put local overrides in
 * /opt/drupal/data/settings.local.php (on the volume); it is read last.
 */

$databases['default']['default'] = [
  'driver' => 'pgsql',
  'namespace' => 'Drupal\\pgsql\\Driver\\Database\\pgsql',
  'autoload' => 'core/modules/pgsql/src/Driver/Database/pgsql/',
  'database' => getenv('PGDATABASE') ?: 'railway',
  'username' => getenv('PGUSER') ?: 'postgres',
  'password' => getenv('PGPASSWORD') ?: '',
  'host' => getenv('PGHOST') ?: 'localhost',
  'port' => getenv('PGPORT') ?: '5432',
  'prefix' => '',
];

$settings['hash_salt'] = getenv('DRUPAL_HASH_SALT') ?: '';
$settings['config_sync_directory'] = '/opt/drupal/data/config/sync';
$settings['file_private_path'] = '/opt/drupal/data/private';
$settings['file_temp_path'] = '/tmp';
$settings['update_free_access'] = FALSE;
// Keep browsers' HTML5 form checks on (today's behaviour; Drupal 12 changes the default).
$settings['enable_html5_validation'] = TRUE;
$settings['allow_authorize_operations'] = FALSE;
$settings['file_scan_ignore_directories'] = ['node_modules', 'bower_components'];
$settings['entity_update_batch_size'] = 50;
$settings['entity_update_backup'] = TRUE;
$settings['migrate_node_migrate_type_classic'] = FALSE;

// Host names the site answers to: the Railway domain, plus any custom domains listed in
// DRUPAL_TRUSTED_HOSTS (comma-separated). Other Host headers get a 400.
$hosts = array_filter(array_map('trim', explode(',', (getenv('RAILWAY_PUBLIC_DOMAIN') ?: '') . ',' . (getenv('DRUPAL_TRUSTED_HOSTS') ?: ''))));
$settings['trusted_host_patterns'] = ['^localhost$', '^127\.0\.0\.1$'];
foreach ($hosts as $host) {
  $settings['trusted_host_patterns'][] = '^' . preg_quote(strtolower($host)) . '$';
}

// Outgoing email: DRUPAL_MAILER_DSN, e.g. smtp://user:pass@smtp.example.com:587, goes to
// core's Symfony Mailer. Without it Drupal uses PHP mail(), which has no mail server here.
if ($dsn = getenv('DRUPAL_MAILER_DSN')) {
  $parts = parse_url($dsn);
  if ($parts && !empty($parts['scheme']) && !empty($parts['host'])) {
    $config['system.mail']['interface']['default'] = 'symfony_mailer';
    $config['system.mail']['mailer_dsn'] = [
      'scheme' => $parts['scheme'],
      'host' => $parts['host'],
      'user' => isset($parts['user']) ? urldecode($parts['user']) : NULL,
      'password' => isset($parts['pass']) ? urldecode($parts['pass']) : NULL,
      'port' => $parts['port'] ?? NULL,
      'options' => [],
    ];
  }
}

if (file_exists('/opt/drupal/data/settings.local.php')) {
  include '/opt/drupal/data/settings.local.php';
}
