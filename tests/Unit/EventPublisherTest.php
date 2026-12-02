<?php

namespace Tests\Unit;

use App\Models\Capsule;
use App\Services\EventPublisher;
use Aws\CommandInterface;
use Aws\Result;
use Aws\Sns\SnsClient;
use GuzzleHttp\Promise\Create;
use Psr\Http\Message\RequestInterface;
use Tests\TestCase;

class EventPublisherTest extends TestCase
{
    public function test_capsule_sealed_publishes_event_without_the_secret_content(): void
    {
        config(['timecapsule.events_topic_arn' => 'arn:aws:sns:eu-central-1:111111111111:test-events']);

        $captured = null;
        $sns = new SnsClient([
            'version' => 'latest',
            'region' => 'eu-central-1',
            'credentials' => ['key' => 'test', 'secret' => 'test'],
            'handler' => function (CommandInterface $command, RequestInterface $request) use (&$captured) {
                $captured = $command;

                return Create::promiseFor(new Result([]));
            },
        ]);

        $capsule = new Capsule([
            'user_id' => 7,
            'title' => 'Letter to myself',
            'message' => 'the secret text',
            'open_at' => '2026-12-10 09:00:00',
            'file_path' => 'secret-file.png',
        ]);
        $capsule->id = 42;

        $publisher = new EventPublisher($sns);
        $this->assertTrue($publisher->enabled());
        $publisher->capsuleSealed($capsule, 'friend@example.com');

        $this->assertSame('arn:aws:sns:eu-central-1:111111111111:test-events', $captured['TopicArn']);
        $this->assertSame('capsule.sealed', $captured['MessageAttributes']['event']['StringValue']);

        $event = json_decode($captured['Message'], true);
        $this->assertSame('capsule.sealed', $event['event']);
        $this->assertSame(42, $event['capsuleId']);
        $this->assertSame('friend@example.com', $event['recipient']);
        $this->assertSame('2026-12-10T09:00:00Z', $event['openAt']);
        $this->assertArrayNotHasKey('message', $event);
        $this->assertArrayNotHasKey('file_path', $event);
        $this->assertStringNotContainsString('secret', $captured['Message']);
    }

    public function test_events_are_disabled_without_a_topic(): void
    {
        config(['timecapsule.events_topic_arn' => null]);

        $this->assertFalse((new EventPublisher)->enabled());
    }
}
