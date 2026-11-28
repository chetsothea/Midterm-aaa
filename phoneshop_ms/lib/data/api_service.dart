import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'riel.dart';
import 'models/notice.dart';
import 'models/trade_in.dart';
import 'models/voucher.dart';
import 'models/customer.dart';
import 'models/live.dart';
import 'models/location.dart';
import 'models/order.dart';
import 'models/phone.dart';
import 'models/review.dart';
import 'models/user.dart';
import 'google_auth.dart';
import 'mock_backend.dart';
import 'models/payment_account.dart';
import 'session_store.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}

class ApiService {
  // ទូរស័ព្ទពិត: ប្រាប់ IP របស់កុំព្យូទ័រពេល run, ឧ.
  //   flutter run --dart-define=API_HOST=http://10.1.1.236:8000
  // (10.0.2.2 ដំណើរការតែលើ Android Emulator ប៉ុណ្ណោះ)
  static const _hostFromRun = String.fromEnvironment('API_HOST');

  static String get host => _foundHost ?? _defaultHost;

  static String get _defaultHost {
    // Only for phones: Chrome on this computer always uses 127.0.0.1, so the web
    // keeps working when the Wi-Fi IP changes
    if (_hostFromRun.isNotEmpty) return _hostFromRun;
    // Android Emulator ប្រើ 10.0.2.2 ដើម្បីហៅ localhost របស់កុំព្យូទ័រ
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  // The address that answered when the app started (Android only)
  static String? _foundHost;

  // On Android the same build may run on the emulator or on a real phone, and they
  // reach the computer differently. Ask every address at once and keep the first
  // that answers:
  //   - API_HOST from `flutter run --dart-define` (a phone on the same Wi-Fi)
  //   - 127.0.0.1: a phone on USB after `adb reverse tcp:8000 tcp:8000`
  //   - 10.0.2.2: the Android Emulator
  static Future<void> findHost() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final candidates = {
      if (_hostFromRun.isNotEmpty) _hostFromRun,
      'http://127.0.0.1:8000',
      'http://10.0.2.2:8000',
    };
    final winner = Completer<String?>();
    var left = candidates.length;
    for (final candidate in candidates) {
      http
          .get(Uri.parse('$candidate/api/menu'))
          .timeout(const Duration(seconds: 3))
          .then((r) => r.statusCode == 200, onError: (_) => false)
          .then((ok) {
            left--;
            if (ok && !winner.isCompleted) winner.complete(candidate);
            if (left == 0 && !winner.isCompleted) winner.complete(null);
          });
    }
    // None answered: keep the default, so the error shown names a real address
    _foundHost = await winner.future;
  }

  static String get baseUrl => '$host/api';

  // A phone's own link to share; the server answers it with a preview page
  // (picture, name, price) and sends people on to the shop
  static String shareUrl(int productId) => '$host/p/$productId';

  static String? token;
  static User? currentUser;

