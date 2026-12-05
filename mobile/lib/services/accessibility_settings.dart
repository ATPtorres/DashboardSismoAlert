import 'package:flutter/foundation.dart';

import 'local_store.dart';

class AccessibilitySettings extends ChangeNotifier {
  AccessibilitySettings(this._store);

  final LocalStore _store;
  bool _largeText = false;

  bool get largeText => _largeText;

  Future<void> load() async {
    _largeText = await _store.loadLargeTextEnabled();
    notifyListeners();
  }

  Future<void> setLargeText(bool enabled) async {
    await _store.saveLargeTextEnabled(enabled);
    _largeText = enabled;
    notifyListeners();
  }
}
