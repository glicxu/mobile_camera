import 'package:dali_camera/app_settings.dart';
import 'package:dali_camera/camera_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

void main() {
  testWidgets('Five version taps remove the watermark and survive relaunch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Dali Camera',
      packageName: 'com.dalifin.camera',
      version: '1.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final camera = CameraController(host: FakeHost(), register: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: camera,
            builder: (_, _) => AboutSettingsContent(
              onRemoveWatermark: camera.removeWatermarkPermanently,
              watermarkRemoved: camera.watermarkRemoved,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final version = find.byKey(const Key('appVersionButton'));
    for (var tap = 0; tap < 4; tap++) {
      await tester.tap(version);
      await tester.pump();
    }
    expect(camera.watermark, isTrue);
    expect(camera.watermarkRemoved, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('watermarkRemoved'), isNull);

    await tester.tap(version);
    await tester.pumpAndSettle();
    expect(camera.watermark, isFalse);
    expect(camera.watermarkRemoved, isTrue);
    expect(prefs.getBool('watermarkRemoved'), isTrue);
    expect(find.text('Watermark permanently removed'), findsWidgets);
    await tester.tap(version);
    await tester.pumpAndSettle();
    expect(camera.watermark, isFalse);
    await tester.pumpWidget(const SizedBox());
    camera.dispose();

    final restored = CameraController(host: FakeHost());
    await restored.initialize();
    expect(restored.watermarkRemoved, isTrue);
    expect(restored.watermark, isFalse);
    await restored.pause();
    restored.dispose();
  });
}
