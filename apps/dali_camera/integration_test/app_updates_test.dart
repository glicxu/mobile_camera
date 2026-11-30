import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Update check is visible in Settings and returning keeps the shutter ready',
    (tester) async {
      const preview = MethodChannel('dali/preview-diagnostics');
      final camera = CameraController();
      try {
        await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
        for (
          var i = 0;
          i < 120 && !camera.canCapture && !camera.reviewing;
          i++
        ) {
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
        final distribution = await const MethodChannel(
          'dali/app-updates',
        ).invokeMethod<String>('distribution');
        expect(
          distribution,
          'development',
          reason:
              'A manually signed device build must not imply TestFlight enrollment',
        );
        await tester.tap(find.byKey(const Key('settingsButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('checkForUpdates')), findsOneWidget);
        await tester.tap(find.byKey(const Key('checkForUpdates')));
        await tester.pumpAndSettle();
        expect(find.text('You’re up to date'), findsOneWidget);
        expect(
          find.textContaining('Latest App Store version:'),
          findsOneWidget,
        );
        expect(find.text('Open TestFlight'), findsNothing);
        final info = await PackageInfo.fromPlatform();
        expect(
          find.textContaining(
            'Installed version: ${info.version} (${info.buildNumber})',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(camera.canCapture, isTrue, reason: camera.message);
        final after = (await preview.invokeMapMethod<String, dynamic>(
          'status',
        ))!;
        expect(after['sessionRunning'], isTrue);
        expect(after['previewReady'], isTrue);
        expect(after['attachments'], before['attachments']);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await camera.pause();
        camera.dispose();
      }
    },
  );
}
