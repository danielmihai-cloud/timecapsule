<?php

namespace App\Services;

use App\Models\Capsule;
use Aws\SesV2\SesV2Client;

/**
 * Sends the real "capsule sealed" email through Amazon SES (API v2).
 *
 * The web request calls it after the capsule is saved. If SES fails (no permission, identity not
 * verified, quota), the caller reports it and the capsule stays sealed: nothing else depends on SES.
 * Credentials come from the IAM role of the task (policy timecapsule-dev-app-ses allows
 * ses:SendEmail only from the one verified address SES_FROM_ADDRESS). The text never contains
 * the message or the attachment of the capsule, only its title and the opening time.
 */
class SesMailer
{
    public function __construct(private ?SesV2Client $ses = null) {}

    /** False when SES_FROM_ADDRESS is empty (local development, no real emails). */
    public function enabled(): bool
    {
        return (bool) config('timecapsule.ses_from');
    }

    public function capsuleSealed(Capsule $capsule, string $recipient): void
    {
        $from = config('timecapsule.ses_from');
        $title = trim(preg_replace('/\s+/', ' ', (string) $capsule->title));
        $openAt = $capsule->open_at->copy()->utc()->format('j M Y, H:i').' UTC';

        $args = [
            'FromEmailAddress' => "TimeCapsule <{$from}>",
            'Destination' => ['ToAddresses' => [$recipient]],
            'Content' => ['Simple' => [
                'Subject' => ['Data' => "Capsule \"{$title}\" is sealed", 'Charset' => 'UTF-8'],
                'Body' => ['Text' => [
                    'Data' => "Hello!\n\nA time capsule \"{$title}\" was sealed for you.\n"
                        ."It will open on {$openAt}. Until then its content stays secret.\n\n"
                        ."TimeCapsule (version ".config('timecapsule.version').')',
                    'Charset' => 'UTF-8',
                ]],
            ]],
            // The tag shows up in the SES metrics, so sealed-capsule emails can be told apart later.
            'EmailTags' => [['Name' => 'event', 'Value' => 'capsule.sealed']],
        ];

        // The configuration set sends the delivery, bounce and complaint counters to CloudWatch.
        if ($set = config('timecapsule.ses_configuration_set')) {
            $args['ConfigurationSetName'] = $set;
        }

        $this->client()->sendEmail($args);
    }

    private function client(): SesV2Client
    {
        return $this->ses ??= new SesV2Client([
            'version' => 'latest',
            'region' => config('timecapsule.aws_region'),
            // The user waits for this call, so it must not hang.
            'http' => ['connect_timeout' => 2, 'timeout' => 5],
            'retries' => 1,
        ]);
    }
}
