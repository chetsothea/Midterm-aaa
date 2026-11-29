<?php

namespace Tests\Feature;

use App\Models\Product;
use App\Models\User;
use App\Support\BackgroundRemover;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Tests\TestCase;

class BackgroundRemovalTest extends TestCase
{
    use RefreshDatabase;

    // A "phone" (dark rounded slab with a white screen glint inside) on a fake
    // transparent checkerboard, saved as a JPEG like the shop's real uploads
    private function checkerboardPhoto(): string
    {
        $img = imagecreatetruecolor(200, 200);
        $white = imagecolorallocate($img, 255, 255, 255);
        $grey = imagecolorallocate($img, 245, 245, 245);
        for ($y = 0; $y < 200; $y += 10) {
            for ($x = 0; $x < 200; $x += 10) {
                imagefilledrectangle($img, $x, $y, $x + 9, $y + 9, (($x + $y) / 10) % 2 ? $grey : $white);
            }
        }
        imagefilledrectangle($img, 70, 30, 130, 170, imagecolorallocate($img, 40, 50, 70));
        imagefilledrectangle($img, 90, 60, 110, 80, $white); // white inside the phone
        $path = tempnam(sys_get_temp_dir(), 'phone').'.jpg';
        imagejpeg($img, $path, 95);
        imagedestroy($img);

        return $path;
    }

    private function alphaAt(string $png, int $x, int $y): int
    {
        $img = imagecreatefrompng($png);

        return (imagecolorat($img, $x, $y) >> 24) & 127; // 127 = fully clear
    }

    public function test_the_checkerboard_becomes_transparent_and_the_phone_stays(): void
    {
        $photo = $this->checkerboardPhoto();
        $name = BackgroundRemover::process($photo);
        $png = dirname($photo).'/'.$name;

        $this->assertStringEndsWith('.png', $name);
        [$w, $h] = getimagesize($png);
        $this->assertLessThan(120, $w); // cropped close around the phone
        $this->assertSame(127, $this->alphaAt($png, 0, 0)); // corner: clear
        $this->assertSame(0, $this->alphaAt($png, (int) ($w / 2), (int) ($h * 0.8))); // body: solid
        // The white part inside the phone is walled off, so it is kept
        $this->assertSame(0, $this->alphaAt($png, (int) ($w / 2), (int) ($h * 0.3)));
        @unlink($photo);
        @unlink($png);
    }

    public function test_a_photo_without_a_plain_backdrop_is_left_alone(): void
    {
        $img = imagecreatetruecolor(100, 100);
        imagefill($img, 0, 0, imagecolorallocate($img, 30, 90, 160)); // all blue
        $path = tempnam(sys_get_temp_dir(), 'scene').'.jpg';
        imagejpeg($img, $path);
        $this->assertNull(BackgroundRemover::process($path));
        @unlink($path);
    }

    public function test_a_plain_pink_backdrop_comes_off_and_a_pink_phone_stays(): void
    {
        // Pale pink phone with a dark frame around a screen the colour of the backdrop
        $img = imagecreatetruecolor(200, 200);
        imagefill($img, 0, 0, imagecolorallocate($img, 254, 199, 255));
        imagefilledrectangle($img, 60, 20, 140, 180, imagecolorallocate($img, 250, 219, 216));
        imagefilledrectangle($img, 100, 30, 135, 170, imagecolorallocate($img, 20, 20, 20));
        imagefilledrectangle($img, 104, 34, 131, 166, imagecolorallocate($img, 255, 205, 254));
        $path = tempnam(sys_get_temp_dir(), 'pink').'.jpg';
        imagejpeg($img, $path, 95);

        $name = BackgroundRemover::process($path);
        $png = dirname($path).'/'.$name;
        [$w, $h] = getimagesize($png);
        $this->assertSame(127, $this->alphaAt($png, 0, 0)); // backdrop: clear
        $this->assertSame(0, $this->alphaAt($png, (int) ($w * 0.2), (int) ($h / 2))); // body: solid
        $this->assertSame(0, $this->alphaAt($png, (int) ($w * 0.75), (int) ($h / 2))); // screen: kept
        @unlink($path);
        @unlink($png);
    }

    public function test_a_dark_backdrop_is_left_alone(): void
    {
        // A black phone on black: taking the backdrop would take the phone's frame too
        $img = imagecreatetruecolor(100, 100);
        imagefill($img, 0, 0, imagecolorallocate($img, 10, 10, 10));
        imagefilledrectangle($img, 30, 10, 70, 90, imagecolorallocate($img, 25, 25, 25));
        $path = tempnam(sys_get_temp_dir(), 'dark').'.jpg';
        imagejpeg($img, $path);
        $this->assertNull(BackgroundRemover::process($path));
        @unlink($path);
    }

    public function test_a_phone_with_only_colour_pictures_shows_its_first_colour_everywhere(): void
    {
        $phone = Product::create(['name' => 'iPhone 13', 'price' => 190, 'stock' => 5, 'color' => 'Black, White, Pink']);
        $phone->forceFill(['color_images' => ['Pink' => 'pink.png', 'White' => 'white.png']])->save();

        $this->assertStringEndsWith('white.png', $phone->fresh()->image_url); // first colour that has one
        $this->getJson('/api/products')->assertJsonPath('0.image_url', $phone->fresh()->image_url);
    }

    public function test_an_uploaded_product_picture_is_saved_without_its_background(): void
    {
        $admin = User::create(['name' => 'Admin', 'email' => 'admin', 'password' => 'admin123', 'role' => 'admin']);
        $photo = $this->checkerboardPhoto();

        $this->actingAs($admin)->post('/api/admin/products', [
            'name' => 'Test Phone',
            'price' => 100,
            'stock' => 2,
            'image' => new UploadedFile($photo, 'phone.jpg', 'image/jpeg', null, true),
        ], ['Accept' => 'application/json'])->assertCreated();

        $file = Product::first()->getRawOriginal('image');
        $this->assertStringEndsWith('.png', $file);
        $this->assertFileExists(public_path('uploads/'.$file));
        $this->assertSame(127, $this->alphaAt(public_path('uploads/'.$file), 0, 0));
        unlink(public_path('uploads/'.$file));
    }
}
