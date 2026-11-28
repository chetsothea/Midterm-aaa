import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoneshop_ms/components/product_card.dart';
import 'package:phoneshop_ms/data/models/phone.dart';

Phone phone({
  String color = 'Blue, Red, Black',
  Map<String, String> pictures = const {
    'Blue': 'http://x/blue.png',
    'Red': 'http://x/red.png',
    'Black': 'http://x/black.png',
  },
}) => Phone(
  id: 1,
  name: 'iPhone',
  brand: 'Apple',
  price: 100,
  stock: 5,
  color: color,
  imageUrl: 'http://x/main.png',
  colorImageUrls: pictures,
);

Future<void> pumpCard(WidgetTester tester, Phone phone) => tester.pumpWidget(
  MaterialApp(
    home: Center(
      child: SizedBox(
        width: 200,
        height: 340,
        child: ProductCard(phone: phone, onTap: () {}, onAddToCart: () {}),
      ),
    ),
  ),
);

String _url(ImageProvider p) =>
    ((p is ResizeImage ? p.imageProvider : p) as NetworkImage).url;

// Every colour's picture on the card, stacked, in order
List<String> stacked(WidgetTester tester) => [
  for (final image in tester.widgetList<Image>(find.byType(Image)))
    _url(image.image),
];

// The one at full opacity (the others are at 0 once a change has finished)
String shown(WidgetTester tester) {
  final visible = tester
      .widgetList<Image>(find.byType(Image))
      .where((image) => (image.opacity?.value ?? 1) == 1)
      .toList();
  expect(visible, hasLength(1));
  return _url(visible.single.image);
}

void main() {
  final preloaded = <String>[];

  setUp(() {
    preloaded.clear();
    // Pictures "load" at once in tests, and the first change comes at once
    cardImagePreload = (p, _) async => preloaded.add(_url(p));
    cardCycleOffsetMs = () => 0;
  });
  final realPreload = cardImagePreload;
  tearDown(() => cardImagePreload = realPreload);

  Future<void> nextColour(WidgetTester tester) async {
    await tester.pump(cardColorInterval);
    await tester.pump(cardCrossFade);
  }

  testWidgets('every colour is loaded when the card appears, and all are '
      'stacked', (tester) async {
    await pumpCard(tester, phone());
    await tester.pump();
    expect(preloaded, [
      'http://x/blue.png',
      'http://x/red.png',
      'http://x/black.png',
    ]);
    expect(stacked(tester), preloaded);
    expect(shown(tester), 'http://x/blue.png');
    tester.takeException(); // pictures can't really load in a test
  });

  testWidgets('the picture moves through the colours and starts over', (
    tester,
  ) async {
    await pumpCard(tester, phone());
    await tester.pump();
    for (final url in [
      'http://x/red.png',
      'http://x/black.png',
      'http://x/blue.png',
    ]) {
      await nextColour(tester);
      expect(shown(tester), url);
    }
    tester.takeException();
  });

  testWidgets('a change never re-creates the pictures', (tester) async {
    await pumpCard(tester, phone());
    await tester.pump();
    final before = tester.elementList(find.byType(Image)).toList();
    await nextColour(tester);
    await nextColour(tester);
    final after = tester.elementList(find.byType(Image)).toList();
    // Same elements: nothing unmounted, remounted or given a new src
    expect(after, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(identical(before[i], after[i]), isTrue);
    }
    tester.takeException();
  });

  testWidgets('a colour that failed to load is skipped', (tester) async {
    cardImagePreload = (p, _) async {
      if (_url(p).contains('red')) throw Exception('no network');
    };
    await pumpCard(tester, phone());
    await tester.pump();
    await nextColour(tester);
    expect(shown(tester), 'http://x/black.png');
    tester.takeException();
  });

  testWidgets('the first change waits for the card\'s own offset', (
    tester,
  ) async {
    cardCycleOffsetMs = () => 1200;
    await pumpCard(tester, phone());
    await tester.pump();
    await nextColour(tester); // 3.35 s: not yet (needs 1.2 + 3 s)
    expect(shown(tester), 'http://x/blue.png');
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(cardCrossFade);
    expect(shown(tester), 'http://x/red.png');
    tester.takeException();
  });

  testWidgets('paused while the app is in the background', (tester) async {
    await pumpCard(tester, phone());
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await nextColour(tester);
    await nextColour(tester);
    expect(shown(tester), 'http://x/blue.png');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await nextColour(tester);
    expect(shown(tester), 'http://x/red.png');
    tester.takeException();
  });

  testWidgets('a card off screen does not change', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 5000, // far right of the screen
              width: 200,
              height: 340,
              child: ProductCard(
                phone: phone(),
                onTap: () {},
                onAddToCart: () {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await nextColour(tester);
    expect(shown(tester), 'http://x/blue.png');
    tester.takeException();
  });

  testWidgets('mid-change the new colour is already mostly there', (
    tester,
  ) async {
    await pumpCard(tester, phone());
    await tester.pump();
    await tester.pump(cardColorInterval);
    await tester.pump(cardCrossFade ~/ 2);
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    final blue = images[0].opacity!.value;
    final red = images[1].opacity!.value;
    // Never see-through: together they cover the phone fully
    expect(red, greaterThan(0.5));
    expect(blue + red, greaterThanOrEqualTo(1));
    expect(images[2].opacity!.value, 0);
    tester.takeException();
  });

  testWidgets('a phone with one picture stays on it', (tester) async {
    await pumpCard(
      tester,
      phone(color: 'Blue', pictures: const {'Blue': 'http://x/blue.png'}),
    );
    await tester.pump();
    await nextColour(tester);
    expect(shown(tester), 'http://x/blue.png');
    tester.takeException();
  });

  testWidgets('colours sharing a picture do not repeat it', (tester) async {
    await pumpCard(
      tester,
      phone(
        color: 'Blue, Navy',
        pictures: const {
          'Blue': 'http://x/blue.png',
          'Navy': 'http://x/blue.png',
        },
      ),
    );
    await tester.pump();
    expect(stacked(tester), ['http://x/blue.png']);
    await nextColour(tester);
    expect(shown(tester), 'http://x/blue.png');
    tester.takeException();
  });
}
