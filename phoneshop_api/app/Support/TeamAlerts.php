<?php

namespace App\Support;

use App\Models\Order;
use App\Models\Product;
use App\Models\TradeIn;
use App\Services\TelegramBot;

// What the admin and staff get on Telegram the moment it happens
class TeamAlerts
{
    public static function newOrder(Order $order): void
    {
        $lines = $order->items->map(fn ($item) => '• '.e($item->product?->name ?? 'Phone')
            .($item->storage ? ' '.e($item->storage) : '')
            .($item->color ? ' · '.e($item->color) : '')
            .' ×'.$item->qty)->implode("\n");
        TelegramBot::toTeam('🛒 <b>Order ថ្មី '.e(self::ref($order)).'</b> · $'.number_format($order->total, 2)."\n"
            .e($order->customer_name).' · '.e($order->phone)."\n"
            .$lines."\nបង់តាម: ".e(strtoupper($order->payment_method)));
    }

    public static function paid(Order $order): void
    {
        TelegramBot::toTeam('💰 <b>បានទទួលប្រាក់</b> · Order '.e(self::ref($order)).' · $'.number_format($order->total, 2)
            ."\n".e($order->customer_name).' · ត្រូវវេចខ្ចប់');
    }

    public static function refundDue(Order $order): void
    {
        TelegramBot::toTeam('↩️ <b>ត្រូវបង្វិលប្រាក់</b> · Order '.e(self::ref($order)).' · $'.number_format($order->total, 2)
            ."\nអតិថិជន ".e($order->customer_name).' បានបោះបង់');
    }

    public static function tradeIn(TradeIn $tradeIn): void
    {
        TelegramBot::toTeam('🔁 <b>សំណើ Trade-in ថ្មី</b>'."\n"
            .e(trim("{$tradeIn->brand} {$tradeIn->model} {$tradeIn->storage}"))
            .($tradeIn->battery_health ? " · ថ្ម {$tradeIn->battery_health}%" : '')
            ."\nសូមដាក់តម្លៃក្នុង App");
    }

    public static function lowStock(Product $product, int $left): void
    {
        TelegramBot::toTeam($left === 0
            ? '⛔️ <b>អស់ស្តុក</b> · '.e($product->name)
            : '⚠️ <b>ស្តុកជិតអស់</b> · '.e($product->name)." · នៅសល់ {$left}");
    }

    private static function ref(Order $order): string
    {
        return $order->code ?: '#'.$order->id;
    }
}
