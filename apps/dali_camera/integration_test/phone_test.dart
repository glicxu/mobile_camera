import 'dart:convert';
import 'dart:io';

import 'package:dali_camera/main.dart';
import 'package:dali_camera/review_comparison.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:dali_camera/camera_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> openPhotoTool(WidgetTester tester, String tool) async {
  await tester.tap(find.byKey(const Key('reviewEnhanceButton')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(Key('reviewTool_$tool')));
  await tester.tap(find.byKey(Key('reviewTool_$tool')));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Real camera, references, controls and exports work', (
    tester,
  ) async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: true);
    final camera = CameraController();
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if (tester
              .widget<FilledButton>(find.byKey(const Key('shutter')))
              .onPressed !=
          null) {
        break;
      }
    }
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('shutter'))).onPressed,
      isNotNull,
      reason:
          'Camera readiness: ${camera.cameraError}; ${camera.message}; starting=${camera.starting}; snapshot=${camera.snapshot?.ready}',
    );
    expect(find.byKey(const Key('shutter')), findsOneWidget);
    // This regression exercises the classic Guide and individual effect controls.
    // The compact layout has its own physical-device navigation test.
    if (camera.compactCoachEnabled) {
      addTearDown(() => camera.setCompactCoachEnabled(true));
      await camera.setCompactCoachEnabled(false);
      await tester.pump();
    }
    camera.setCoachingEnabled(false);
    await tester.pumpAndSettle();
    expect(camera.coachingEnabled, isFalse);
    expect(find.byKey(const Key('referenceMenu')), findsNothing);
    expect(camera.canCapture, isTrue);
    await tester.tap(find.byKey(const Key('coachingToggle')));
    await tester.pumpAndSettle();
    expect(camera.coachingEnabled, isTrue);
    expect(camera.guidanceOverlayVisible, isTrue);
    await tester.tap(find.byKey(const Key('coachingToggle')));
    await tester.pumpAndSettle();
    expect(camera.guidanceOverlayVisible, isFalse);
    await tester.tap(find.byKey(const Key('settingsButton')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(camera.canCapture, isFalse);
    await tester.ensureVisible(find.byKey(const Key('aboutSettingsGroup')));
    await tester.tap(find.byKey(const Key('aboutSettingsGroup')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Version'));
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('Unavailable'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('helpSettingsGroup')));
    await tester.tap(find.byKey(const Key('helpSettingsGroup')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Quick camera tutorial'));
    await tester.tap(find.text('Quick camera tutorial'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your shot'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(camera.canCapture, isTrue);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(camera.canCapture, isTrue);
    debugPrint('PHONE_STAGE: manual controls');
    await tester.tap(find.byKey(const Key('manualControlsButton')));
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 80 &&
          find.byKey(const Key('manualPreviewControls')).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(
      find.byKey(const Key('manualPreviewControls')),
      findsOneWidget,
      reason:
          '${camera.message}; manual=${camera.manualWorkspace}; controlBusy=${camera.controlBusy}',
    );
    for (final tool in [
      ('Focus', 'focus'),
      ('Blur', 'depth'),
      ('Exposure', 'exposure'),
    ]) {
      await tester.tap(find.byKey(Key('manualTool${tool.$1}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('manualEditor_${tool.$2}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('returnToAutoFromPreview')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 80 && camera.manualWorkspace; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(
      camera.manualWorkspace,
      isFalse,
      reason: '${camera.message}; controlBusy=${camera.controlBusy}',
    );
    expect(find.byKey(const Key('manualPreviewControls')), findsNothing);
    debugPrint('PHONE_STAGE: manual controls complete');
    final previewSize = tester.getSize(find.byType(AspectRatio).first);
    expect(
      previewSize.width / previewSize.height,
      closeTo(camera.aspectRatio, .01),
      reason: 'Overlay surface must match the complete oriented camera image',
    );
    // Compare independent native use-case geometry, not one Flutter value twice.
    for (var i = 0; i < 80 && camera.lastFrame == null; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    if (Platform.isAndroid) {
      final frame = camera.lastFrame!;
      expect(frame['previewAspectRatio'], isA<num>());
      expect(
        (frame['imageWidth'] as num) / (frame['imageHeight'] as num),
        closeTo((frame['previewAspectRatio'] as num).toDouble(), .01),
        reason:
            'Preview and analysis must share the same oriented aspect ratio',
      );
    }
    const soakSeconds = int.fromEnvironment('DALI_SOAK_SECONDS');
    debugPrint('PHONE_STAGE: starting soak; seconds=$soakSeconds');
    final soak = Stopwatch()..start();
    String? previousFrame;
    var receivedUpdates = 0;
    while (soak.elapsed.inSeconds < soakSeconds) {
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
      expect(
        camera.canCapture,
        isTrue,
        reason:
            'foreground=${camera.foreground}; ready=${camera.snapshot?.ready}; '
            'busy=${camera.busy}; controlBusy=${camera.controlBusy}; starting=${camera.starting}; '
            'reviewing=${camera.reviewing}; pending=${camera.original?.unsaved}; '
            'error=${camera.cameraError}; message=${camera.message}',
      );
      expect(tester.takeException(), isNull);
      final frame = camera.lastFrame?['frameId'] as String?;
      if (frame != null && frame != previousFrame) receivedUpdates++;
      previousFrame = frame;
      if (soak.elapsed.inSeconds % 60 == 0) {
        debugPrint(
          'SOAK_PROGRESS: ${soak.elapsed.inSeconds}s; fresh=$receivedUpdates; shutter=${camera.canCapture}',
        );
      }
    }
    if (soakSeconds > 0) {
      expect(
        receivedUpdates,
        greaterThan(soakSeconds * .8),
        reason: 'Analysis must keep delivering fresh frames',
      );
      debugPrint(
        'SOAK: ${soak.elapsed.inSeconds}s, $receivedUpdates fresh one-second samples',
      );
    }
    // Auto can legitimately switch to Landscape during the camera soak.
    // Pin the scene for this deterministic people-package navigation check.
    camera.setSituation(PhotographicSituation.personScene);
    await tester.pumpAndSettle();
    if (!camera.guidanceOverlayVisible) {
      await tester.tap(find.byKey(const Key('coachingToggle')));
      await tester.pumpAndSettle();
    }
    if (!camera.guidesEnabled) {
      await tester.tap(find.byKey(const Key('guidesToggle')));
      await tester.pumpAndSettle();
    }
    if (!camera.guidanceDetailsVisible) {
      await tester.tap(find.text('Examples and details'));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('packageGuideCarousel')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('guideThumbnail_M1')));
    await tester.tap(find.byKey(const Key('guideThumbnail_M1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('activeReferenceCard')), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    await tester.ensureVisible(find.text('Natural'));
    await tester.tap(find.text('Natural'));
    await tester.pumpAndSettle();
    expect(camera.guidance.isActive, isFalse);
    final controls = camera.snapshot!;
    if (controls.minimumEV < controls.maximumEV) {
      await camera.controls(controls.maximumEV, false);
      expect(
        camera.snapshot!.currentEV,
        closeTo(controls.maximumEV, .1),
        reason: camera.message,
      );
      if (camera.snapshot!.supportsLock) {
        await camera.controls(0, true);
        expect(camera.snapshot!.locked, isTrue, reason: camera.message);
      }
      await camera.controls(0, false);
      expect(camera.snapshot!.currentEV, closeTo(0, .1));
      expect(camera.snapshot!.locked, isFalse);
    }
    final capabilities = camera.snapshot!;
    debugPrint(
      'DEVICE_CONTROLS: tap=${capabilities.supportsTap}; manual=${capabilities.minimumISO != null && capabilities.minimumShutter != null}; zoom=${capabilities.minimumZoom}..${capabilities.maximumZoom}',
    );
    if (capabilities.supportsTap == true) {
      final result = await camera.host.meter(
        capabilities.configurationId,
        .5,
        .5,
        false,
      );
      expect(result.ready, isTrue);
    }
    if (capabilities.maximumZoom != null &&
        capabilities.maximumZoom! > capabilities.minimumZoom!) {
      await camera.zoom(
        (capabilities.minimumZoom! + .5).clamp(
          capabilities.minimumZoom!,
          capabilities.maximumZoom!,
        ),
      );
      expect(
        camera.snapshot!.currentZoom,
        greaterThanOrEqualTo(capabilities.minimumZoom!),
      );
      await camera.zoom(1);
    }
    if (capabilities.minimumISO != null &&
        capabilities.minimumShutter != null) {
      final seconds = (1 / 125).clamp(
        capabilities.minimumShutter!,
        capabilities.maximumShutter!,
      );
      final iso = 100.0.clamp(
        capabilities.minimumISO!,
        capabilities.maximumISO!,
      );
      await camera.manual(seconds, iso);
      expect(camera.snapshot!.manualExposure, isTrue, reason: camera.message);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();
      final applied = await camera.host.setManualExposure(
        capabilities.configurationId,
        seconds,
        iso,
        false,
      );
      expect(
        applied.currentShutter,
        closeTo(seconds, .002),
        reason: 'Sensor must report the requested shutter time',
      );
      expect(
        applied.currentISO,
        closeTo(iso, 10),
        reason: 'Sensor must report the requested ISO',
      );
      await camera.returnAuto();
      expect(camera.snapshot!.manualExposure, isFalse);
      expect(camera.snapshot!.currentEV, closeTo(0, .1));
    }
    await tester.ensureVisible(find.byKey(const Key('situationMenu')));
    await tester.tap(find.byKey(const Key('situationMenu')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('situationOption_food')));
    await tester.tap(find.byKey(const Key('situationOption_food')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('packageGuideCarousel')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('guideThumbnail_FD1')));
    await tester.tap(find.byKey(const Key('guideThumbnail_FD1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('activeReferenceCard')));
    await tester.tap(find.byKey(const Key('activeReferenceCard')));
    await tester.pumpAndSettle();
    expect(find.textContaining('steam and serving traffic'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(camera.guidance.entry!.kind, 'food');
    camera.filter = 'fresh';
    camera.watermark = true;
    final priorCaptureSequence = camera.capturedPhotoSequence;
    final galleryBeforeCapture = (await camera.host.listPhotoLibrary()).photos
        .map((photo) => photo.id)
        .toSet();
    for (var i = 0; i < 40 && !camera.canCapture; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(
      camera.canCapture,
      isTrue,
      reason:
          'Capture readiness after closing reference sheets: foreground=${camera.foreground}; busy=${camera.busy}; controlBusy=${camera.controlBusy}; starting=${camera.starting}; reviewing=${camera.reviewing}; controlsPresented=${camera.controlsPresented}; ready=${camera.snapshot?.ready}; unsaved=${camera.original?.unsaved}',
    );
    camera.timerSeconds = 3;
    await camera.requestShutter();
    expect(camera.reviewing, isFalse);
    expect(
      camera.capturedPhotoSequence,
      priorCaptureSequence + 1,
      reason: camera.message,
    );
    expect(camera.takingPhoto, isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(camera.original!.unsaved, isFalse);
    expect(camera.styled, isTrue, reason: camera.message);
    expect(find.byKey(const Key('captureResultPreview')), findsOneWidget);
    expect(camera.capturePreviewPath, camera.selected!.path);
    expect(find.text('Photo saved'), findsNothing);
    expect(find.text('Back to camera'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.byKey(const Key('captureResultPreview')), findsNothing);
    expect(camera.selected!.id, isNot(camera.original!.id));
    expect(await camera.host.recover(), isNull);
    final newGalleryPhotos = (await camera.host.listPhotoLibrary()).photos
        .where((photo) => !galleryBeforeCapture.contains(photo.id))
        .toList();
    expect(
      newGalleryPhotos.length,
      1,
      reason: 'One shutter capture must publish only its processed photo',
    );
    final savedCapture = await camera.host.loadLibraryPhoto(
      newGalleryPhotos.single.id,
    );
    try {
      final galleryBytes = await File(savedCapture.path).readAsBytes();
      expect(
        galleryBytes,
        await File(camera.selected!.path).readAsBytes(),
        reason: 'Photos receives the processed JPEG',
      );
      expect(
        galleryBytes,
        isNot(equals(await File(camera.original!.path).readAsBytes())),
        reason: 'Unfiltered original stays private',
      );
    } finally {
      await camera.host.releasePhoto(savedCapture);
    }
    await camera.saveSelected();
    expect(camera.message, 'Selected copy saved to Photos');
    expect(camera.history, isNotEmpty);
    camera.filter = 'off';
    camera.watermark = false;
    camera.timerSeconds = 0;
    camera.food = false;
    camera.choose(null);
    await camera.switchLens();
    await tester.pumpAndSettle();
    expect(camera.snapshot?.front, isTrue);
    await expectLater(
      camera.host.setControls(controls.configurationId, 0, false),
      throwsA(isA<PlatformException>()),
    );
    await camera.switchLens();
    await tester.pumpAndSettle();
    expect(camera.snapshot?.front, isFalse);
    camera.saveCaptureDebug = true;
    final captureTimer = Stopwatch()..start();
    await camera.capturePhoto();
    captureTimer.stop();
    await tester.pumpAndSettle();
    expect(camera.reviewing, isTrue);
    expect(camera.original?.unsaved, isFalse, reason: camera.message);
    debugPrint('DEVICE_CAPTURE_TO_SAVE_MS=${captureTimer.elapsedMilliseconds}');
    final captureMetadata =
        jsonDecode(
              await camera.host.photoMetadata(camera.original!.path, false),
            )
            as Map;
    expect(captureMetadata['debug'], isA<String>());
    expect(
      (jsonDecode(captureMetadata['debug'] as String) as Map)['schema'],
      'dali.capture-debug.v1',
    );
    expect(find.byKey(const Key('reviewEnhanceButton')), findsOneWidget);
    expect(find.byKey(const Key('reviewTool_edit')), findsNothing);
    await openPhotoTool(tester, 'auto');
    expect(
      camera.selectedTreatment,
      camera.autoReviewTreatment,
      reason: camera.message,
    );
    for (final mode in ['Before', 'After', 'Split']) {
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
      expect(find.text(mode), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Close photo tools'));
    await tester.pumpAndSettle();
    expect(find.text('Before'), findsOneWidget);
    expect(find.text('After'), findsOneWidget);
    expect(find.text('Split'), findsOneWidget);
    await openPhotoTool(tester, 'beautifier');
    expect(find.text('Choose a beautifier'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reviewBeautifierChoice_null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Landscape Polish').last);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(camera.selectedTreatment, 'landscape', reason: camera.message);
    await tester.tap(
      find.byKey(const ValueKey('reviewBeautifierChoice_landscape')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('None (original)').last);
    await tester.pumpAndSettle();
    expect(camera.selected!.id, camera.original!.id);
    await tester.tap(find.byTooltip('Close photo tools'));
    await tester.pumpAndSettle();
    await camera.variant(crop: true);
    await tester.pumpAndSettle();
    expect(camera.selected?.id, isNot(camera.original?.id));
    await tester.tap(find.byKey(const Key('saveReviewEdits')));
    await tester.pumpAndSettle();
    expect(find.text('Replace original'), findsOneWidget);
    expect(find.text('Save as a new photo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('saveReviewPhotoAs')));
    await tester.pumpAndSettle();
    expect(camera.message, contains('copy saved'));
    await camera.returnToCamera();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View last photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Photo options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open photo library'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 240 && (!camera.reviewingLibrary || camera.busy); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await tester.pump();
    }
    expect(camera.reviewingLibrary, isTrue, reason: camera.message);
    expect(find.byType(ReviewModeControls), findsNothing);
    expect(find.text('Share'), findsNothing);
    await openPhotoTool(tester, 'edit');
    expect(
      camera.busy,
      isFalse,
      reason: 'Library readiness: ${camera.message}',
    );
    expect(
      tester.widget<ReviewModeControls>(find.byType(ReviewModeControls)).value,
      'before',
    );
    expect(camera.reviewCount, greaterThan(0));
    expect(File(camera.original!.path).existsSync(), isTrue);
    await tester.tap(find.byTooltip('Close photo tools'));
    await tester.pumpAndSettle();
    if (camera.reviewCount > 1) {
      final initialReviewIndex = camera.reviewIndex;
      if (camera.canNextPhoto) {
        await camera.nextPhoto();
        await tester.pumpAndSettle();
        expect(camera.reviewIndex, initialReviewIndex + 1);
        await camera.previousPhoto();
        await tester.pumpAndSettle();
      } else {
        expect(camera.canPreviousPhoto, isTrue);
        await camera.previousPhoto();
        await tester.pumpAndSettle();
        expect(camera.reviewIndex, initialReviewIndex - 1);
        await camera.nextPhoto();
        await tester.pumpAndSettle();
      }
      expect(camera.reviewIndex, initialReviewIndex);
    }
    await camera.returnToCamera();
    await tester.pumpAndSettle();
    final beforeBurst = camera.capturedPhotoSequence;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('shutter'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    for (
      var i = 0;
      i < 30 && camera.capturedPhotoSequence < beforeBurst + 2;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    for (var i = 0; i < 30 && camera.busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await tester.pump();
    }
    expect(
      camera.bursting,
      isFalse,
      reason: 'Releasing the actual shutter gesture must stop burst',
    );
    expect(camera.capturedPhotoSequence, greaterThanOrEqualTo(beforeBurst + 2));
    final afterBurst = camera.capturedPhotoSequence;
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
    expect(
      camera.capturedPhotoSequence,
      afterBurst,
      reason: 'No extra captures after release',
    );
    await camera.openHistory(camera.history.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reviewEnhanceButton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
