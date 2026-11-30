import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class WatermarkEntitlement extends ChangeNotifier {
  bool get unlocked;
  bool get loading;
  bool get enabling;
  String? get message;

  Future<void> initialize();
  Future<void> enable();
}

/// Free, offline activation. Reuses the previous unlock key for existing owners.
class LocalWatermarkEntitlement extends WatermarkEntitlement {
  static const _entitlementKey = 'watermarkLifetimeUnlocked';
  bool _initialized = false;
  bool _unlocked = false;
  bool _loading = true;
  bool _enabling = false;
  String? _message;

  @override
  bool get unlocked => _unlocked;
  @override
  bool get loading => _loading;
  @override
  bool get enabling => _enabling;
  @override
  String? get message => _message;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      _unlocked = preferences.getBool(_entitlementKey) ?? false;
    } catch (_) {
      _message = 'Could not load watermark settings. Try enabling again.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  @override
  Future<void> enable() async {
    if (_loading || _enabling || _unlocked) return;
    _enabling = true;
    _message = null;
    notifyListeners();
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setBool(_entitlementKey, true)) {
        throw StateError('Could not save watermark settings');
      }
      _unlocked = true;
      _message = 'Watermark features enabled.';
    } catch (_) {
      _message = 'Could not save watermark settings. Please try again.';
    } finally {
      _enabling = false;
      notifyListeners();
    }
  }
}

class FixedWatermarkEntitlement extends WatermarkEntitlement {
  FixedWatermarkEntitlement({this.unlocked = true});

  @override
  bool unlocked;
  @override
  bool get loading => false;
  @override
  bool get enabling => false;
  @override
  String? get message => null;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> enable() async {
    unlocked = true;
    notifyListeners();
  }
}
