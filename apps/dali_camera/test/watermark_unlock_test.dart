import 'dart:convert';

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

  test('New output defaults are off, including after relaunch', () async {
    SharedPreferences.setMockInitialValues({});
    final host = FakeHost();
    final camera = CameraController(host: host);
    await camera.initialize();
    expect(camera.watermark, isFalse);
    expect(camera.hiddenWatermarkMode, 'off');
    expect(camera.saveCaptureDebug, isFalse);
    expect(camera.photoLocationEnabled, isFalse);
    expect(camera.photoOutputReviewPending, isFalse);
    expect(host.locationRequests.last, (false, false));
    await camera.capturePhoto(review: false);
    expect(host.capturedDebug, isNull);
    expect(host.effectsRecipe?['watermarkPath'], isNull);
    await camera.pause();
    camera.dispose();
    final restored = CameraController(host: host);
    await restored.initialize();
    expect(restored.watermark, isFalse);
    expect(restored.hiddenWatermarkMode, 'off');
    expect(restored.photoOutputReviewPending, isFalse);
    expect(restored.saveCaptureDebug, isFalse);
    expect(restored.photoLocationEnabled, isFalse);
    await restored.pause();
    restored.dispose();
  });

  test(
    'Free activation leaves choices unchanged; each hidden mode is explicit',
    () async {
      SharedPreferences.setMockInitialValues({});
      final access = LocalWatermarkEntitlement();
      final host = FakeHost();
      final camera = CameraController(host: host, watermarkEntitlement: access);
      await camera.initialize();
      await camera.setVisibleWatermark(true);
      await camera.enableWatermarkFeatures();
      expect(camera.watermark, isTrue);
      expect(camera.hiddenWatermarkMode, 'off');
      expect(camera.metadataHiddenWatermarkEnabled, isFalse);
      expect(camera.pixelHiddenWatermarkEnabled, isFalse);
      await camera.setVisibleWatermark(false);
      for (final mode in ['pixels', 'metadata', 'both', 'off']) {
        await camera.setHiddenWatermarkMode(mode);
        await camera.capturePhoto(review: false);
        final pixels = mode == 'pixels' || mode == 'both';
        final metadata = mode == 'metadata' || mode == 'both';
        if (mode == 'off') {
          expect(host.capturedDebug, isNull);
        } else {
          final payload = jsonDecode(host.capturedDebug!) as Map;
          expect(payload['schema'], isNull);
          expect(payload['hiddenWatermarkPixels'], pixels);
          expect(payload['hiddenWatermark'] != null, metadata);
          expect(payload['pixelWatermarkPayload'] != null, pixels);
        }
      }
      await camera.pause();
      camera.dispose();
      access.dispose();
    },
  );

  test(
    'Legacy removals and explicit output preferences survive migration',
    () async {
      SharedPreferences.setMockInitialValues({
        'watermarkRemoved': true,
        'watermarkLifetimeUnlocked': true,
        'watermarkOwnerId': 'existingOwner1234',
        'hiddenWatermarkMode': 'pixels',
        'saveCaptureDebug': false,
        'photoLocationEnabled': false,
      });
      final host = FakeHost();
      final camera = CameraController(
        host: host,
        watermarkEntitlement: LocalWatermarkEntitlement(),
      );
      await camera.initialize();
      expect(camera.watermark, isFalse);
      expect(camera.hiddenWatermarkMode, 'pixels');
      expect(camera.saveCaptureDebug, isFalse);
      expect(camera.photoLocationEnabled, isFalse);
      expect(camera.watermarkOwnerId, 'existingOwner1234');
      expect(camera.photoOutputReviewPending, isTrue);
      await camera.setVisibleWatermark(true);
      await camera.acknowledgePhotoOutputSettings();
      await camera.pause();
      camera.dispose();
      final restored = CameraController(
        host: host,
        watermarkEntitlement: LocalWatermarkEntitlement(),
      );
      await restored.initialize();
      expect(restored.watermark, isTrue);
      expect(restored.hiddenWatermarkMode, 'pixels');
      expect(restored.photoOutputReviewPending, isFalse);
      await restored.setVisibleWatermark(false);
      await restored.pause();
      restored.dispose();
    },
  );

  test(
    'Ambiguous legacy defaults are kept and location does not prompt at startup',
    () async {
      SharedPreferences.setMockInitialValues({
        'watermarkOwnerId': 'existingOwner1234',
      });
      final host = FakeHost();
      final camera = CameraController(host: host);
      await camera.initialize();
      expect(camera.watermark, isTrue);
      expect(camera.saveCaptureDebug, isTrue);
      expect(camera.photoLocationEnabled, isTrue);
      expect(camera.hiddenWatermarkMode, 'off');
      expect(camera.photoOutputReviewPending, isTrue);
      expect(host.locationRequests.last, (true, false));
      await camera.pause();
      camera.dispose();
    },
  );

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
      await tester.ensureVisible(find.byKey(const Key('watermarkProfile')));
      await tester.tap(find.byKey(const Key('watermarkProfile')));
      await tester.pumpAndSettle();
      expect(find.text('Watermark features'), findsOneWidget);
      expect(find.text('Pixel and metadata watermarks'), findsOneWidget);
      expect(find.text('Restore purchases'), findsNothing);
      expect(find.textContaining('9.99'), findsNothing);
      await tester.tap(find.byKey(const Key('enableWatermarkFeatures')));
      await tester.pumpAndSettle();
      expect(camera.watermark, isFalse);
      expect(access.unlocked, isTrue);
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      expect(camera.hiddenWatermarkMode, 'off');
      await tester.ensureVisible(
        find.byKey(const Key('visibleWatermarkSetting')),
      );
      await tester.tap(find.byKey(const Key('visibleWatermarkSetting')));
      await tester.pumpAndSettle();
      expect(camera.watermark, isTrue);
      await tester.tap(find.byKey(const Key('visibleWatermarkSetting')));
      await tester.pumpAndSettle();
      expect(camera.watermark, isFalse);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
      access.dispose();
    },
  );

  testWidgets(
    'Existing users can review photo output choices from the viewfinder',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final camera = CameraController(host: FakeHost(), register: false)
        ..photoOutputReviewPending = true;
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review photo settings'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('visibleWatermarkSetting')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('captureDebugToggle')));
      expect(find.byKey(const Key('captureDebugToggle')), findsOneWidget);
      await tester.ensureVisible(find.text('Done reviewing photo settings'));
      await tester.tap(find.text('Done reviewing photo settings'));
      await tester.pumpAndSettle();
      expect(camera.photoOutputReviewPending, isFalse);
      expect(find.text('Done reviewing photo settings'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Review photo settings'), findsNothing);
      expect(camera.canCapture, isTrue);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    },
  );
}
