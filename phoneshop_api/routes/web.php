<?php

use App\Models\Product;
use App\Support\MediaResizer;
use Illuminate\Cookie\Middleware\AddQueuedCookiesToResponse;
use Illuminate\Cookie\Middleware\EncryptCookies;
use Illuminate\Foundation\Http\Middleware\ValidateCsrfToken;
use Illuminate\Http\Request;
use Illuminate\Session\Middleware\StartSession;
use Illuminate\Support\Facades\Route;
use Illuminate\View\Middleware\ShareErrorsFromSession;

Route::get('/', function () {
    return view('welcome');
});

// A phone's own link to share on Facebook / Telegram: the preview (picture,
// name, price) is read from this page, and people are sent on to the shop
Route::get('p/{product}', function (Product $product) {
    $web = config('shop.web_url');

    return view('share.product', [
        'phone' => $product,
        'price' => $product->storage_prices
            ? Product::lowestSalePrice($product->price, $product->storage_prices, $product->discount_percent)
            : $product->salePrice(),
        'open' => $web ? $web.'/?p='.$product->id : null,
    ]);
})->whereNumber('product');

// For the App Store / Play Store listing, and anyone who asks
Route::view('privacy', 'legal.privacy');
Route::view('terms', 'legal.terms');

// Uploaded pictures with a CORS header, so Flutter web can draw them.
// Only plain file names inside public/uploads; no folders, no "..".
Route::get('media/{file}', function (Request $request, string $file) {
    $path = public_path('uploads/'.$file);
    abort_unless(is_file($path), 404);
    // ?w=320: a small WebP copy for cards and lists (see MediaResizer)
    if ($request->filled('w') && ($small = MediaResizer::path($path, (int) $request->query('w')))) {
        $path = $small;
    }

    // Same websites as the API (config/cors.php)
    $allowed = config('cors.allowed_origins', ['*']);
    $origin = in_array('*', $allowed, true) ? '*'
        : (in_array($request->headers->get('Origin'), $allowed, true) ? $request->headers->get('Origin') : null);

    return response()->file($path, array_filter([
        'Access-Control-Allow-Origin' => $origin,
        'Vary' => $origin && $origin !== '*' ? 'Origin' : null,
        'Cache-Control' => 'public, max-age=604800',
    ]));
})->where('file', '[A-Za-z0-9][A-Za-z0-9._-]*')
    // Plain files: no session or cookies needed
    ->withoutMiddleware([
        EncryptCookies::class,
        AddQueuedCookiesToResponse::class,
        StartSession::class,
        ShareErrorsFromSession::class,
        ValidateCsrfToken::class,
    ]);
