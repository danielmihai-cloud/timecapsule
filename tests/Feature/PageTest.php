<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PageTest extends TestCase
{
    use RefreshDatabase;

    public function test_guest_is_sent_to_the_login_page(): void
    {
        $this->get('/capsules/new')->assertRedirect('/login');
    }

    public function test_login_page_shows_the_version_of_the_image_in_the_footer(): void
    {
        config(['timecapsule.version' => 'abc1234']);

        $this->get('/login')
            ->assertOk()
            ->assertSee('Served by', false)
            ->assertSee('Version: <code>abc1234</code>', false);
    }
}