  static Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  // Decodes the body and turns Laravel error responses into a readable message
  static dynamic _handle(http.Response response) {
    final body = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }
    // Logged in, but the server no longer accepts the token (it expired after
    // 30 days, or was revoked): forget it, so the app shows a guest again
    if (response.statusCode == 401 && token != null) {
      _forgetSession();
      throw ApiException(
        'សូម Login ម្តងទៀត (Session ផុតកំណត់) / Please log in again',
      );
    }
    if (body is Map) {
      final errors = body['errors'];
      if (errors is Map && errors.isNotEmpty) {
        throw ApiException((errors.values.first as List).first.toString());
      }
      if (body['message'] != null) throw ApiException(body['message']);
    }
    throw ApiException('Server error (${response.statusCode})');
  }

  static Future<dynamic> _get(
    String path, {
    Map<String, String> extra = const {},
  }) async {
    // Mock mode answers from the bundled catalogue (data/mock_backend.dart)
    if (MockBackend.enabled) {
      final data = await MockBackend.get(path);
      if (data == null) throw ApiException(_mockOnly);
      return data;
    }
    return _handle(
      await http.get(
        Uri.parse('$baseUrl$path'),
        headers: {..._headers, ...extra},
      ),
    );
  }

  static Future<dynamic> _post(
    String path, [
    Map<String, dynamic>? data,
    Map<String, String> extra = const {},
  ]) async {
    if (MockBackend.enabled) {
      if (path == '/login') {
        final session = MockBackend.login(
          '${data?['email'] ?? ''}',
          '${data?['password'] ?? ''}',
        );
        if (session != null) return session;
        throw ApiException('Mock mode: use user@phoneshop.com / user123');
      }
      throw ApiException(_mockOnly);
    }
    return _handle(
      await http.post(
        Uri.parse('$baseUrl$path'),
        headers: {..._headers, ...extra},
        body: jsonEncode(data ?? {}),
      ),
    );
  }

  static const _mockOnly =
      'Mock mode: this needs the real shop server (run without MOCK_DATA)';

  static Future<dynamic> _put(String path, Map<String, dynamic> data) async =>
      _handle(
        await http.put(
          Uri.parse('$baseUrl$path'),
          headers: _headers,
          body: jsonEncode(data),
        ),
      );

  // ---------- Auth ----------

  static Future<User> _saveSession(Map<String, dynamic> data) async {
    token = data['token'];
    currentUser = User.fromJson(data['user']);
    // Remembered securely, so the next launch is already logged in
    await SessionStore.save(token!, Map<String, dynamic>.from(data['user']));
    loggedIn.value++; // AccountSync brings the account's ♥ and cart over
    return currentUser!;
  }

  // Goes up on every login, so others can react (see hooks/account_sync.dart)
  static final loggedIn = ValueNotifier<int>(0);

  // Runs just before logging out, while the token still works
  static Future<void> Function()? beforeLogout;
  // Runs just after logging out
  static void Function()? afterLogout;

  static void _forgetSession() {
    token = null;
    currentUser = null;
    SessionStore.clear();
  }

  // Called once at launch: logs back in with the saved token (instantly,
  // from the saved details), then checks it with the server in the
  // background; an expired token is forgotten.
  static Future<void> restoreSession() async {
    if (MockBackend.enabled) return;
    final saved = await SessionStore.read();
    if (saved == null) return;
    token = saved.$1;
    try {
      currentUser = User.fromJson(saved.$2);
    } catch (_) {
      _forgetSession();
      return;
    }
    // Fresh details (name, picture…) without holding up the launch
    _get('/me')
        .then((data) {
          if (token == null || data is! Map) return;
          currentUser = User.fromJson(Map<String, dynamic>.from(data));
          SessionStore.saveUser(Map<String, dynamic>.from(data));
        })
        .catchError((_) {});
  }

  static Future<User> login(String email, String password) async =>
      _saveSession(
        await _post('/login', {'email': email, 'password': password}),
      );

  static bool get isLoggedIn => token != null;

  // The logged-in customer's own details, password (kept when empty) and picture
  static Future<User> updateProfile({
    required String name,
    required String email,
    required String phone,
    required String address,
    String password = '',
    XFile? avatar,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/profile'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    });
    request.fields.addAll({
      'name': name,
      'email': email,
      'phone': phone,
      'address': address,
      if (password.isNotEmpty) 'password': password,
    });
    if (avatar != null) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'avatar',
          await avatar.readAsBytes(),
          filename: avatar.name,
        ),
      );
    }
    final response = await http.Response.fromStream(await request.send());
    final data = Map<String, dynamic>.from(_handle(response));
    await SessionStore.saveUser(data);
    return currentUser = User.fromJson(data);
  }

  // '' when the shop hasn't set up Google login (GOOGLE_CLIENT_ID in the API's .env)
  static Future<String> fetchGoogleClientId() async =>
      ((await _get('/auth/google-config'))['client_id'] ?? '') as String;

  // The API checks the Google ID token, then logs in (or creates) the matching account
  static Future<User> loginWithGoogle(String idToken) async =>
      _saveSession(await _post('/auth/google', {'id_token': idToken}));

  static Future<User> register(
    String name,
    String email,
    String phone,
    String address,
    String password,
  ) async => _saveSession(
    await _post('/register', {
      'name': name,
      'email': email,
      'phone': phone,
      'address': address,
      'password': password,
    }),
  );

  static Future<void> logout() async {
    try {
      await beforeLogout?.call();
    } catch (_) {}
    try {
      await _post('/logout');
    } catch (_) {
      // Token may already be invalid; log out locally anyway
    }
    _forgetSession();
    afterLogout?.call();
    await GoogleAuth.signOut();
  }

  // Closes the customer's own account for good, then logs out here.
  // [password], or for Google accounts [confirm] = "DELETE".
  static Future<void> deleteAccount({
    String password = '',
    String confirm = '',
  }) async {
    _handle(
      await http.delete(
        Uri.parse('$baseUrl/me'),
        headers: _headers,
        body: jsonEncode({
          if (password.isNotEmpty) 'password': password,
          if (confirm.isNotEmpty) 'confirm': confirm,
        }),
      ),
    );
    _forgetSession();
    afterLogout?.call(); // ♥ and cart off this phone too
    await GoogleAuth.signOut();
  }

  // ---------- Saved delivery addresses (besides the account's own) ----------

  static Future<List<(int, String, String)>> fetchAddresses() async => [
    for (final a in await _get('/addresses') as List)
      (a['id'] as int, '${a['label']}', '${a['address']}'),
  ];

  static Future<void> saveAddress(String label, String address) async =>
      _post('/addresses', {'label': label, 'address': address});

  static Future<void> deleteAddress(int id) async => _handle(
    await http.delete(Uri.parse('$baseUrl/addresses/$id'), headers: _headers),
  );

  // ---------- Telegram bot ----------

  // (bot switched on, this account connected)
  static Future<(bool, bool)> fetchTelegram() async {
    final Map data = await _get('/telegram');
    return (data['enabled'] == true, data['connected'] == true);
  }

  // The one-time t.me link that connects this account
  static Future<String> telegramLink() async =>
      '${(await _post('/telegram/link') as Map)['url']}';

  static Future<bool> telegramConnected() async =>
      (await _get('/telegram/check') as Map)['connected'] == true;

  static Future<void> disconnectTelegram() async => _handle(
    await http.delete(Uri.parse('$baseUrl/telegram'), headers: _headers),
  );

  // Admin: the bot's name and which of the team get its messages
  static Future<Map<String, dynamic>> fetchTelegramTeam() async =>
      Map<String, dynamic>.from(await _get('/admin/telegram') as Map);

  static Future<int> sendTelegramTest() async =>
      ((await _post('/admin/telegram/test') as Map)['sent'] as num).toInt();

  // ---------- ♥ and cart kept on the account ----------

  static Future<(List<int>, List<Map<String, dynamic>>)> fetchSaved() async {
    final Map data = await _get('/me/saved');
    return _saved(data);
  }

  static Future<(List<int>, List<Map<String, dynamic>>)> saveSaved(
    List<int> favorites,
    List<Map<String, dynamic>> cart,
  ) async =>
      _saved(await _put('/me/saved', {'favorites': favorites, 'cart': cart}));

  static (List<int>, List<Map<String, dynamic>>) _saved(dynamic data) => (
    [for (final id in data['favorites'] as List) (id as num).toInt()],
    [for (final l in data['cart'] as List) Map<String, dynamic>.from(l)],
  );

  // ---------- Products ----------

  static Future<List<Phone>> fetchPhones({
    String search = '',
    String brand = '',
    int? categoryId,
  }) async {
    final query = Uri(
      queryParameters: {
        if (search.isNotEmpty) 'search': search,
        if (brand.isNotEmpty) 'brand': brand,
        if (categoryId != null) 'category_id': '$categoryId',
      },
    ).query;
    final List data = await _get('/products${query.isEmpty ? '' : '?$query'}');
    return data.map((e) => Phone.fromJson(e)).toList();
  }

  // The best-selling phones in stock with how many were sold, best first
  // (topped up with featured phones, sold = 0, while there are few sales)
  static Future<List<(Phone, int)>> fetchBestSellers() async {
    final List data = await _get('/best-sellers');
    return [
      for (final e in data)
        (Phone.fromJson(e), int.tryParse('${e['sold'] ?? 0}') ?? 0),
    ];
  }

  // {brands: [...], categories: [{id, name, brands: [...]}]} for the store menu
  static Future<Map<String, dynamic>> fetchMenu() async {
    final menu = Map<String, dynamic>.from(await _get('/menu'));
    // The shop's riel rate, for "≈ ៛" next to prices
    final rate = int.tryParse('${menu['khr_rate'] ?? ''}');
    if (rate != null) Riel.rate.value = rate;
    return menu;
  }

  // Cambodia's provinces ('') → districts → communes → villages, one level per call.
  // Cached: place names don't change while the app is open.
  static final Map<String, List<Location>> _locationCache = {};

  static Future<List<Location>> fetchLocations([String parent = '']) async {
    final cached = _locationCache[parent];
    if (cached != null) return cached;
    final List data = await _get(
      '/locations${parent.isEmpty ? '' : '?parent=$parent'}',
    );
    return _locationCache[parent] = data
        .map((e) => Location.fromJson(e))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchCategories() async {
    final List data = await _get('/categories');
    return data.cast<Map<String, dynamic>>();
  }

  // ---------- Orders (customer) ----------

  // Orders placed without logging in: order id → its access token.
  // Kept while the app is open, so the guest can still see, pay and cancel them.
  static final Map<int, String> guestOrderTokens = {};

  // Guest orders go through /guest/... with the order's own token
  static String _orderPath(int orderId) => guestOrderTokens.containsKey(orderId)
      ? '/guest/orders/$orderId'
      : '/orders/$orderId';

  static Map<String, String> _orderHeaders(int orderId) => {
    if (guestOrderTokens[orderId] != null)
      'X-Order-Token': guestOrderTokens[orderId]!,
  };

  static Future<Order> placeOrder({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
    required String customerName,
    required String customerEmail,
    required String phone,
    required String address,
    String voucherCode = '',
  }) async {
    final data = await _post('/orders', {
      'customer_name': customerName,
      'customer_email': customerEmail,
      'phone': phone,
      'address': address,
      'payment_method': paymentMethod,
      'items': items,
      if (voucherCode.isNotEmpty) 'voucher_code': voucherCode,
    });
    return Order.fromJson(data);
  }

  // What the order will cost with delivery and a code, before placing it.
  // A bad code throws ApiException with the reason ("កូដនេះផុតកំណត់ហើយ").
  static Future<Quote> quote({
    required List<Map<String, dynamic>> items,
    String address = '',
    String voucherCode = '',
  }) async => Quote.fromJson(
    Map<String, dynamic>.from(
      await _post('/orders/quote', {
        'items': items,
        'address': address,
        if (voucherCode.isNotEmpty) 'voucher_code': voucherCode,
      }),
    ),
  );

  // The account's orders, plus any placed as a guest in this session (newest first)
  static Future<List<Order>> fetchMyOrders() async {
    final orders = <Order>[];
    if (isLoggedIn) {
      final List data = await _get('/orders');
      orders.addAll(data.map((e) => Order.fromJson(e)));
    }
    for (final id in guestOrderTokens.keys) {
      orders.add(
        Order.fromJson(await _get(_orderPath(id), extra: _orderHeaders(id))),
      );
    }
    orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return orders;
  }

  // "I have paid": the admin then checks the shop's bank app and confirms it.
  // The transaction ID is optional; it only helps the admin find the payment.
  static Future<Order> submitPayment(
    int orderId, [
    String transactionRef = '',
  ]) async => Order.fromJson(
    await _post('${_orderPath(orderId)}/pay', {
      if (transactionRef.trim().isNotEmpty)
        'transaction_ref': transactionRef.trim(),
    }, _orderHeaders(orderId)),
  );

  // Asks the server to check with Bakong. Returns the order (paid once the
  // money arrived) and whether Bakong could not be reached just now.
  static Future<(Order, bool)> checkPayment(int orderId) async {
    final data = Map<String, dynamic>.from(
      await _get(
        '${_orderPath(orderId)}/check-payment',
        extra: _orderHeaders(orderId),
      ),
    );
    return (Order.fromJson(data), data['bakong_down'] == true);
  }

  // One order with its latest tracking (the customer's own, or a guest order via its token)
  static Future<Order> fetchOrder(int orderId) async => Order.fromJson(
    await _get(_orderPath(orderId), extra: _orderHeaders(orderId)),
  );

  // The customer confirms the parcel arrived
  static Future<Order> confirmReceived(int orderId) async => Order.fromJson(
    await _post(
      '${_orderPath(orderId)}/received',
      null,
      _orderHeaders(orderId),
    ),
  );

  static Future<Order> cancelOrder(int orderId) async => Order.fromJson(
    await _post('${_orderPath(orderId)}/cancel', null, _orderHeaders(orderId)),
  );

  // Takes a cancelled order off the customer's own list (the shop keeps it)
  static Future<void> hideOrder(int orderId) async => _handle(
    await http.delete(Uri.parse('$baseUrl/orders/$orderId'), headers: _headers),
  );

  static Future<Map<String, dynamic>> fetchPaymentInfo() async =>
      Map<String, dynamic>.from(await _get('/payment-info'));

  // ---------- Admin ----------

  // Stock level the admin is warned at; kept up to date by the dashboard,
  // which is the first thing an admin sees
  static int lowStockThreshold = 3;

  static Future<Map<String, dynamic>> fetchDashboard() async {
    final stats = Map<String, dynamic>.from(await _get('/admin/dashboard'));
    lowStockThreshold = stats['low_stock_threshold'] ?? lowStockThreshold;
    return stats;
  }

  static Future<List<Customer>> fetchCustomers() async {
    final List data = await _get('/admin/customers');
    return data.map((e) => Customer.fromJson(e)).toList();
  }

  // [password] empty = keep the customer's current password
  static Future<void> updateCustomer(
    int customerId, {
    required String name,
    required String email,
    required String phone,
    required String address,
    String password = '',
  }) async {
    await _put('/admin/customers/$customerId', {
      'name': name,
      'email': email,
      'phone': phone,
      'address': address,
      if (password.isNotEmpty) 'password': password,
    });
  }

  // Disable or re-enable a customer's account
  static Future<void> setCustomerBlocked(int customerId, bool blocked) async {
    await _put('/admin/customers/$customerId/blocked', {'blocked': blocked});
  }

  static Future<void> deleteCustomer(int customerId) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/customers/$customerId'),
      headers: _headers,
    ),
  );

  // The admin gave a cancelled order's money back; [note] e.g. "ABA", "cash"
  static Future<Order> markRefunded(int orderId, [String note = '']) async =>
      Order.fromJson(
        await _post('/admin/orders/$orderId/refunded', {
          if (note.isNotEmpty) 'note': note,
        }),
      );

  static Future<void> deleteOrder(int orderId) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/orders/$orderId'),
      headers: _headers,
    ),
  );

  // Orders placed after [after]: {latest_id, count, orders (newest 5)}.
  // Without [after], only latest_id, as a starting point.
  static Future<Map<String, dynamic>> fetchNewOrders({int? after}) async =>
      Map<String, dynamic>.from(
        await _get('/admin/orders/new${after == null ? '' : '?after=$after'}'),
      );

  static Future<List<Order>> fetchAllOrders({String status = ''}) async {
    final List data = await _get(
      '/admin/orders${status.isEmpty ? '' : '?status=$status'}',
    );
    return data.map((e) => Order.fromJson(e)).toList();
  }

  // [location] and [note] describe the tracking step a status change creates
  static Future<Order> updateOrder(
    int orderId, {
    String? status,
    String? paymentStatus,
    String? courier,
    String? trackingNumber,
    String? location,
    String? note,
  }) async => Order.fromJson(
    await _put('/admin/orders/$orderId', {
      'status': ?status,
      'payment_status': ?paymentStatus,
      'courier': ?courier,
      'tracking_number': ?trackingNumber,
      'location': ?location,
      'note': ?note,
    }),
  );

  // A delivery update without a status change, e.g. "ដល់សាខា បាត់ដំបង"
  static Future<Order> addTracking(
    int orderId, {
    String location = '',
    String note = '',
  }) async => Order.fromJson(
    await _post('/admin/orders/$orderId/tracking', {
      if (location.isNotEmpty) 'location': location,
      if (note.isNotEmpty) 'note': note,
    }),
  );

  static Future<void> markReceivedSeen() async {
    await _post('/admin/orders/received-seen');
  }

  // Corrects a step typed wrongly; an empty value clears that field
  static Future<Order> updateTracking(
    int orderId,
    int stepId, {
    String location = '',
    String note = '',
  }) async => Order.fromJson(
    await _put('/admin/orders/$orderId/tracking/$stepId', {
      'location': location,
      'note': note,
    }),
  );

  // Create when id is null, otherwise update. Sent as multipart so an image can be attached.
  static Future<Phone> saveProduct(
    Map<String, String> fields, {
    int? id,
    XFile? image,
    Map<String, XFile> colorImages = const {},
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/admin/products${id == null ? '' : '/$id'}'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    });
    request.fields.addAll(fields);
    if (image != null) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'image',
          await image.readAsBytes(),
          filename: image.name,
        ),
      );
    }
    // One picture per colour: color_images[Blue], color_images[Red], ...
    for (final entry in colorImages.entries) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'color_images[${entry.key}]',
          await entry.value.readAsBytes(),
          filename: entry.value.name,
        ),
      );
    }
    final response = await http.Response.fromStream(await request.send());
    return Phone.fromJson(_handle(response));
  }

  static Future<void> deleteProduct(int id) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/products/$id'),
      headers: _headers,
    ),
  );

  // ---------- Bank accounts for KHQR payment ----------

  static Future<List<PaymentAccount>> fetchPaymentAccounts() async {
    final List data = await _get('/admin/payment-accounts');
    return [
      for (final e in data)
        PaymentAccount.fromJson(Map<String, dynamic>.from(e)),
    ];
  }

  // Create when id is null, otherwise update. Multipart, so a QR can be attached.
  static Future<PaymentAccount> savePaymentAccount(
    Map<String, String> fields, {
    int? id,
    XFile? qr,
    bool removeQr = false,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/admin/payment-accounts${id == null ? '' : '/$id'}'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    });
    request.fields.addAll(fields);
    if (removeQr) request.fields['remove_qr'] = '1';
    if (qr != null) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'qr_image',
          await qr.readAsBytes(),
          filename: qr.name,
        ),
      );
    }
    final response = await http.Response.fromStream(await request.send());
    return PaymentAccount.fromJson(
      Map<String, dynamic>.from(_handle(response)),
    );
  }

  static Future<void> deletePaymentAccount(int id) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/payment-accounts/$id'),
      headers: _headers,
    ),
  );

  // ---------- Forgot password (code by e-mail) ----------

  // Same answer whether or not the e-mail has an account
  static Future<String> requestPasswordCode(String email) async {
    final Map data = await _post('/password/code', {'email': email});
    return '${data['message']}';
  }

  static Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
  }) async => _post('/password/reset', {
    'email': email,
    'code': code,
    'password': password,
    'password_confirmation': password,
  });

  // ---------- 🔔 In-app notices ----------

  static Future<(int, List<Notice>)> fetchNotices() async {
    final Map data = await _get('/notices');
    return (
      (data['unread'] as num).toInt(),
      [
        for (final n in data['notices'] as List)
          Notice.fromJson(Map<String, dynamic>.from(n)),
      ],
    );
  }

  static Future<void> markNoticesRead() async => _post('/notices/read');

  // ---------- Trade-in ----------

  static Future<List<TradeIn>> fetchMyTradeIns() async => [
    for (final t in await _get('/trade-ins') as List)
      TradeIn.fromJson(Map<String, dynamic>.from(t)),
  ];

  static Future<TradeIn> sendTradeIn(
    Map<String, String> fields,
    List<XFile> photos,
  ) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/trade-ins'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    });
    request.fields.addAll(fields);
    for (final photo in photos) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'photos[]',
          await photo.readAsBytes(),
          filename: photo.name,
        ),
      );
    }
    final response = await http.Response.fromStream(await request.send());
    return TradeIn.fromJson(Map<String, dynamic>.from(_handle(response)));
  }

  // accept, decline or cancel
  static Future<TradeIn> moveTradeIn(int id, String action) async =>
      TradeIn.fromJson(
        Map<String, dynamic>.from(await _post('/trade-ins/$id/$action')),
      );

  static Future<List<TradeIn>> fetchAllTradeIns([String status = '']) async => [
    for (final t
        in await _get(
              '/admin/trade-ins${status.isEmpty ? '' : '?status=$status'}',
            )
            as List)
      TradeIn.fromJson(Map<String, dynamic>.from(t)),
  ];

  static Future<TradeIn> offerTradeIn(
    int id,
    double amount,
    String note,
  ) async => TradeIn.fromJson(
    Map<String, dynamic>.from(
      await _put('/admin/trade-ins/$id/offer', {
        'offer_amount': amount,
        if (note.isNotEmpty) 'admin_note': note,
      }),
    ),
  );

  static Future<TradeIn> rejectTradeIn(int id, String note) async =>
      TradeIn.fromJson(
        Map<String, dynamic>.from(
          await _post('/admin/trade-ins/$id/reject', {
            if (note.isNotEmpty) 'admin_note': note,
          }),
        ),
      );

  static Future<TradeIn> completeTradeIn(int id) async => TradeIn.fromJson(
    Map<String, dynamic>.from(await _post('/admin/trade-ins/$id/complete')),
  );

  // ---------- Sales reports and staff (admin) ----------

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<Map<String, dynamic>> fetchSalesReport(
    DateTime from,
    DateTime to,
  ) async => Map<String, dynamic>.from(
    await _get('/admin/reports/sales?from=${_day(from)}&to=${_day(to)}'),
  );

  // The same days as a CSV file for Excel: (file name, bytes)
  static Future<(String, Uint8List)> downloadSalesCsv(
    DateTime from,
    DateTime to,
  ) async {
    final response = await http.get(
      Uri.parse(
        '$baseUrl/admin/reports/sales.csv?from=${_day(from)}&to=${_day(to)}',
      ),
      headers: {..._headers, 'Accept': 'text/csv'},
    );
    if (response.statusCode != 200) _handle(response);
    return ('ps168-sales-${_day(from)}-to-${_day(to)}.csv', response.bodyBytes);
  }

  static Future<List<Map<String, dynamic>>> fetchStaff() async => [
    for (final s in await _get('/admin/staff') as List)
      Map<String, dynamic>.from(s),
  ];

  // Create when id is null; otherwise new name/phone, and password if given
  static Future<void> saveStaff(Map<String, dynamic> fields, {int? id}) async {
    if (id == null) {
      await _post('/admin/staff', fields);
    } else {
      await _put('/admin/staff/$id', fields);
    }
  }

  static Future<void> deleteStaff(int id) async => _handle(
    await http.delete(Uri.parse('$baseUrl/admin/staff/$id'), headers: _headers),
  );

  // ---------- IMEI and warranty (admin) ----------

  // The IMEIs of one order line; returns them as saved
  static Future<List<String>> setImeis(int itemId, List<String> imeis) async {
    final Map data = await _put('/admin/order-items/$itemId/imeis', {
      'imeis': imeis,
    });
    return [for (final i in data['imeis'] as List) '$i'];
  }

  // Who bought the phone with this IMEI, and until when it is covered
  static Future<Map<String, dynamic>> lookupWarranty(String imei) async =>
      Map<String, dynamic>.from(
        await _get('/admin/warranty/${Uri.encodeComponent(imei)}'),
      );

  // ---------- Vouchers and delivery prices (admin) ----------

  static Future<(List<Voucher>, ShippingRates)> fetchVouchers() async {
    final Map data = await _get('/admin/vouchers');
    return (
      [
        for (final e in data['vouchers'] as List)
          Voucher.fromJson(Map<String, dynamic>.from(e)),
      ],
      ShippingRates.fromJson(Map<String, dynamic>.from(data['shipping'])),
    );
  }

  // The admin's page also shows the riel rate; read it from the same answer
  static Future<int> fetchKhrRate() async =>
      int.tryParse('${(await _get('/admin/vouchers'))['khr_rate']}') ?? 4100;

  static Future<int> saveKhrRate(int rate) async {
    final Map data = await _put('/admin/settings/khr-rate', {'khr_rate': rate});
    Riel.rate.value = (data['khr_rate'] as num).toInt();
    return Riel.rate.value;
  }

  // One phone, fresh (a 🔔 about it opens it)
  static Future<Phone> fetchPhone(int id) async =>
      Phone.fromJson(Map<String, dynamic>.from(await _get('/products/$id')));

  // ---------- "Tell me when it's back in stock" ----------

  // "7|Blue|256GB" for each alert ("7|" when any colour/size)
  static Future<Set<String>> fetchStockAlerts() async => {
    for (final a in await _get('/stock-alerts') as List)
      '${a['product_id']}|${a['variant'] ?? ''}',
  };

  static Future<void> setStockAlert(
    int productId, {
    required bool on,
    String color = '',
    String storage = '',
  }) async {
    final body = {
      if (color.isNotEmpty) 'color': color,
      if (storage.isNotEmpty) 'storage': storage,
    };
    if (on) {
      await _post('/products/$productId/stock-alert', body);
    } else {
      _handle(
        await http.delete(
          Uri.parse('$baseUrl/products/$productId/stock-alert'),
          headers: _headers,
          body: jsonEncode(body),
        ),
      );
    }
  }

  // ---------- Activity log (admin) ----------

  // Who on the team changed what, newest first; [userId] for one person
  static Future<List<Map<String, dynamic>>> fetchActivity({
    int? userId,
  }) async => [
    for (final a
        in await _get(
              '/admin/activity${userId == null ? '' : '?user_id=$userId'}',
            )
            as List)
      Map<String, dynamic>.from(a),
  ];

  // ---------- Reviews (admin) ----------

  static Future<List<Map<String, dynamic>>> fetchAllReviews() async => [
    for (final r in await _get('/admin/reviews') as List)
      Map<String, dynamic>.from(r),
  ];

  static Future<bool> setReviewHidden(int id, bool hidden) async =>
      (await _put('/admin/reviews/$id/hidden', {'hidden': hidden}))['hidden'] ==
      true;

  static Future<Voucher> saveVoucher(Voucher voucher) async {
    final data = voucher.id == null
        ? await _post('/admin/vouchers', voucher.toJson())
        : await _put('/admin/vouchers/${voucher.id}', voucher.toJson());
    return Voucher.fromJson(Map<String, dynamic>.from(data));
  }

  static Future<void> deleteVoucher(int id) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/vouchers/$id'),
      headers: _headers,
    ),
  );

  static Future<ShippingRates> saveShipping(ShippingRates rates) async =>
      ShippingRates.fromJson(
        Map<String, dynamic>.from(
          await _put('/admin/settings/shipping', {
            'phnom_penh': rates.phnomPenh,
            'province': rates.province,
            'free_over': rates.freeOver,
          }),
        ),
      );

  // ---------- Live shopping ----------

  static Future<LiveSession> fetchLive() async =>
      LiveSession.fromJson(Map<String, dynamic>.from(await _get('/live')));

  // Comments, oldest first; [after] = the last id already shown, to get only new ones
  static Future<List<LiveComment>> fetchLiveComments({int after = 0}) async {
    final data = await _get(
      '/live/comments${after > 0 ? '?after=$after' : ''}',
    );
    return [
      for (final c in data as List)
        LiveComment.fromJson(Map<String, dynamic>.from(c)),
    ];
  }

  static Future<LiveComment> postLiveComment(String message) async =>
      LiveComment.fromJson(
        Map<String, dynamic>.from(
          await _post('/live/comments', {'message': message}),
        ),
      );

  // Admin: start / update the live (empty [youtube] ends it)
  static Future<LiveSession> updateLive({
    required String youtube,
    required String title,
    required List<int> productIds,
  }) async => LiveSession.fromJson(
    Map<String, dynamic>.from(
      await _put('/admin/live', {
        'youtube': youtube,
        'title': title,
        'product_ids': productIds,
      }),
    ),
  );

  static Future<void> deleteLiveComment(int id) async => _handle(
    await http.delete(
      Uri.parse('$baseUrl/admin/live/comments/$id'),
      headers: _headers,
    ),
  );

  // ---------- Reviews ----------

  static Future<ReviewSummary> fetchReviews(int productId) async =>
      ReviewSummary.fromJson(
        Map<String, dynamic>.from(await _get('/products/$productId/reviews')),
      );

  // Only works for a customer who received this phone; writing again edits it
  static Future<Review> postReview(
    int productId, {
    required int rating,
    String comment = '',
  }) async => Review.fromJson(
    Map<String, dynamic>.from(
      await _post('/products/$productId/reviews', {
        'rating': rating,
        'comment': comment,
      }),
    ),
  );
}
