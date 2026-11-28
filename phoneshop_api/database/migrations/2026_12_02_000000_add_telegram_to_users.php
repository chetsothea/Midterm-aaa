<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

// The Telegram chat an account gets the shop bot's messages in, and the
// one-time code that connects it (t.me/<bot>?start=<code>)
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('telegram_chat_id', 32)->nullable()->index();
            $table->string('telegram_link_code', 16)->nullable()->unique();
            $table->timestamp('telegram_link_expires_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropIndex(['telegram_chat_id']);
            $table->dropUnique(['telegram_link_code']);
            $table->dropColumn(['telegram_chat_id', 'telegram_link_code', 'telegram_link_expires_at']);
        });
    }
};
