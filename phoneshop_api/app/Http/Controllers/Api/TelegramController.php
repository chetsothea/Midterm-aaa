<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\TelegramBot;
use Illuminate\Http\Request;

// Connecting an account to the shop's Telegram bot
class TelegramController extends Controller
{
    public function show(Request $request)
    {
        return [
            'enabled' => TelegramBot::enabled(),
            'connected' => (bool) $request->user()->telegram_chat_id,
        ];
    }

    // A one-time link: opening it in Telegram and pressing Start connects
    public function link(Request $request)
    {
        if (! TelegramBot::enabled()) {
            return response()->json(['message' => 'ហាងមិនទាន់បើក Telegram Bot ទេ'], 422);
        }
        if (TelegramBot::username() === '') {
            return response()->json(['message' => 'មិនអាចភ្ជាប់ Telegram បានទេ សូមព្យាយាមម្តងទៀត'], 503);
        }

        return TelegramBot::linkFor($request->user());
    }

    // The App asks this while the customer is in Telegram, so it shows
    // "connected" as soon as they press Start
    public function check(Request $request)
    {
        TelegramBot::poll();

        return ['connected' => (bool) $request->user()->fresh()->telegram_chat_id];
    }

    public function disconnect(Request $request)
    {
        $user = $request->user();
        $chat = $user->telegram_chat_id;
        $user->forceFill(['telegram_chat_id' => null, 'telegram_link_code' => null])->save();
        TelegramBot::send($chat, 'បានផ្តាច់ពីគណនី PS CG ហើយ។');

        return ['connected' => false];
    }

    // Admin: who on the team gets the messages, and a test message
    public function team()
    {
        return [
            'enabled' => TelegramBot::enabled(),
            'bot' => TelegramBot::enabled() ? TelegramBot::username() : '',
            'team' => User::whereIn('role', ['admin', 'staff'])->orderBy('name')
                ->get(['id', 'name', 'role', 'telegram_chat_id'])
                ->map(fn ($u) => ['id' => $u->id, 'name' => $u->name, 'role' => $u->role, 'connected' => (bool) $u->telegram_chat_id]),
            'customers_connected' => User::where('role', 'user')->whereNotNull('telegram_chat_id')->count(),
        ];
    }

    public function test(Request $request)
    {
        if (! TelegramBot::enabled()) {
            return response()->json(['message' => 'ហាងមិនទាន់បើក Telegram Bot ទេ'], 422);
        }
        TelegramBot::toTeam('🔔 សារសាកល្បងពី '.e($request->user()->name).' · Telegram Bot ដំណើរការល្អ');

        return ['sent' => User::whereIn('role', ['admin', 'staff'])->whereNotNull('telegram_chat_id')->count()];
    }
}
