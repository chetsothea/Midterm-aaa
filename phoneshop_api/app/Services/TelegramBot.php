<?php

namespace App\Services;

use App\Models\Setting;
use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

// The shop's Telegram bot: messages to the team (new orders, payments,
// trade-ins, stock running out) and to customers who connected Telegram.
// Accounts are connected by a one-time link (t.me/<bot>?start=<code>); the
// bot's messages are read by polling, so no public web address is needed.
class TelegramBot
{
    private const API = 'https://api.telegram.org/bot';

    public static function enabled(): bool
    {
        return (string) config('shop.telegram_bot.token') !== '';
    }

    // From .env, or asked from Telegram once and remembered
    public static function username(): string
    {
        $name = (string) config('shop.telegram_bot.username');
        if ($name !== '' || ! self::enabled()) {
            return ltrim($name, '@');
        }
        $saved = Setting::text('telegram_bot_username');
        if ($saved !== '') {
            return $saved;
        }
        $me = self::call('getMe');
        $name = (string) ($me['username'] ?? '');
        if ($name !== '') {
            Setting::setText('telegram_bot_username', $name);
        }

        return $name;
    }

    // Sends after the app has answered (never slows an order down); right
    // away from the scheduler and in tests
    public static function send(?string $chatId, string $html): void
    {
        if (! $chatId || ! self::enabled()) {
            return;
        }
        $job = fn () => self::call('sendMessage', [
            'chat_id' => $chatId,
            'text' => $html,
            'parse_mode' => 'HTML',
            'disable_web_page_preview' => true,
        ]);
        app()->runningInConsole() ? $job() : app()->terminating($job);
    }

    // Admin and staff who connected Telegram
    public static function toTeam(string $html): void
    {
        foreach (User::whereIn('role', ['admin', 'staff'])->whereNotNull('telegram_chat_id')->pluck('telegram_chat_id') as $chat) {
            self::send($chat, $html);
        }
    }

    // A one-time link that connects this account when opened in Telegram
    public static function linkFor(User $user): array
    {
        $code = Str::lower(Str::random(12));
        $user->forceFill([
            'telegram_link_code' => $code,
            'telegram_link_expires_at' => now()->addMinutes(15),
        ])->save();

        return [
            'url' => 'https://t.me/'.self::username().'?start='.$code,
            'code' => $code,
            'minutes' => 15,
        ];
    }

    // Reads new messages: "/start <code>" connects an account, "/stop"
    // disconnects it. At most once every few seconds.
    public static function poll(): int
    {
        if (! self::enabled() || ! Cache::add('telegram_poll_lock', 1, 3)) {
            return 0;
        }
        $offset = (int) Setting::text('telegram_offset');
        $updates = self::call('getUpdates', ['offset' => $offset ?: null, 'timeout' => 0]) ?? [];
        $handled = 0;
        foreach ($updates as $update) {
            Setting::setText('telegram_offset', (string) ($update['update_id'] + 1));
            $message = $update['message'] ?? null;
            $chat = (string) ($message['chat']['id'] ?? '');
            $text = trim((string) ($message['text'] ?? ''));
            if ($chat === '' || $text === '') {
                continue;
            }
            $handled++;
            if (preg_match('/^\/start\s+([a-z0-9]{12})$/i', $text, $m)) {
                self::connect($chat, strtolower($m[1]));
            } elseif ($text === '/stop') {
                User::where('telegram_chat_id', $chat)->update(['telegram_chat_id' => null]);
                self::send($chat, 'បានផ្តាច់ពីគណនី PS168 ហើយ។ អ្នកនឹងមិនទទួលសារទៀតទេ។');
            } else {
                self::send($chat, "សួស្តី! ដើម្បីភ្ជាប់គណនី សូមចុច «ភ្ជាប់ Telegram» ក្នុង App PS168។\nវាយ /stop ដើម្បីឈប់ទទួលសារ។");
            }
        }

        return $handled;
    }

    private static function connect(string $chat, string $code): void
    {
        $user = User::where('telegram_link_code', $code)->where('telegram_link_expires_at', '>', now())->first();
        if (! $user) {
            self::send($chat, 'Link នេះផុតកំណត់ ឬប្រើរួចហើយ។ សូមចុច «ភ្ជាប់ Telegram» ក្នុង App ម្តងទៀត។');

            return;
        }
        // One account per Telegram chat
        User::where('telegram_chat_id', $chat)->where('id', '!=', $user->id)->update(['telegram_chat_id' => null]);
        $user->forceFill([
            'telegram_chat_id' => $chat,
            'telegram_link_code' => null,
            'telegram_link_expires_at' => null,
        ])->save();

        $what = in_array($user->role, ['admin', 'staff'], true)
            ? 'អ្នកនឹងទទួល Order ថ្មី ការបង់ប្រាក់ Trade-in និងស្តុកជិតអស់ នៅទីនេះ។'
            : 'អ្នកនឹងទទួលស្ថានភាព Order និងការជូនដំណឹងពីហាង នៅទីនេះ។';
        self::send($chat, '✅ បានភ្ជាប់ជាមួយគណនី <b>'.e($user->name)."</b>\n".$what."\nវាយ /stop ដើម្បីឈប់។");
    }

    private static function call(string $method, array $params = []): ?array
    {
        try {
            $response = Http::timeout(8)->asJson()
                ->post(self::API.config('shop.telegram_bot.token').'/'.$method, array_filter($params, fn ($v) => $v !== null));
            if (! $response->ok() || ! $response->json('ok')) {
                Log::warning("Telegram $method failed: ".$response->body());

                return null;
            }

            return (array) $response->json('result');
        } catch (\Throwable $e) {
            Log::warning("Telegram $method failed: ".$e->getMessage());

            return null;
        }
    }
}
