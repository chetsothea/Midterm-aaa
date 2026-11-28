<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Product;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PhoneSearchTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $category = Category::firstOrCreate(['name' => 'Smartphone']);
        foreach ([
            ['iPhone 17 Pro Max', 'Apple'], ['iPhone 16', 'Apple'], ['Galaxy S25 Ultra', 'Samsung'],
            ['Redmi Note 14', 'Xiaomi'], ['Reno16', 'Oppo'],
        ] as [$name, $brand]) {
            Product::create(['category_id' => $category->id, 'name' => $name, 'brand' => $brand, 'price' => 500, 'stock' => 3]);
        }
    }

    private function names(string $search): array
    {
        return collect($this->getJson('/api/products?search='.urlencode($search))->assertOk()->json())
            ->pluck('name')->sort()->values()->all();
    }

    public function test_every_word_must_match_in_any_order_and_spacing(): void
    {
        $this->assertSame(['iPhone 17 Pro Max'], $this->names('pro iphone 17'));
        $this->assertSame(['iPhone 17 Pro Max'], $this->names('iphone17'));
        $this->assertSame(['iPhone 17 Pro Max'], $this->names('promax'));
        $this->assertSame(['iPhone 16', 'iPhone 17 Pro Max'], $this->names('apple'));
    }

    public function test_near_spellings_are_found(): void
    {
        $this->assertSame(['iPhone 16', 'iPhone 17 Pro Max'], $this->names('iphon'));
        $this->assertSame(['Galaxy S25 Ultra'], $this->names('samsun'));
        $this->assertSame(['Galaxy S25 Ultra'], $this->names('galaxi ultra'));
        $this->assertSame(['Redmi Note 14'], $this->names('xiomi'));
        $this->assertSame(['iPhone 16'], $this->names('ipone 16'));
    }

    public function test_khmer_brand_names(): void
    {
        $this->assertSame(['iPhone 16', 'iPhone 17 Pro Max'], $this->names('អាយហ្វូន'));
        $this->assertSame(['Galaxy S25 Ultra'], $this->names('សាំងសុង'));
    }

    public function test_numbers_are_not_guessed_and_nonsense_finds_nothing(): void
    {
        $this->assertSame([], $this->names('iphone 15'));
        $this->assertSame([], $this->names('zzzzqqq'));
    }
}
