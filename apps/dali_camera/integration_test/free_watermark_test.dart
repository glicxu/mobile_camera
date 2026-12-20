import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dali_camera/watermark_entitlement.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Free watermark enable persists and returns to a ready camera', (
    tester,
  ) async {
    const preview = MethodChannel('dali/preview-diagnostics');
    final preferences = await SharedPreferences.getInstance();
    final previousUnlock = preferences.getBool('watermarkLifetimeUnlocked');
    await preferences.setBool('watermarkLifetimeUnlocked', false);
    final camera = CameraController();
    try {
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      for (var i = 0; i < 120 && !camera.canCapture && !camera.reviewing; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(
        camera.canCapture,
        isTrue,
        reason: '${camera.cameraError}; ${camera.message}',
      );
      final before = (await preview.invokeMapMethod<String, dynamic>(
        'status',
      ))!;
      expect(camera.watermarkUnlocked, isFalse);
      final originalVisible = camera.watermark;
      final originalMode = camera.hiddenWatermarkMode;
      await tester.tap(find.byKey(const Key('settingsButton')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('photoSettingsGroup')));
      await tester.tap(find.byKey(const Key('photoSettingsGroup')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('watermarkProfile')));
      await tester.tap(find.byKey(const Key('watermarkProfile')));
      await tester.pumpAndSettle();
      expect(find.text('Watermark features'), findsOneWidget);
      expect(find.text('Restore purchases'), findsNothing);
      await tester.tap(find.byKey(const Key('enableWatermarkFeatures')));
      await tester.pumpAndSettle();
      expect(camera.watermarkUnlocked, isTrue);
      expect(camera.watermark, originalVisible);
      expect(camera.hiddenWatermarkMode, originalMode);
      expect(preferences.getBool('watermarkLifetimeUnlocked'), isTrue);
      final restored = LocalWatermarkEntitlement();
      await restored.initialize();
      expect(restored.unlocked, isTrue);
      restored.dispose();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(camera.canCapture, isTrue, reason: camera.message);
      final after = (await preview.invokeMapMethod<String, dynamic>('status'))!;
      expect(after['sessionRunning'], isTrue);
      expect(after['previewReady'], isTrue);
      expect(after['attachments'], before['attachments']);
      expect(tester.takeException(), isNull);
    } finally {
      if (previousUnlock == null) {
        await preferences.remove('watermarkLifetimeUnlocked');
      } else {
        await preferences.setBool('watermarkLifetimeUnlocked', previousUnlock);
      }
      await tester.pumpWidget(const SizedBox());
      await camera.pause();
      camera.dispose();
    }
  });
}
