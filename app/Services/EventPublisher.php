<?php

namespace App\Services;

use App\Models\Capsule;
use Aws\Sns\SnsClient;
use Illuminate\Support\Str;

/**
 * Publishes application events to the Amazon SNS topic EVENTS_TOPIC_ARN (format: docs/events.md).
 *
 * The web server only publishes the event and answers the user at once; the email is written
 * later by the Lambda function timecapsule-dev-mailer. Credentials come from the IAM role of the
 * server (policy timecapsule-dev-app-events allows sns:Publish to this one topic).
 */
class EventPublisher
{
    public function __construct(private ?SnsClient $sns = null) {}

    /** False when EVENTS_TOPIC_ARN is empty (local development without AWS). */
    public function enabled(): bool
    {
        return (bool) config('timecapsule.events_topic_arn');
    }

    public function capsuleSealed(Capsule $capsule, string $recipient): void
    {
        $this->publish('capsule.sealed', [
            'capsuleId' => $capsule->id,
            'userId' => $capsule->user_id,
            'recipient' => $recipient,
            'title' => $capsule->title,
            'openAt' => $capsule->open_at->copy()->utc()->format('Y-m-d\TH:i:s\Z'),
        ]);
    }

    /** Wraps the payload in the common envelope (event, version, eventId, occurredAt). */
    public function envelope(string $type, array $payload): array
    {
        return [
            'event' => $type,
            'version' => 1,
            'eventId' => (string) Str::uuid(),
            'occurredAt' => now()->utc()->format('Y-m-d\TH:i:s\Z'),
        ] + $payload;
    }

    private function publish(string $type, array $payload): void
    {
        $this->client()->publish([
            'TopicArn' => config('timecapsule.events_topic_arn'),
            'Message' => json_encode($this->envelope($type, $payload), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
            // The attribute lets subscribers filter by event type without reading the body.
            'MessageAttributes' => ['event' => ['DataType' => 'String', 'StringValue' => $type]],
        ]);
    }

    private function client(): SnsClient
    {
        return $this->sns ??= new SnsClient([
            'version' => 'latest',
            'region' => config('timecapsule.aws_region'),
        ]);
    }
}
