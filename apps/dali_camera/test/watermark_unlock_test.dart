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

class SuccessfulUnlock extends FixedWatermarkEntitlement {
  SuccessfulUnlock() : super(unlocked: false);

  @override
  Future<void> purchase() async {
    unlocked = true;
    notifyListeners();
  }

  @override
  Future<void> restore() => purchase();
}

void main() {
  for (final restoring in [false, true]) {
    test(
      '${restoring ? 'Restoring' : 'Buying'} Lifetime removes visible watermark and keeps hidden watermark access',
      () async {
        SharedPreferences.setMockInitialValues({});
        final entitlement = SuccessfulUnlock();
        final host = FakeHost();
        final camera = CameraController(
          host: host,
          register: false,
          watermarkEntitlement: entitlement,
        );
        await camera.initialize();
        expect(camera.watermark, isTrue);
        expect(camera.visibleWatermarkRemoved, isFalse);
        var changes = 0;
        camera.addListener(() => changes++);
        if (restoring) {
          await camera.restoreWatermarkUnlock();
        } else {
          await camera.purchaseWatermarkUnlock();
        }
        expect(changes, greaterThan(0));
        expect(camera.watermark, isFalse);
        expect(camera.visibleWatermarkRemoved, isTrue);
        expect(camera.metadataHiddenWatermarkEnabled, isTrue);
        expect(camera.pixelHiddenWatermarkEnabled, isTrue);
        camera.watermark = true;
        expect(
          camera.watermark,
          isFalse,
          reason: 'Legacy settings cannot re-enable the signature after unlock',
        );
        await camera.capturePhoto(review: false);
        final recipe =
            (jsonDecode(host.capturedDebug!) as Map)['captureRecipe'] as Map;
        expect(recipe['watermark'], isFalse);
        expect(recipe['hiddenWatermarkPixels'], isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getBool('watermarkRemoved'),
          isNull,
          reason: 'Paid access must not create a separate permanent bypass',
        );
        camera.dispose();
        entitlement.dispose();
      },
    );
  }

  test(
    'Existing Lifetime owners get visible removal on app initialization',
    () async {
      SharedPreferences.setMockInitialValues({'watermark': true});
      final camera = CameraController(
        host: FakeHost(),
        watermarkEntitlement: FixedWatermarkEntitlement(),
      );
      await camera.initialize();
      expect(camera.watermark, isFalse);
      expect(camera.visibleWatermarkRemoved, isTrue);
      await camera.pause();
      camera.dispose();
    },
  );

  test('Incomplete purchase does not remove the visible watermark', () async {
    final camera = CameraController(
      host: FakeHost(),
      register: false,
      watermarkEntitlement: FixedWatermarkEntitlement(unlocked: false),
    );
    await camera.purchaseWatermarkUnlock();
    expect(camera.watermark, isTrue);
    expect(camera.visibleWatermarkRemoved, isFalse);
    camera.dispose();
  });

  testWidgets(
    'Visible watermark setting advertises Lifetime removal and updates after purchase',
    (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'Dali Cam',
        packageName: 'com.dalifin.camera',
        version: '1.0.1',
        buildNumber: '18',
        buildSignature: '',
      );
      final entitlement = SuccessfulUnlock();
      final camera = CameraController(
        host: FakeHost(),
        register: false,
        watermarkEntitlement: entitlement,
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
      expect(find.text('Lifetime watermark unlock'), findsOneWidget);
      expect(find.text('Visible watermark removal'), findsOneWidget);
      await tester.tap(find.byKey(const Key('purchaseWatermarkUnlock')));
      await tester.pumpAndSettle();
      expect(camera.watermark, isFalse);
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Removed from new photos with your Lifetime unlock.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
      entitlement.dispose();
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
