import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone_test.dart' as phone;
import 'bridge_test.dart' as bridge;
import 'photo_location_test.dart' as metadata;
import 'review_return_test.dart' as review;
import 'shooting_modes_test.dart' as modes;

void main() {
  Map<String, Object> settings = {};
  const retainedKeys = {'history', 'pendingCaptureRecipe'};
  setUp(() async {
    final prefs = await SharedPreferences.getInstance();
    settings = {
      for (final key in prefs.getKeys())
        if (!retainedKeys.contains(key)) key: prefs.get(key)!,
    };
  });
  tearDown(() async {
    await CameraHostApi().stop();
    final prefs = await SharedPreferences.getInstance();
    for (final key
        in prefs
            .getKeys()
            .where((key) => !retainedKeys.contains(key))
            .toList()) {
      if (!settings.containsKey(key)) await prefs.remove(key);
    }
    for (final entry in settings.entries) {
      switch (entry.value) {
        case final bool value:
          await prefs.setBool(entry.key, value);
        case final int value:
          await prefs.setInt(entry.key, value);
        case final double value:
          await prefs.setDouble(entry.key, value);
        case final String value:
          await prefs.setString(entry.key, value);
        case final List<String> value:
          await prefs.setStringList(entry.key, value);
      }
    }
  });
  modes.main();
  metadata.main();
  review.main();
  bridge.main();
  phone.main();
}
