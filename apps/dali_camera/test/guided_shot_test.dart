import 'dart:convert';

import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/guided_shot.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'The four pilot references provide manual steps, skipping and retry progress',
    () {
      final catalog = SharedCatalog();
      final supported = catalog.entries
          .where(GuidedShotSession.supports)
          .toList();
      expect(supported.map((e) => e.id).toSet(), {'M1', 'M4', 'F1', 'MT1'});
      for (final entry in supported) {
        final session = GuidedShotSession(entry, catalog);
        expect(session.recipient, 'Photographer');
        expect(session.steps.length, greaterThanOrEqualTo(4));
        session.advance(skipped: false);
        session.advance(skipped: true);
        expect(session.confirmedSteps, 1);
        expect(session.skippedSteps, 1);
        final attempt = session.attempt(null);
        final retried = GuidedShotSession(entry, catalog);
        retried.restoreAttempt(attempt);
        expect(retried.index, 2);
        expect(retried.confirmedSteps, 1);
        expect(retried.skippedSteps, 1);
        while (!session.complete) {
          session.advance(skipped: false);
        }
        expect(session.instruction, 'Take the photo whenever you are ready.');
      }
    },
  );

  test('Portrait targets use the actual vertical reference proportions', () {
    final catalog = SharedCatalog();
    final session = GuidedShotSession(
      catalog.entries.firstWhere((e) => e.key == 'pose:M1'),
      catalog,
    );
    expect(session.steps.first.instruction, contains('upright'));
    expect(
      session
          .portraitFraming(
            const NormalizedRect(x: .4, y: .15, width: .2, height: .55),
            mirrored: false,
          )
          .direction,
      'closer',
    );
    expect(
      session
          .portraitFraming(
            const NormalizedRect(x: .3, y: .01, width: .4, height: .98),
            mirrored: false,
          )
          .direction,
      'farther',
    );
    expect(
      session
          .portraitFraming(
            const NormalizedRect(x: .05, y: .08, width: .36, height: .84),
            mirrored: false,
          )
          .direction,
      'left',
    );
    expect(
      session
          .portraitFraming(
            const NormalizedRect(x: .05, y: .08, width: .36, height: .84),
            mirrored: true,
          )
          .direction,
      isNull,
    );
    expect(
      session
          .portraitFraming(
            const NormalizedRect(x: .31, y: .07, width: .38, height: .86),
            mirrored: false,
          )
          .type,
      'reference_framing_ready',
    );
  });

  test(
    'Guided capture keeps shooting settings and previous guide, and context is local to its photo',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.food);
      final priorGuide = camera.catalog.entries.firstWhere(
        (e) => e.kind == 'food',
      );
      camera.choose(priorGuide);
      await camera.selectFilterPreset('vivid');
      await camera.selectBeautifierPreset('portrait', 'Glam');
      camera.watermark = false;
      final reference = camera.catalog.entries.firstWhere((e) => e.id == 'M1');
      camera.beginGuidedShot(reference);
      expect(camera.shootingMode, PhotographicSituation.food);
      expect(camera.guidance.entry, priorGuide);
      expect(camera.filter, 'vivid');
      expect(camera.beautifierMode, 'custom');
      expect(camera.watermark, isFalse);
      camera.advanceGuidedShot();
      camera.advanceGuidedShot(skipped: true);
      expect(camera.canCapture, isTrue);
      await camera.requestShutter();
      expect(camera.reviewing, isTrue);
      expect(camera.original!.unsaved, isFalse);
      expect(host.capturedDebug, isNull);
      final attempt = camera.guidedCaptureForReview!;
      expect(attempt.entry, reference);
      expect(attempt.stepIndex, 2);
      expect(attempt.framingEvidence, isNull);
      await camera.returnToCamera();
      camera.endGuidedShot();
      expect(camera.guidance.entry, priorGuide);
      expect(camera.shootingMode, PhotographicSituation.food);
      expect(camera.filter, 'vivid');
      expect(camera.captureTreatments['portrait']!['preset'], 'Glam');
      await camera.requestShutter();
      expect(camera.reviewing, isFalse);
      await camera.openLatest();
      expect(camera.guidedCaptureForReview, isNull);
      await camera.returnToCamera();
      camera.retryGuidedShot(attempt);
      expect(camera.guidedShot!.index, 2);
      expect(camera.guidedShot!.skippedSteps, 1);
      camera.dispose();
    },
  );

  test(
    'Guided framing uses stable capture-time evidence independently of diagnostics',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final reference = camera.catalog.entries.firstWhere((e) => e.id == 'M1');
      camera.beginGuidedShot(reference);
      var frameId = 0;
      void frame({bool detected = true}) => camera.analysis(
        jsonEncode({
          'schemaVersion': 1,
          'configurationId': 'test',
          'frameId': 'frame-${frameId++}',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'imageWidth': 480,
          'imageHeight': 640,
          'displayRotationDegrees': 0,
          'front': false,
          'peopleStatus': 'valid',
          'peopleScope': 'multiple',
          'people': [
            if (detected)
              {
                'x': .01,
                'y': .1,
                'width': .36,
                'height': .55,
                'confidence': .9,
                'label': 'person',
              },
          ],
          'faceStatus': 'valid',
          'faces': [
            if (detected)
              {
                'x': .04,
                'y': .12,
                'width': .13,
                'height': .14,
                'confidence': .9,
                'label': 'face',
              },
          ],
          'poseStatus': 'unsupported',
        }),
      );
      frame();
      await Future<void>.delayed(const Duration(milliseconds: 430));
      frame();
      expect(camera.guidedLiveCue?.direction, 'left');
      camera.advanceGuidedShot();
      expect(
        camera.guidedShot!.index,
        0,
        reason: 'An urgent framing cue cannot confirm a creative step.',
      );
      frame(detected: false);
      expect(camera.guidedLiveCue, isNull);
      expect(
        camera.canCapture,
        isTrue,
        reason: 'Manual guide remains usable without tracking',
      );
      frame();
      await Future<void>.delayed(const Duration(milliseconds: 430));
      frame();
      await camera.requestShutter();
      expect(camera.guidedCaptureForReview?.framingEvidence?.direction, 'left');
      expect(host.capturedDebug, isNull);
      expect(camera.original!.unsaved, isFalse);
      await camera.returnToCamera();
      camera.dispose();
    },
  );

  test(
    'Landscape references give a horizon correction only when measured reliably',
    () async {
      final camera = CameraController(host: FakeHost(), register: false);
      await camera.initialize();
      camera.beginGuidedShot(
        camera.catalog.entries.firstWhere((e) => e.key == 'landscape:MT1'),
      );
      var frameId = 0;
      void frame({double confidence = .9}) => camera.analysis(
        jsonEncode({
          'schemaVersion': 1,
          'configurationId': 'test',
          'frameId': 'landscape-${frameId++}',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'imageWidth': 640,
          'imageHeight': 480,
          'displayRotationDegrees': 90,
          'front': false,
          'peopleStatus': 'valid',
          'people': [],
          'faceStatus': 'valid',
          'faces': [],
          'poseStatus': 'unsupported',
          'horizonStatus': 'valid',
          'horizon': {'angleDegrees': 6, 'normalizedY': .5},
          'horizonConfidence': confidence,
        }),
      );
      frame();
      await Future<void>.delayed(const Duration(milliseconds: 430));
      frame();
      expect(camera.guidedLiveCue?.direction, 'rotateLeft');
      frame(confidence: .2);
      expect(camera.guidedLiveCue, isNull);
      camera.advanceGuidedShot();
      expect(camera.guidedShot!.index, 1);
      expect(camera.canCapture, isTrue);
      camera.dispose();
    },
  );

  test(
    'A guided save failure retains the original and the attempt for retry',
    () async {
      final host = FakeHost()..failSave = true;
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final reference = camera.catalog.entries.firstWhere(
        (e) => e.key == 'landscape:MT1',
      );
      camera.beginGuidedShot(reference);
      await camera.requestShutter();
      final retained = camera.original!;
      expect(retained.unsaved, isTrue);
      expect(camera.reviewing, isTrue);
      expect(camera.canCapture, isFalse);
      expect(camera.guidedCaptureForReview?.entry, reference);
      expect(host.retained?.id, retained.id);
      host.failSave = false;
      await camera.saveSelected();
      expect(retained.unsaved, isFalse);
      expect(camera.guidedCaptureForReview?.entry, reference);
      await camera.returnToCamera();
      expect(camera.canCapture, isTrue);
      camera.dispose();
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('Reference, guide, comparison, retry and exit work at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final camera = CameraController(host: FakeHost(), register: false)
        ..compactCoachEnabled = true;
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();

      Future<void> tapKey(String key) async {
        final target = find.byKey(Key(key));
        await tester.ensureVisible(target);
        expect(target.hitTestable(), findsOneWidget, reason: key);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: key);
      }

      await tapKey('compactIdeasButton');
      await tapKey('examplePhoto_M1');
      expect(camera.guidedShot, isNull);
      await tester.tap(find.byTooltip('Next posture'));
      await tester.pumpAndSettle();
      expect(
        camera.guidance.entry,
        isNull,
        reason: 'Browsing must not select a live guide',
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tapKey('examplePhoto_M1');
      await tapKey('tryThisShot');
      expect(camera.guidedShot!.entry.id, 'M1');
      expect(find.byTooltip('Close example photos'), findsNothing);
      expect(find.byKey(const Key('guidedReferenceThumbnail')), findsOneWidget);
      await tapKey('guidedReferenceThumbnail');
      expect(find.byKey(const Key('guidedReferencePeek')), findsOneWidget);
      expect(camera.canCapture, isTrue);
      await tester.tap(find.byTooltip('Hide enlarged reference'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('guidedReferencePeek')), findsNothing);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
      await tapKey('guidedShotNext');
      await tapKey('guidedShotSkip');
      expect(camera.guidedShot!.index, 2);
      await tapKey('shutter');
      expect(camera.reviewing, isTrue);
      await tapKey('guidedReferenceComparison');
      expect(find.text('Your photo'), findsOneWidget);
      expect(find.byKey(const Key('guidedCaptureObservation')), findsNothing);
      await tapKey('guidedTryAgain');
      expect(camera.reviewing, isFalse);
      expect(camera.guidedShot!.index, 2);
      await tapKey('shutter');
      await tapKey('guidedReferenceComparison');
      await tapKey('guidedDone');
      expect(camera.guidedShot, isNull);
      expect(camera.canCapture, isTrue);
      expect(find.byKey(const Key('guidedShotPanel')), findsNothing);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    });
  }
}
