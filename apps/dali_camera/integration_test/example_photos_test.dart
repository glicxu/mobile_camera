import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dali_camera/example_photos.dart';
import 'package:dali_camera/reference_details.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Coach example thumbnails open with Guides off and return to a ready camera',
    (tester) async {
      const preview = MethodChannel('dali/preview-diagnostics');
      final camera = CameraController();
      bool? originalGuides;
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
        originalGuides = camera.guidesEnabled;
        if (camera.guidesEnabled) camera.toggleGuides();
        if (!camera.compactCoachEnabled) {
          await tester.tap(find.byKey(const Key('coachingToggle')));
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.byKey(
            Key(
              camera.compactCoachEnabled
                  ? 'compactIdeasButton'
                  : 'examplePhotosButton',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ExamplePhotos), findsOneWidget);
        for (final kind in ['pose', 'landscape', 'food']) {
          final chip = find.byKey(Key('exampleCategory_$kind'));
          await tester.ensureVisible(chip);
          await tester.tap(chip);
          await tester.pumpAndSettle();
          final entry = camera.catalog.entries.firstWhere(
            (e) => e.kind == kind,
          );
          final photo = find.byKey(Key('examplePhoto_${entry.id}'));
          expect(photo.hitTestable(), findsOneWidget);
          await tester.tap(photo);
          await tester.pumpAndSettle();
          expect(find.byType(ReferenceDetails), findsOneWidget);
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('Close example photos'));
        await tester.pumpAndSettle();
        expect(camera.guidesEnabled, isFalse);
        expect(camera.canCapture, isTrue, reason: camera.message);
        final after = (await preview.invokeMapMethod<String, dynamic>(
          'status',
        ))!;
        expect(after['sessionRunning'], isTrue);
        expect(after['previewReady'], isTrue);
        expect(after['attachments'], before['attachments']);
        expect(tester.takeException(), isNull);
      } finally {
        if (originalGuides != null && originalGuides != camera.guidesEnabled) {
          camera.toggleGuides();
        }
        await tester.pumpWidget(const SizedBox());
        await camera.pause();
        camera.dispose();
      }
    },
  );
}
