<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class HealthTest extends TestCase
{
    use RefreshDatabase;

    public function test_health_answers_200_when_the_database_works(): void
    {
        $this->getJson('/health')
            ->assertOk()
            ->assertJson(['status' => 'ok', 'db' => 'ok']);
    }

    public function test_health_does_not_start_a_session(): void
    {
        $this->getJson('/health')->assertCookieMissing(config('session.cookie'));
    }
}
