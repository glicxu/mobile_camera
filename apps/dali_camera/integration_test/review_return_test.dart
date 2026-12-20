import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera/review_comparison.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const diagnostics = MethodChannel('dali/preview-diagnostics');

  testWidgets('photo review preserves the live native preview', (tester) async {
    final camera = CameraController();
    final startupTimer = Stopwatch()..start();
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    for (var i = 0; i < 240 && !camera.canCapture && !camera.reviewing; i++) {
      await tester.pump(const Duration(milliseconds: 125));
    }
    if (camera.reviewing) {
      await camera.returnToCamera();
      await tester.pump();
    }
    expect(
      camera.canCapture,
      isTrue,
      reason: '${camera.cameraError}; ${camera.message}',
    );
    var initial = (await diagnostics.invokeMapMethod<String, dynamic>(
      'status',
    ))!;
    for (var i = 0; i < 80 && initial['previewReady'] != true; i++) {
      await tester.pump(const Duration(milliseconds: 125));
      initial = (await diagnostics.invokeMapMethod<String, dynamic>('status'))!;
    }
    expect(initial['previewReady'], isTrue);
    debugPrint('DEVICE_PREVIEW_READY_MS=${startupTimer.elapsedMilliseconds}');
    final preview = tester.element(find.byType(UiKitView));

    const cycles = int.fromEnvironment('DALI_REVIEW_CYCLES', defaultValue: 3);
    final returnTimes = <int>[];
    for (var cycle = 0; cycle < cycles; cycle++) {
      expect(await camera.openPhotoLibrary(), isTrue, reason: camera.message);
      await tester.pump();
      expect(camera.reviewingLibrary, isTrue, reason: camera.message);
      expect(tester.element(find.byType(UiKitView)), same(preview));
      final during = (await diagnostics.invokeMapMethod<String, dynamic>(
        'status',
      ))!;
      expect(during['previewReady'], isTrue);

      await tester.pumpAndSettle();
      final viewer = find.byType(ReviewPhotoViewer);
      final normalSize = tester.getSize(viewer);
      for (var toggle = 0; toggle < 2; toggle++) {
        await tester.tap(viewer);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(viewer);
        await tester.pumpAndSettle();
        expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isTrue);
        expect(find.byTooltip('Back to camera'), findsNothing);
        expect(find.byTooltip('Share'), findsNothing);
        expect(tester.getSize(viewer).height, greaterThan(normalSize.height));
        expect(tester.element(find.byType(UiKitView)), same(preview));
        await tester.tap(viewer);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(viewer);
        await tester.pumpAndSettle();
        expect(tester.widget<ReviewPhotoViewer>(viewer).fullScreen, isFalse);
        expect(find.byTooltip('Back to camera'), findsOneWidget);
        expect(find.byTooltip('Share'), findsOneWidget);
      }

      final timer = Stopwatch()..start();
      await tester.tap(find.byTooltip('Back to camera'));
      await tester.pump();
      final after = (await diagnostics.invokeMapMethod<String, dynamic>(
        'status',
      ))!;
      returnTimes.add(timer.elapsedMilliseconds);
      debugPrint(
        'DEVICE_RETURN_CYCLE=$cycle MS=${timer.elapsedMilliseconds} NATIVE=$after',
      );
      expect(camera.reviewing, isFalse);
      expect(camera.canCapture, isTrue);
      expect(find.byKey(const Key('shutter')), findsOneWidget);
      expect(tester.element(find.byType(UiKitView)), same(preview));
      expect(after['attachments'], initial['attachments']);
      expect(after['sessionRunning'], isTrue);
      expect(after['previewReady'], isTrue);
      expect(timer.elapsedMilliseconds, lessThan(500));
    }
    returnTimes.sort();
    debugPrint(
      'DEVICE_RETURN_SUMMARY count=${returnTimes.length} '
      'median_ms=${(returnTimes[(returnTimes.length - 1) ~/ 2] + returnTimes[returnTimes.length ~/ 2]) / 2} '
      'slowest_ms=${returnTimes.last}',
    );
    await tester.pumpWidget(const SizedBox());
    await camera.pause();
    camera.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
