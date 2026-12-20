import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const diagnostics = MethodChannel('dali/preview-diagnostics');

  testWidgets('Compact Coach and Ideas preserve live iPhone capture', (
    tester,
  ) async {
    expect(
      await CameraHostApi().recover(),
      isNull,
      reason: 'Save any retained photo before running the device pilot.',
    );
    final prefs = await SharedPreferences.getInstance();
    // Keep the real history and other settings available to the controller,
    // but isolate UI test changes even if the device connection drops.
    SharedPreferences.setMockInitialValues({
      for (final key in prefs.getKeys()) key: prefs.get(key)!,
      'voicePreferred': false,
      'compactCoachEnabled': false,
      'compactCoachActive': true,
    });
    final camera = CameraController();
    try {
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      for (var i = 0; i < 120 && !camera.canCapture; i++) {
        await tester.pump(const Duration(milliseconds: 125));
      }
      expect(camera.canCapture, isTrue, reason: camera.cameraError);
      var initial = (await diagnostics.invokeMapMethod<String, dynamic>(
        'status',
      ))!;
      for (var i = 0; i < 80 && initial['previewReady'] != true; i++) {
        await tester.pump(const Duration(milliseconds: 125));
        initial = (await diagnostics.invokeMapMethod<String, dynamic>(
          'status',
        ))!;
      }
      expect(initial['previewReady'], isTrue);
      final view = tester.element(find.byType(UiKitView));
      await tester.tap(find.byKey(const Key('settingsButton')));
      await tester.pumpAndSettle();
      final group = find.byKey(const Key('coachSettingsGroup'));
      await tester.ensureVisible(group);
      await tester.tap(group);
      await tester.pumpAndSettle();
      final setting = find.byKey(const Key('compactCoachSetting'));
      await tester.ensureVisible(setting);
      await tester.tap(setting);
      await tester.pumpAndSettle();
      expect(camera.compactCoachEnabled, isTrue);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(camera.canCapture, isTrue);
      expect(tester.element(find.byType(UiKitView)), same(view));
      await tester.tap(find.byKey(const Key('coachingToggle')));
      await tester.pumpAndSettle();
      expect(camera.compactCoachActive, isFalse);
      expect(camera.canCapture, isTrue);
      final filter = camera.filter;
      final beautifier = camera.beautifier;
      await tester.tap(find.byKey(const Key('styleButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('styleFilterSummary')), findsOneWidget);
      expect(find.byKey(const Key('styleBeautySummary')), findsOneWidget);
      expect(camera.canCapture, isFalse);
      await tester.tap(find.byKey(const Key('styleDone')));
      await tester.pumpAndSettle();
      expect(camera.filter, filter);
      expect(camera.beautifier, beautifier);
      expect(camera.canCapture, isTrue);
      await tester.tap(find.byKey(const Key('compactIdeasButton')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close example photos'), findsOneWidget);
      final situation = camera.shootingMode;
      for (final (kind, id) in [('pose', 'M1'), ('landscape', 'MT1')]) {
        if (kind == 'landscape') {
          await tester.tap(find.byKey(const Key('compactIdeasButton')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(Key('exampleCategory_$kind')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('examplePhoto_$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tryThisShot')));
        await tester.pumpAndSettle();
        expect(camera.guidedShot?.entry.id, id);
        expect(camera.canCapture, isTrue);
        expect(tester.element(find.byType(UiKitView)), same(view));
        final thumbnail = find.byKey(const Key('guidedReferenceThumbnail'));
        await tester.ensureVisible(thumbnail);
        await tester.tap(thumbnail);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('guidedReferencePeek')), findsOneWidget);
        expect(camera.canCapture, isTrue);
        await tester.tap(find.byTooltip('Hide enlarged reference'));
        await tester.pumpAndSettle();
        for (final control in ['guidedShotNext', 'guidedShotSkip']) {
          final button = find.byKey(Key(control));
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        expect(camera.guidedShot!.index, 2);
        expect(camera.guidedShot!.confirmedSteps, 1);
        expect(camera.guidedShot!.skippedSteps, 1);
        await tester.ensureVisible(find.byTooltip('Exit guided shot'));
        await tester.tap(find.byTooltip('Exit guided shot'));
        await tester.pumpAndSettle();
        expect(camera.guidedShot, isNull);
        expect(camera.canCapture, isTrue);
        expect(camera.shootingMode, situation);
        expect(camera.filter, filter);
        expect(camera.beautifier, beautifier);
      }
      final after = (await diagnostics.invokeMapMethod<String, dynamic>(
        'status',
      ))!;
      expect(after['previewReady'], isTrue);
      expect(after['sessionRunning'], isTrue);
      expect(after['attachments'], initial['attachments']);
      expect(tester.element(find.byType(UiKitView)), same(view));
      expect(camera.canCapture, isTrue);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
      debugPrint(
        'GUIDED_SHOT_DEVICE: PASS; native preview active, attachments=${after['attachments']}',
      );
    } finally {
      await tester.pumpWidget(const SizedBox());
      await camera.pause();
      camera.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
