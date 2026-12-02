<?php

namespace Tests\Unit;

use App\Models\Capsule;
use App\Services\SesMailer;
use Aws\CommandInterface;
use Aws\Result;
use Aws\SesV2\SesV2Client;
use GuzzleHttp\Promise\Create;
use Psr\Http\Message\RequestInterface;
use Tests\TestCase;

class SesMailerTest extends TestCase
{
    private function capsule(): Capsule
    {
        $capsule = new Capsule([
            'user_id' => 7,
            'title' => "Letter to\nmyself",
            'message' => 'dear-me-private-words',
            'open_at' => '2026-12-10 09:00:00',
            'file_path' => 'private-file.png',
        ]);
        $capsule->id = 42;

        return $capsule;
    }

    private function client(?CommandInterface &$captured): SesV2Client
    {
        return new SesV2Client([
            'version' => 'latest',
            'region' => 'eu-central-1',
            'credentials' => ['key' => 'test', 'secret' => 'test'],
            'handler' => function (CommandInterface $command, RequestInterface $request) use (&$captured) {
                $captured = $command;

                return Create::promiseFor(new Result(['MessageId' => 'test-id']));
            },
        ]);
    }

    public function test_sealed_email_has_title_and_open_time_but_not_the_secret_content(): void
    {
        config(['timecapsule.ses_from' => 'sender@example.com', 'timecapsule.ses_configuration_set' => 'tc-set']);

        $captured = null;
        $mailer = new SesMailer($this->client($captured));
        $this->assertTrue($mailer->enabled());
        $mailer->capsuleSealed($this->capsule(), 'friend@example.com');

        $this->assertSame('TimeCapsule <sender@example.com>', $captured['FromEmailAddress']);
        $this->assertSame(['friend@example.com'], $captured['Destination']['ToAddresses']);
        $this->assertSame('tc-set', $captured['ConfigurationSetName']);
        $this->assertSame('capsule.sealed', $captured['EmailTags'][0]['Value']);
        // A line break in the title must not reach the subject line.
        $this->assertSame('Capsule "Letter to myself" is sealed', $captured['Content']['Simple']['Subject']['Data']);

        $body = $captured['Content']['Simple']['Body']['Text']['Data'];
        $this->assertStringContainsString('10 Dec 2026, 09:00 UTC', $body);
        $all = json_encode($captured->toArray());
        $this->assertStringNotContainsString('dear-me-private-words', $all);
        $this->assertStringNotContainsString('private-file.png', $all);
    }

    public function test_configuration_set_is_optional(): void
    {
        config(['timecapsule.ses_from' => 'sender@example.com', 'timecapsule.ses_configuration_set' => null]);

        $captured = null;
        (new SesMailer($this->client($captured)))->capsuleSealed($this->capsule(), 'friend@example.com');

        $this->assertArrayNotHasKey('ConfigurationSetName', $captured->toArray());
    }

    public function test_ses_is_disabled_without_a_sender_address(): void
    {
        config(['timecapsule.ses_from' => null]);

        $this->assertFalse((new SesMailer)->enabled());
    }
}
