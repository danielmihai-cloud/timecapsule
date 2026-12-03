<?php

/*
|--------------------------------------------------------------------------
| TimeCapsule settings
|--------------------------------------------------------------------------
|
| Everything the app needs comes from environment variables (.env), so the
| same code runs on a laptop, in Docker and on a server.
| Read these values with config('timecapsule.xxx'), never with env() directly:
| after "php artisan config:cache" env() returns null outside config files.
|
*/

$uploadDir = env('UPLOAD_DIR');

return [

    // false = no login at all: every visitor is the built-in "Guest" user (id 1).
    'auth_enabled' => (bool) env('AUTH_ENABLED', true),

    // How long the fake "email sending" takes when a capsule is created (imitates a slow SMTP server).
    'mail_delay_seconds' => (int) env('MAIL_DELAY_SECONDS', 3),

    // ARN of the Amazon SNS topic that receives the application events (docs/events.md).
    // Empty = no AWS: the web request sends the old simulated email itself.
    'events_topic_arn' => env('EVENTS_TOPIC_ARN'),

    // Amazon SES: the verified sender address of the real emails and an optional configuration set
    // (delivery, bounce and complaint metrics). Empty address = no real emails.
    'ses_from' => env('SES_FROM_ADDRESS'),
    'ses_configuration_set' => env('SES_CONFIGURATION_SET'),

    'aws_region' => env('AWS_REGION', 'eu-central-1'),

    // Version of the running code: the tag of the container image (short commit hash), set at build time.
    // "dev" = not built from a commit (local run).
    'version' => env('APP_VERSION', 'dev'),

    // Folder on the local disk where uploaded attachments are saved.
    // Empty = storage/app/uploads. A relative path is relative to the project folder.
    'upload_dir' => match (true) {
        empty($uploadDir) => storage_path('app/uploads'),
        // Absolute: "/var/uploads" (Linux, macOS) or "C:\\uploads" (Windows).
        (bool) preg_match('#^([A-Za-z]:)?[\\\\/]#', $uploadDir) => $uploadDir,
        default => base_path($uploadDir),
    },

    // Maximum attachment size in megabytes.
    // PHP's own limits (upload_max_filesize / post_max_size in php.ini) must be a bit larger.
    'max_upload_mb' => (int) env('MAX_UPLOAD_MB', 5),

];
