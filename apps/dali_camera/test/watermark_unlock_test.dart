import 'dart:convert';

import 'package:dali_camera/app_settings.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera/watermark_entitlement.dart';
import 'package:dali_camera/camera_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

void main() {
  test(
    'Free enable persists locally and survives relaunch without a store',
    () async {
      SharedPreferences.setMockInitialValues({});
      final access = LocalWatermarkEntitlement();
      await access.initialize();
      expect(access.unlocked, isFalse);
      await access.enable();
      expect(access.unlocked, isTrue);
      expect(access.enabling, isFalse);
      final restored = LocalWatermarkEntitlement();
      await restored.initialize();
      expect(restored.unlocked, isTrue);
      access.dispose();
      restored.dispose();
    },
  );

  test('Previous paid unlocks remain enabled', () async {
    SharedPreferences.setMockInitialValues({'watermarkLifetimeUnlocked': true});
    final access = LocalWatermarkEntitlement();
    await access.initialize();
    expect(access.unlocked, isTrue);
    access.dispose();
  });

  test(
    'Enabling removes visible signature and preserves hidden watermark features',
    () async {
      SharedPreferences.setMockInitialValues({});
      final access = LocalWatermarkEntitlement();
      final host = FakeHost();
      final camera = CameraController(
        host: host,
        register: false,
        watermarkEntitlement: access,
      );
      await camera.initialize();
      expect(camera.watermark, isTrue);
      expect(camera.visibleWatermarkRemoved, isFalse);
      var changes = 0;
      camera.addListener(() => changes++);
      await camera.enableWatermarkFeatures();
      expect(changes, greaterThan(0));
      expect(camera.watermark, isFalse);
      expect(camera.visibleWatermarkRemoved, isTrue);
      expect(camera.metadataHiddenWatermarkEnabled, isTrue);
      expect(camera.pixelHiddenWatermarkEnabled, isTrue);
      camera.watermark = true;
      expect(camera.watermark, isFalse);
      await camera.capturePhoto(review: false);
      final recipe =
          (jsonDecode(host.capturedDebug!) as Map)['captureRecipe'] as Map;
      expect(recipe['watermark'], isFalse);
      expect(recipe['hiddenWatermarkPixels'], isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('watermarkRemoved'), isNull);
      camera.dispose();
      access.dispose();
    },
  );

  test('Leaving features disabled preserves the visible watermark', () async {
    SharedPreferences.setMockInitialValues({});
    final access = LocalWatermarkEntitlement();
    final camera = CameraController(
      host: FakeHost(),
      register: false,
      watermarkEntitlement: access,
    );
    await camera.initialize();
    expect(camera.watermark, isTrue);
    expect(camera.metadataHiddenWatermarkEnabled, isFalse);
    expect(camera.pixelHiddenWatermarkEnabled, isFalse);
    camera.dispose();
    access.dispose();
  });

  testWidgets(
    'Settings enables watermark features for free without payment controls',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Dali Cam',
        packageName: 'com.dalifin.camera',
        version: '1.0.1',
        buildNumber: '19',
        buildSignature: '',
      );
      final access = LocalWatermarkEntitlement();
      final camera = CameraController(
        host: FakeHost(),
        register: false,
        watermarkEntitlement: access,
      );
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settingsButton')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('photoSettingsGroup')));
      await tester.tap(find.byKey(const Key('photoSettingsGroup')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('visibleWatermarkSetting')),
      );
      await tester.tap(find.byKey(const Key('visibleWatermarkSetting')));
      await tester.pumpAndSettle();
      expect(find.text('Watermark features'), findsOneWidget);
      expect(find.text('Visible watermark removal'), findsOneWidget);
      expect(find.text('Restore purchases'), findsNothing);
      expect(find.textContaining('9.99'), findsNothing);
      await tester.tap(find.byKey(const Key('enableWatermarkFeatures')));
      await tester.pumpAndSettle();
      expect(camera.watermark, isFalse);
      expect(access.unlocked, isTrue);
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Removed from new photos with watermark features enabled.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
      access.dispose();
    },
  );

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
