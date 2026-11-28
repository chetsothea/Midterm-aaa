import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The phones this customer opened last, newest first. Kept on this phone only.
class RecentlyViewed extends ChangeNotifier {
  RecentlyViewed._();
  static final RecentlyViewed instance = RecentlyViewed._();

  static const _key = 'recently_viewed';
  static const max = 10;

  final List<int> _ids = [];

  List<int> get ids => List.unmodifiable(_ids);

  // Called once before the app starts
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _ids
        ..clear()
        ..addAll((prefs.getStringList(_key) ?? []).map(int.parse).take(max));
    } catch (_) {
      // Nothing saved (or no storage): start empty
    }
  }

  void add(int phoneId) {
    if (_ids.isNotEmpty && _ids.first == phoneId) return;
    _ids
      ..remove(phoneId)
      ..insert(0, phoneId);
    if (_ids.length > max) _ids.removeRange(max, _ids.length);
    notifyListeners();
    _save();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, [for (final id in _ids) '$id']);
    } catch (_) {
      // Not remembered this time
    }
  }
}
