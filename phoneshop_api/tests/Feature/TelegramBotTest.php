<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Notice;
use App\Models\Order;
use App\Models\Product;
use App\Models\Setting;
use App\Models\User;
use App\Services\TelegramBot;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class TelegramBotTest extends TestCase
{
    use RefreshDatabase;

    private User $buyer;

    private User $admin;

    private Product $phone;

    private array $updates = [];

    protected function setUp(): void
    {
        parent::setUp();
        config(['shop.telegram_bot.token' => 'TEST:token', 'shop.telegram_bot.username' => 'ps168_bot']);
        $category = Category::firstOrCreate(['name' => 'Smartphone']);
        $this->phone = Product::create(['category_id' => $category->id, 'name' => 'iPhone 17', 'brand' => 'Apple', 'price' => 999, 'stock' => 5]);
        $this->buyer = User::create(['name' => 'Dara', 'email' => 'dara@example.com', 'password' => 'secret123', 'role' => 'user']);
        $this->admin = User::create(['name' => 'Boss', 'email' => 'boss@example.com', 'password' => 'secret123', 'role' => 'admin']);
        Http::fake(function (Request $request) {
            if (str_ends_with($request->url(), '/getUpdates')) {
                return Http::response(['ok' => true, 'result' => $this->updates]);
            }

            return Http::response(['ok' => true, 'result' => ['message_id' => 1]]);
        });
    }

    // Texts the bot sent, as [chat_id, text]
    private function sent(): array
    {
        return collect(Http::recorded())
            ->filter(fn ($pair) => str_ends_with($pair[0]->url(), '/sendMessage'))
            ->map(fn ($pair) => [(string) $pair[0]['chat_id'], $pair[0]['text']])
            ->values()->all();
    }

    private function pressStart(string $chat, string $text): void
    {
        $this->updates = [['update_id' => 500 + count($this->updates), 'message' => ['chat' => ['id' => (int) $chat], 'text' => $text]]];
        Cache::forget('telegram_poll_lock');
        TelegramBot::poll();
    }

    private function connect(User $user, string $chat): void
    {
        $code = $this->actingAs($user)->postJson('/api/telegram/link')->assertOk()->json('code');
        $this->pressStart($chat, "/start $code");
    }

    public function test_the_link_connects_the_account_once_and_expires(): void
    {
        $link = $this->actingAs($this->buyer)->postJson('/api/telegram/link')->assertOk()->json();
        $this->assertSame("https://t.me/ps168_bot?start={$link['code']}", $link['url']);

        $this->actingAs($this->buyer)->getJson('/api/telegram')->assertJson(['enabled' => true, 'connected' => false]);
        $this->pressStart('7001', "/start {$link['code']}");
        $this->assertSame('7001', $this->buyer->fresh()->telegram_chat_id);
        $this->actingAs($this->buyer)->getJson('/api/telegram/check')->assertJson(['connected' => true]);
        $this->assertStringContainsString('បានភ្ជាប់', $this->sent()[0][1]);

        // Used: someone else pressing the same link connects nothing
        $this->pressStart('7002', "/start {$link['code']}");
        $this->assertSame(1, User::whereNotNull('telegram_chat_id')->count());
        $this->assertStringContainsString('ផុតកំណត់', $this->sent()[1][1]);

        // Expired
        $late = $this->actingAs($this->admin)->postJson('/api/telegram/link')->json('code');
        $this->travel(16)->minutes();
        $this->pressStart('7003', "/start $late");
        $this->assertNull($this->admin->fresh()->telegram_chat_id);
    }

    public function test_updates_are_read_once(): void
    {
        $this->pressStart('7001', 'hello');
        $this->assertSame('501', Setting::text('telegram_offset'));
        Cache::forget('telegram_poll_lock');
        TelegramBot::poll();
        $getUpdates = collect(Http::recorded())->filter(fn ($p) => str_ends_with($p[0]->url(), '/getUpdates'))->last();
        $this->assertSame(501, $getUpdates[0]['offset']);
    }

    public function test_the_team_hears_about_orders_payments_refunds_and_low_stock(): void
    {
        $this->connect($this->admin, '9001');
        Http::fake(fn () => Http::response(['ok' => true, 'result' => []]));

        $id = $this->actingAs($this->buyer)->postJson('/api/orders', [
            'items' => [['product_id' => $this->phone->id, 'qty' => 3]], 'payment_method' => 'cod',
            'customer_name' => 'Dara', 'customer_email' => 'dara@example.com', 'phone' => '012', 'address' => 'Phnom Penh',
        ])->assertCreated()->json('id');
        $order = Order::find($id);

        $texts = collect($this->sent())->where(0, '9001')->pluck(1);
        $this->assertTrue($texts->contains(fn ($t) => str_contains($t, 'Order ថ្មី') && str_contains($t, 'iPhone 17') && str_contains($t, '×3')));
        // 5 → 2: below the line of 3, said once
        $this->assertTrue($texts->contains(fn ($t) => str_contains($t, 'ស្តុកជិតអស់') && str_contains($t, 'នៅសល់ 2')));

        $order->update(['payment_status' => 'paid']);
        $this->assertTrue(collect($this->sent())->pluck(1)->contains(fn ($t) => str_contains($t, 'បានទទួលប្រាក់')));

        $this->actingAs($this->buyer)->postJson("/api/orders/{$order->id}/cancel")->assertOk();
        $this->assertTrue(collect($this->sent())->pluck(1)->contains(fn ($t) => str_contains($t, 'ត្រូវបង្វិលប្រាក់')));

        // Nothing goes to customers who never connected
        $this->assertSame([], collect($this->sent())->where(0, '!=', '9001')->all());
    }

    public function test_customer_notices_also_go_to_their_telegram(): void
    {
        $this->connect($this->buyer, '7001');
        Http::fake(fn () => Http::response(['ok' => true, 'result' => []]));
        $this->app['auth']->forgetGuards(); // the shop tells them, not they themselves

        Notice::tell($this->buyer->id, 'order', 'Order #A1', 'ឥវ៉ាន់របស់អ្នកកំពុងដឹកជញ្ជូនមក <now>');

        $this->assertSame([['7001', "<b>Order #A1</b>\nឥវ៉ាន់របស់អ្នកកំពុងដឹកជញ្ជូនមក &lt;now&gt;"]], $this->sent());
    }

    public function test_stop_disconnects_and_the_app_can_disconnect_too(): void
    {
        $this->connect($this->buyer, '7001');
        $this->pressStart('7001', '/stop');
        $this->assertNull($this->buyer->fresh()->telegram_chat_id);

        $this->connect($this->buyer, '7001');
        $this->actingAs($this->buyer)->deleteJson('/api/telegram')->assertOk()->assertJson(['connected' => false]);
        $this->assertNull($this->buyer->fresh()->telegram_chat_id);
    }

    public function test_a_failing_telegram_never_breaks_the_shop(): void
    {
        $this->connect($this->admin, '9001');
        Http::fake(fn () => throw new ConnectionException('down'));

        $this->actingAs($this->buyer)->postJson('/api/orders', [
            'items' => [['product_id' => $this->phone->id, 'qty' => 1]], 'payment_method' => 'cod',
            'customer_name' => 'Dara', 'customer_email' => 'dara@example.com', 'phone' => '012', 'address' => 'Phnom Penh',
        ])->assertCreated();
    }

    public function test_off_without_a_token(): void
    {
        config(['shop.telegram_bot.token' => '']);
        $this->actingAs($this->buyer)->postJson('/api/telegram/link')->assertStatus(422);
        $this->actingAs($this->buyer)->getJson('/api/telegram')->assertJson(['enabled' => false]);
        Notice::tell($this->buyer->id, 'order', 'x');
        Http::assertNothingSent();
    }

    public function test_admin_page_lists_the_team_and_sends_a_test(): void
    {
        $this->connect($this->admin, '9001');
        $this->actingAs($this->admin)->getJson('/api/admin/telegram')->assertOk()
            ->assertJson(['enabled' => true, 'bot' => 'ps168_bot', 'team' => [['name' => 'Boss', 'connected' => true]]])
            ->assertJsonMissingPath('team.0.telegram_chat_id');
        $this->actingAs($this->admin)->postJson('/api/admin/telegram/test')->assertOk()->assertJson(['sent' => 1]);
        $this->actingAs($this->buyer)->getJson('/api/admin/telegram')->assertForbidden();
        // The chat id never leaves the server
        $this->actingAs($this->admin->fresh())->getJson('/api/me')->assertJsonMissingPath('telegram_chat_id')->assertJsonPath('telegram_connected', true);
    }
}
