<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Product;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class ShareLinkTest extends TestCase
{
    use RefreshDatabase;

    private Product $phone;

    protected function setUp(): void
    {
        parent::setUp();
        $category = Category::firstOrCreate(['name' => 'Smartphone']);
        $this->phone = Product::create(['category_id' => $category->id, 'name' => 'Reno16 <Pro>', 'brand' => 'Oppo', 'price' => 500, 'discount_percent' => 10, 'stock' => 4, 'image' => 'https://cdn.example.com/reno.png']);
    }

    public function test_the_link_has_a_preview_for_telegram_and_facebook(): void
    {
        config(['shop.web_url' => '']);
        $this->get("/p/{$this->phone->id}")->assertOk()
            ->assertSee('<meta property="og:title" content="Reno16 &lt;Pro&gt; · $450.00">', false)
            ->assertSee('<meta property="og:image" content="https://cdn.example.com/reno.png">', false)
            ->assertDontSee('<Pro>', false)
            ->assertDontSee('location.replace', false);
    }

    public function test_people_are_sent_on_to_the_web_shop(): void
    {
        config(['shop.web_url' => 'https://shop.example.com']);
        $this->get("/p/{$this->phone->id}")->assertOk()
            ->assertSee('https://shop.example.com/?p='.$this->phone->id, false);
    }

    public function test_unknown_phone_is_404(): void
    {
        $this->get('/p/99999')->assertNotFound();
        $this->get('/p/abc')->assertNotFound();
    }
}
