@php
    $title = $phone->name.' · $'.number_format($price, 2);
    $about = trim(($phone->brand ? $phone->brand.' · ' : '').($phone->storage ? $phone->storage.' · ' : '').($phone->condition === 'New' ? 'ថ្មី' : $phone->condition));
    $desc = $about.($phone->stock > 0 ? ' · មានក្នុងស្តុក' : ' · អស់ស្តុក').' — PS168';
@endphp
<!doctype html>
<html lang="km">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{{ $title }}</title>
<meta name="description" content="{{ $desc }}">
{{-- What Facebook, Telegram and messengers show when the link is pasted --}}
<meta property="og:type" content="product">
<meta property="og:site_name" content="PS168">
<meta property="og:title" content="{{ $title }}">
<meta property="og:description" content="{{ $desc }}">
<meta property="og:url" content="{{ url('p/'.$phone->id) }}">
@if ($phone->image_url)
<meta property="og:image" content="{{ $phone->image_url }}">
<meta name="twitter:image" content="{{ $phone->image_url }}">
@endif
<meta property="product:price:amount" content="{{ number_format($price, 2, '.', '') }}">
<meta property="product:price:currency" content="USD">
<meta name="twitter:card" content="summary_large_image">
@if ($open)
<link rel="canonical" href="{{ $open }}">
<script>location.replace(@json($open));</script>
@endif
<style>
body{margin:0;font-family:system-ui,-apple-system,'Noto Sans Khmer',sans-serif;background:#0a0a0a;color:#f3f4f6;display:grid;place-items:center;min-height:100vh}
.card{max-width:360px;width:calc(100% - 32px);background:#16181d;border-radius:20px;padding:20px;text-align:center}
img{width:100%;max-height:260px;object-fit:contain}
h1{font-size:1.25rem;margin:12px 0 4px}.price{font-size:1.6rem;font-weight:800;color:#3D7BFF}
.muted{color:#9ca3af;font-size:.9rem}a.btn{display:block;margin-top:16px;padding:14px;border-radius:14px;background:#3D7BFF;color:#fff;text-decoration:none;font-weight:700}
</style>
</head>
<body>
<div class="card">
    @if ($phone->image_url)<img src="{{ $phone->image_url }}" alt="{{ $phone->name }}">@endif
    <h1>{{ $phone->name }}</h1>
    <div class="price">${{ number_format($price, 2) }}</div>
    <div class="muted">{{ $desc }}</div>
    @if ($open)
        <a class="btn" href="{{ $open }}">មើលក្នុងហាង PS168</a>
    @elseif (config('shop.telegram'))
        <a class="btn" href="https://t.me/{{ ltrim(config('shop.telegram'), '@') }}">សួរហាងតាម Telegram</a>
    @endif
</div>
</body>
</html>
