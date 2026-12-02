<?php

namespace App\Console\Commands;

use App\Services\CapsuleOpener;
use Illuminate\Console\Command;

/**
 * Local development only: opens due capsules by hand (php artisan capsules:open).
 * In AWS capsules are opened by the Lambda function timecapsule-dev-opener once a minute.
 */
class OpenDueCapsules extends Command
{
    protected $signature = 'capsules:open';

    protected $description = 'Open capsules whose open time has passed (local development; in AWS a Lambda function does this)';

    public function handle(CapsuleOpener $opener): int
    {
        $this->info('Opened capsules: '.$opener->openDue());

        return self::SUCCESS;
    }
}
