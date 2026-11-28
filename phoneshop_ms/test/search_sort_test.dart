import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoneshop_ms/components/product_filter.dart';
import 'package:phoneshop_ms/data/models/phone.dart';
import 'package:phoneshop_ms/hooks/recently_viewed.dart';
import 'package:shared_preferences/shared_preferences.dart';

Phone _phone(
  int id,
  double price, {
  String ram = '8GB',
  String condition = 'New',
  int stock = 3,
  double stars = 0,
}) => Phone(
  id: id,
  name: 'Phone $id',
  brand: 'Brand',
  price: price,
  stock: stock,
  imageUrl: '',
  ram: ram,
  condition: condition,
  ratingAverage: stars,
  ratingCount: stars > 0 ? 1 : 0,
);

void main() {
  final phones = [
    _phone(1, 500, stars: 4),
    _phone(2, 300, ram: '12GB', condition: '95%'),
    _phone(3, 900, stock: 0),
    _phone(4, 100, ram: '12GB', stars: 5),
  ];
  List<int> ids(ProductFilter f) => [for (final p in f.apply(phones)) p.id];

  test('sorting keeps sold-out phones last', () {
    expect(ids(const ProductFilter(sort: PhoneSort.priceLow)), [4, 2, 1, 3]);
    expect(ids(const ProductFilter(sort: PhoneSort.priceHigh)), [1, 2, 4, 3]);
    expect(ids(const ProductFilter(sort: PhoneSort.newest)), [4, 2, 1, 3]);
    expect(ids(const ProductFilter(sort: PhoneSort.topRated)), [4, 1, 2, 3]);
    expect(ids(ProductFilter.none), [1, 2, 3, 4]);
  });

  test('RAM and new / used narrow the grid', () {
    expect(ids(const ProductFilter(rams: {'12GB'})), [2, 4]);
    expect(ids(const ProductFilter(used: true)), [2]);
    expect(ids(const ProductFilter(used: false)), [1, 3, 4]);
    expect(
      const ProductFilter(
        rams: {'12GB'},
        used: false,
        sort: PhoneSort.newest,
      ).count,
      3,
    );
  });

  testWidgets('the sheet offers order, RAM and condition', (tester) async {
    ProductFilter? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showProductFilter(
              context,
              phones: phones,
              current: ProductFilter.none,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('RAM'), findsOneWidget);
    await tester.tap(find.byType(ChoiceChip).at(1)); // price low → high
    await tester.ensureVisible(find.widgetWithText(FilterChip, '12GB'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '12GB'));
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(picked!.sort, PhoneSort.priceLow);
    expect(picked!.rams, {'12GB'});
  });

  test(
    'recently viewed: newest first, no repeats, at most 10, remembered',
    () async {
      SharedPreferences.setMockInitialValues({});
      final seen = RecentlyViewed.instance..clear();
      for (final id in [1, 2, 3, 2]) {
        seen.add(id);
      }
      expect(seen.ids, [2, 3, 1]);
      for (var id = 10; id < 25; id++) {
        seen.add(id);
      }
      expect(seen.ids.length, RecentlyViewed.max);
      expect(seen.ids.first, 24);
      await Future<void>.delayed(Duration.zero);
      await seen.load();
      expect(seen.ids.first, 24);
      seen.clear();
    },
  );
}
