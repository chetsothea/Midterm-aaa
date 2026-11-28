import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'api_service.dart';
import 'models/phone.dart';

// "iPhone 17 Pro Max · $1139.05\nhttps://shop/p/8": the phone's link with a
// line people can read before they tap it
String shareText(Phone phone) =>
    '${phone.name} · \$${phone.price.toStringAsFixed(2)}\n${ApiService.shareUrl(phone.id)}';

// The share sheet (Telegram, Facebook, Messenger ...); where there is none
// (a desktop browser) the link is copied. Returns true when it was copied.
Future<bool> sharePhone(Phone phone) async {
  final text = shareText(phone);
  try {
    final result = await SharePlus.instance.share(
      ShareParams(text: text, subject: phone.name),
    );
    if (result.status != ShareResultStatus.unavailable) return false;
  } catch (_) {
    // No share sheet here: copy instead
  }
  await Clipboard.setData(ClipboardData(text: text));
  return true;
}
