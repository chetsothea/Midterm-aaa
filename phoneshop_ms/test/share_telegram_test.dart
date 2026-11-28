import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phoneshop_ms/data/api_service.dart';
import 'package:phoneshop_ms/data/models/phone.dart';
import 'package:phoneshop_ms/data/share_phone.dart';
import 'package:phoneshop_ms/screens/home_screen.dart';
import 'package:phoneshop_ms/screens/telegram_screen.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('share link', () {
    test('the link opens the phone, in the query or after #', () {
      expect(sharedPhoneIdFrom(Uri.parse('https://shop.example/?p=17')), '17');
      expect(sharedPhoneIdFrom(Uri.parse('https://shop.example/#/?p=8')), '8');
      expect(sharedPhoneIdFrom(Uri.parse('https://shop.example/')), isNull);
    });

    test('the shared text is the name, the price and the /p link', () {
      final phone = Phone(
        id: 8,
        name: 'iPhone 17',
        brand: 'Apple',
        price: 1139.05,
        stock: 1,
        imageUrl: '',
      );
      expect(shareText(phone), 'iPhone 17 · \$1139.05\n${ApiService.host}/p/8');
    });
  });

  group('Telegram', () {
    setUp(() => ApiService.token = 'test');
    tearDown(() => ApiService.token = null);

    testWidgets('not connected shows the Connect button', (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(const MaterialApp(home: TelegramScreen()));
          await tester.pumpAndSettle();
        },
        () => MockClient(
          (r) async => _json({'enabled': true, 'connected': false}),
        ),
      );
      expect(find.textContaining('Telegram'), findsWidgets);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('admin sees who on the team is connected', (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: TelegramScreen(admin: true)),
          );
          await tester.pumpAndSettle();
        },
        () => MockClient((r) async {
          if (r.url.path.endsWith('/admin/telegram')) {
            return _json({
              'enabled': true,
              'bot': 'ps168_bot',
              'team': [
                {'id': 1, 'name': 'Boss', 'role': 'admin', 'connected': true},
                {'id': 2, 'name': 'Vann', 'role': 'staff', 'connected': false},
              ],
              'customers_connected': 4,
            });
          }
          return _json({'enabled': true, 'connected': true});
        }),
      );
      expect(find.text('Boss'), findsOneWidget);
      expect(find.text('Vann'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.textContaining('@ps168_bot'), findsOneWidget);
      // Connected: Disconnect instead of Connect
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byIcon(Icons.link_off_rounded), findsOneWidget);
    });

    testWidgets('off on the server: says so, no button', (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(const MaterialApp(home: TelegramScreen()));
          await tester.pumpAndSettle();
        },
        () => MockClient(
          (r) async => _json({'enabled': false, 'connected': false}),
        ),
      );
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });
  });
}
