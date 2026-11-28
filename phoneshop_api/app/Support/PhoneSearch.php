<?php

namespace App\Support;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;

// The store's search box. Every word must match ("iphone 17 pro"), spacing
// doesn't matter ("iphone17"), Khmer brand names work ("អាយហ្វូន"), and when
// nothing matches, near spellings are tried ("iphon", "samsun", "xiomi").
class PhoneSearch
{
    // How people in Cambodia type the brands
    private const ALIASES = [
        'អាយហ្វូន' => 'iphone', 'អាយផូន' => 'iphone', 'ipone' => 'iphone',
        'សាំងសុង' => 'samsung', 'សាមសុង' => 'samsung', 'សាំសុង' => 'samsung',
        'អូប៉ូ' => 'oppo', 'អូបប៉ូ' => 'oppo', 'វីវ៉ូ' => 'vivo',
        'ស៊ាវមី' => 'xiaomi', 'សៀវមី' => 'xiaomi', 'រេដមី' => 'redmi',
        'ហួវេ' => 'huawei', 'ហ៊ូវេ' => 'huawei', 'អាប់ផល' => 'apple',
    ];

    // "iPhone 17 Pro-Max" → ["iphone", "17", "pro", "max"]; "iphone17" → ["iphone", "17"]
    public static function words(string $text): array
    {
        $text = mb_strtolower(trim($text));
        foreach (self::ALIASES as $khmer => $latin) {
            $text = str_replace($khmer, " $latin ", $text);
        }
        $text = preg_replace('/(?<=\p{L})(?=\d)|(?<=\d)(?=\p{L})/u', ' ', $text);
        $words = preg_split('/[^\p{L}\p{N}]+/u', $text, -1, PREG_SPLIT_NO_EMPTY);

        return array_values(array_unique($words));
    }

    // Every word in the name or brand (plain LIKE, so the database does it)
    public static function apply(Builder $query, string $search): void
    {
        foreach (self::words($search) as $word) {
            $query->where(fn ($q) => $q->where('name', 'like', "%{$word}%")
                ->orWhere('brand', 'like', "%{$word}%")
                ->orWhereRaw("REPLACE(LOWER(name), ' ', '') LIKE ?", ["%{$word}%"]));
        }
    }

    // Phones whose words are close to every word typed, closest first
    public static function near(Collection $phones, string $search): Collection
    {
        $typed = self::words($search);
        if (! $typed) {
            return collect();
        }

        return $phones
            ->map(function ($phone) use ($typed) {
                $own = self::words("{$phone->brand} {$phone->name}");
                $total = 0;
                foreach ($typed as $word) {
                    $best = self::distance($word, $own);
                    if ($best === null) {
                        return null;
                    }
                    $total += $best;
                }

                return [$phone, $total];
            })
            ->filter()
            ->sortBy(fn ($pair) => $pair[1])
            ->map(fn ($pair) => $pair[0])
            ->values();
    }

    // Closest word of the phone, or null when none is near enough
    private static function distance(string $word, array $own): ?int
    {
        $best = null;
        foreach ($own as $candidate) {
            if (str_starts_with($candidate, $word)) {
                return 0;
            }
            // Numbers must match exactly: 15 is not 16
            if (ctype_digit($word) || ctype_digit($candidate)) {
                continue;
            }
            $length = mb_strlen($word);
            if ($length < 3) {
                continue;
            }
            $allowed = $length <= 4 ? 1 : 2;
            // Compare with the same length, so "iphon" is near "iphone"
            $d = min(
                levenshtein($word, $candidate),
                levenshtein($word, mb_substr($candidate, 0, $length + 1)),
            );
            if ($d <= $allowed && ($best === null || $d < $best)) {
                $best = $d;
            }
        }

        return $best;
    }
}
