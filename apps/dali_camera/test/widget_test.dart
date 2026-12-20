import 'package:dali_camera/capture_feedback.dart';
import 'package:dali_camera/capture_result_preview.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dali_camera/main.dart';
import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/capture_settings.dart';
import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dali_camera/review_comparison.dart';
import 'package:dali_camera/manual_preview_controls.dart';
import 'package:dali_camera/review_treatment_controls.dart';
import 'package:dali_camera/live_guidance.dart';
import 'package:dali_camera/example_photos.dart';
import 'package:dali_camera/reference_details.dart';
import 'package:dali_camera/landscape_instruments.dart';
import 'package:dali_camera/distance_swipe.dart';
import 'package:package_info_plus/package_info_plus.dart';

class FakeHost extends CameraHostApi {
  String? capturedDebug;
  int metadataRequests = 0;
  Map<String, dynamic>? editedMetadata;
  @override
  Future<String> photoMetadata(String identifier, bool libraryAsset) async {
    metadataRequests++;
    final debug = capturedDebug == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(capturedDebug!) as Map);
    return jsonEncode({
      'make': 'Test camera',
      'iso': 100,
      'debug': capturedDebug,
      'hiddenWatermark': debug['hiddenWatermark'],
      'hiddenPixelWatermark':
          debug['hiddenWatermarkPixels'] == true ||
          effectsRecipe?['hiddenWatermarkPixels'] == true,
    });
  }

  @override
  Future<PhotoHandle> editPhotoMetadata(
    PhotoHandle original,
    String metadata,
  ) async {
    editedMetadata = Map<String, dynamic>.from(jsonDecode(metadata) as Map);
    return PhotoHandle(
      path: '${original.path}.metadata.jpg',
      id: '${original.id}-metadata',
      unsaved: false,
      mimeType: original.mimeType,
    );
  }

  final List<(bool, bool)> locationRequests = [];
  String locationStatus = 'ready';
  @override
  Future<String> configurePhotoLocation(
    bool enabled,
    bool requestPermission,
  ) async {
    locationRequests.add((enabled, requestPermission));
    return enabled ? locationStatus : 'off';
  }

  bool failSave = false;
  bool? lastFocusOnly;
  bool? lastResetFocus;
  bool failRender = false;
  bool voiceAvailable = false;
  List<double>? filterParameters;
  Map<String, dynamic>? effectsRecipe;
  int captures = 0;
  bool? lastShutterSound;
  double zoomValue = 1;
  final List<double> requestedZooms = [];
  final List<ShootingModeRequest> shootingModeRequests = [];
  int starts = 0;
  int stops = 0;
  final List<String> savedIds = [];
  String? replaceTarget = 'library-original';
  final List<String> replacedIds = [];
  bool failReplace = false;
  bool cancelReplace = false;
  @override
  Future<String?> replacementTarget(PhotoHandle original) async =>
      replaceTarget;
  @override
  Future<void> replacePhoto(String id, PhotoHandle edited) async {
    if (cancelReplace) throw PlatformException(code: 'cancelled');
    if (failReplace) throw StateError('Replacement denied');
    replacedIds.add('$id:${edited.id}');
  }

  PhotoHandle? retained;
  int released = 0;
  final List<String> releasedIds = [];
  PhotoImport importResult = PhotoImport(photos: [], skipped: 0);
  bool failImport = false;
  int importRequests = 0;
  bool? importedFolder;
  @override
  Future<CameraSnapshot> start(bool front) async {
    starts++;
    return CameraSnapshot(
      ready: true,
      front: front,
      configurationId: 'test',
      aspectRatio: .75,
      minimumEV: -2,
      maximumEV: 2,
      currentEV: 0,
      supportsTap: true,
      supportsLock: false,
      locked: false,
      minimumZoom: .5,
      maximumZoom: 5,
      currentZoom: zoomValue,
    );
  }

  @override
  Future<CameraSnapshot> setZoom(String configurationId, double zoom) async {
    requestedZooms.add(zoom);
    zoomValue = zoom;
    return CameraSnapshot(
      ready: true,
      front: false,
      configurationId: configurationId,
      aspectRatio: .75,
      minimumEV: -2,
      maximumEV: 2,
      currentEV: 0,
      supportsTap: true,
      supportsLock: false,
      locked: false,
      minimumZoom: .5,
      maximumZoom: 5,
      currentZoom: zoomValue,
    );
  }

  @override
  Future<CameraSnapshot> setManualExposure(
    String configurationId,
    double? seconds,
    double? iso,
    bool resetFocus,
  ) async => start(false);
  @override
  Future<CameraSnapshot> meter(
    String configurationId,
    double x,
    double y,
    bool focusOnly,
  ) async {
    lastFocusOnly = focusOnly;
    return start(false);
  }

  @override
  Future<ShootingModeResult> applyShootingMode(
    ShootingModeRequest request,
  ) async {
    shootingModeRequests.add(request);
    final targetRequired = const {
      'face',
      'group',
      'subject',
      'near',
    }.contains(request.focusStrategy);
    final hasTarget = request.focusX != null && request.focusY != null;
    return ShootingModeResult(
      configurationId: request.configurationId,
      requestId: request.requestId,
      requestedFocusStrategy: request.focusStrategy,
      appliedFocusStrategy: targetRequired && !hasTarget
          ? 'standard'
          : request.focusStrategy,
      requestedCapturePriority: request.capturePriority,
      appliedCapturePriority: request.capturePriority,
      fallbackReason: targetRequired && !hasTarget
          ? 'Waiting for a detected subject'
          : null,
    );
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> setVoicePhrase(String phrase) async {}
  @override
  Future<void> reconcilePrivatePhotos(List<String> retainedPaths) async {}
  @override
  Future<void> setDepthPreview(
    String configurationId,
    int level,
    String? subjectRect,
  ) async {}
  @override
  Future<bool> setVoiceEnabled(bool enabled) async => enabled && voiceAvailable;
  @override
  Future<PhotoHandle?> recover() async => retained;
  @override
  Future<PhotoHandle> capture(bool shutterSound, String? debugMetadata) async {
    lastShutterSound = shutterSound;
    capturedDebug = debugMetadata;
    captures++;
    return retained = PhotoHandle(
      path: 'fixture.jpg',
      id: 'original-$captures',
      unsaved: true,
    );
  }

  @override
  Future<void> save(PhotoHandle photo) async {
    if (failSave) throw StateError('Denied');
    savedIds.add(photo.id);
    retained = null;
  }

  @override
  Future<void> saveCaptured(PhotoHandle original, PhotoHandle processed) async {
    await save(processed);
  }

  @override
  Future<void> discard(PhotoHandle photo) async {
    retained = null;
  }

  @override
  Future<void> releasePhoto(PhotoHandle photo) async {
    released++;
    releasedIds.add(photo.id);
  }

  PhotoLibrary libraryResult = PhotoLibrary(photos: [], status: 'empty');
  final List<String> loadedLibraryIds = [];
  String? failedLibraryId;
  int analyses = 0;
  int fullLoads = 0;
  final List<(int, int)> pageRequests = [];
  @override
  Future<PhotoLibrary> listPhotoPage(int offset, int limit) async {
    pageRequests.add((offset, limit));
    return PhotoLibrary(
      photos: libraryResult.photos.skip(offset).take(limit).toList(),
      status: libraryResult.status,
    );
  }

  @override
  Future<PhotoHandle> loadPhotoPreview(String id, int maximumSize) async {
    loadedLibraryIds.add(id);
    if (failedLibraryId == id) throw StateError('iCloud offline');
    return PhotoHandle(path: 'library-$id.jpg', id: 'copy-$id', unsaved: false);
  }

  @override
  Future<String> photoInfo(String id) async =>
      '{"width":1200,"height":1600,"favoriteSupported":true,"favorite":false}';
  @override
  Future<void> setPhotoFavorite(String id, bool favorite) async {}
  @override
  Future<void> deleteLibraryPhoto(String id) async {}
  @override
  Future<PhotoLibrary> listPhotoLibrary() async => libraryResult;
  @override
  Future<PhotoHandle> loadLibraryPhoto(String id) async {
    fullLoads++;
    if (failedLibraryId == id) throw StateError('iCloud offline');
    return PhotoHandle(path: 'library-$id.jpg', id: 'full-$id', unsaved: false);
  }

  @override
  Future<PhotoImport> pickPhotos(bool folder) async {
    importRequests++;
    importedFolder = folder;
    if (failImport) throw StateError('Provider unavailable');
    return importResult;
  }

  @override
  Future<void> share(PhotoHandle photo) async {}
  @override
  Future<String> analyzePhoto(PhotoHandle photo) async {
    analyses++;
    return jsonEncode({
      'schemaVersion': 1,
      'sourceId': photo.id,
      'faces': [],
      'poseKeypoints': {},
    });
  }

  @override
  Future<PhotoHandle> renderEffects(PhotoHandle original, String recipe) async {
    if (failRender) throw StateError('Renderer unavailable');
    effectsRecipe = jsonDecode(recipe) as Map<String, dynamic>;
    filterParameters = (effectsRecipe!['filter'] as List?)
        ?.cast<num>()
        .map((v) => v.toDouble())
        .toList();
    return PhotoHandle(
      path: 'effects.jpg',
      id: 'effects-${original.id}',
      unsaved: false,
    );
  }

  @override
  Future<PhotoHandle> render(
    PhotoHandle original,
    double rotationDegrees,
    bool crop,
    double strength,
  ) async {
    if (failRender) throw StateError('Renderer unavailable');
    return PhotoHandle(
      path: 'derived.jpg',
      id: 'derived-${original.id}',
      unsaved: false,
    );
  }

  @override
  Future<PhotoHandle> renderFilter(
    PhotoHandle original,
    List<double> matrix,
    List<double> parameters,
    String? watermarkPath,
  ) async {
    if (failRender) throw StateError('Renderer unavailable');
    filterParameters = parameters;
    return PhotoHandle(
      path: 'filtered.jpg',
      id: 'filtered-${original.id}',
      unsaved: false,
    );
  }
}

class DelayedCaptureHost extends FakeHost {
  final captureReply = Completer<PhotoHandle>();
  final savingStarted = Completer<void>();
  final finishSaving = Completer<void>();
  @override
  Future<PhotoHandle> capture(bool shutterSound, String? debugMetadata) {
    lastShutterSound = shutterSound;
    capturedDebug = debugMetadata;
    return captureReply.future;
  }

  @override
  Future<void> save(PhotoHandle photo) async {
    savingStarted.complete();
    await finishSaving.future;
    await super.save(photo);
  }
}

class DelayedEffectsHost extends FakeHost {
  final renderingStarted = Completer<void>();
  final finishRendering = Completer<void>();
  @override
  Future<PhotoHandle> renderEffects(PhotoHandle original, String recipe) async {
    renderingStarted.complete();
    await finishRendering.future;
    return super.renderEffects(original, recipe);
  }
}

class ManualHost extends FakeHost {
  double lastEV = 0;
  bool? lastExposureLocked;

  @override
  Future<CameraSnapshot> start(bool front) async => (await super.start(front))
    ..minimumISO = 20
    ..maximumISO = 1600
    ..currentISO = 100
    ..minimumShutter = 1 / 4000
    ..maximumShutter = .5
    ..currentShutter = 1 / 125;
  @override
  Future<CameraSnapshot> setManualExposure(
    String configurationId,
    double? seconds,
    double? iso,
    bool resetFocus,
  ) async {
    lastResetFocus = resetFocus;
    return (await start(false))
      ..manualExposure = seconds != null
      ..currentISO = iso ?? 100
      ..currentShutter = seconds ?? 1 / 125;
  }

  @override
  Future<CameraSnapshot> setControls(
    String configurationId,
    double ev,
    bool locked,
  ) async {
    lastEV = ev;
    lastExposureLocked = locked;
    return (await start(false))
      ..currentEV = ev
      ..manualExposure = false;
  }
}

Future<void> openPhotoTool(WidgetTester tester, String tool) async {
  await tester.tap(find.byKey(const Key('reviewEnhanceButton')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(Key('reviewTool_$tool')));
  await tester.tap(find.byKey(Key('reviewTool_$tool')));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Preview aspect follows orientation without waiting for a native frame',
    () {
      expect(orientedPreviewAspect(.75, Orientation.portrait), .75);
      expect(
        orientedPreviewAspect(.75, Orientation.landscape),
        closeTo(4 / 3, .0001),
      );
      expect(orientedPreviewAspect(4 / 3, Orientation.portrait), .75);
      expect(orientedPreviewAspect(4 / 3, Orientation.landscape), 4 / 3);
    },
  );

  testWidgets('Orientation change relayouts without restarting the camera', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();
    final initialStarts = host.starts;
    expect(initialStarts, 1);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();

    expect(host.starts, initialStarts);
    expect(tester.takeException(), isNull);
    camera.dispose();
  });

  testWidgets('Live preview zoom controls update the native camera zoom', (
    tester,
  ) async {
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('zoomValue')), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);
    await tester.tap(find.byKey(const Key('zoomOut')));
    await tester.pumpAndSettle();
    expect(host.requestedZooms, [.5]);
    expect(find.text('0.5×'), findsOneWidget);

    await tester.tap(find.byKey(const Key('zoomIn')));
    await tester.pumpAndSettle();

    expect(host.requestedZooms, [.5, 1]);
    expect(find.text('1.0×'), findsOneWidget);
    camera.dispose();
  });

  testWidgets('Shutter click defaults on and can be disabled', (tester) async {
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ShutterSettings(camera: camera)),
      ),
    );
    await tester.tap(find.text('Shutter Controls'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('shutterSound')))
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('shutterSound')));
    await tester.pumpAndSettle();
    expect(camera.shutterSound, isFalse);

    camera.watermark = false;
    camera.filter = 'off';
    camera.beautifier = 'off';
    await camera.capturePhoto(review: false);
    expect(host.lastShutterSound, isFalse);
    camera.dispose();
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Successful capture flashes before saving finishes without spinning shutter',
    (tester) async {
      final host = DelayedCaptureHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.watermark = false;
      camera.beautifier = 'off';
      camera.filter = 'off';
      final capture = camera.capturePhoto(review: false);
      await tester.pump();
      expect(camera.takingPhoto, isTrue);
      expect(camera.capturedPhotoSequence, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      host.captureReply.complete(
        PhotoHandle(path: 'fixture.jpg', id: 'capture-ack', unsaved: true),
      );
      await host.savingStarted.future;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(camera.takingPhoto, isFalse);
      expect(camera.busy, isTrue);
      expect(camera.capturedPhotoSequence, 1);
      expect(find.text('Photo taken'), findsOneWidget);
      expect(
        tester.widget<Opacity>(find.byKey(const Key('captureFlash'))).opacity,
        greaterThan(0),
      );
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('shutter'))).onPressed,
        isNull,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<Opacity>(find.byKey(const Key('captureFlash'))).opacity,
        0,
      );
      host.finishSaving.complete();
      await capture;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Photo taken'), findsNothing);
    },
  );
  test(
    'Failed capture does not acknowledge a photo and resets capture state',
    () async {
      final host = DelayedCaptureHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final capture = camera.capturePhoto();
      host.captureReply.completeError(StateError('Camera capture failed'));
      await capture;
      expect(camera.capturedPhotoSequence, 0);
      expect(camera.takingPhoto, isFalse);
      expect(camera.busy, isFalse);
      camera.dispose();
    },
  );
  testWidgets('Reduced motion uses Photo taken confirmation without flashing', (
    tester,
  ) async {
    Widget feedback(int sequence) => MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: CaptureFeedback(sequence: sequence),
        ),
      ),
    );
    await tester.pumpWidget(feedback(0));
    await tester.pumpWidget(feedback(1));
    await tester.pump();
    expect(find.text('Photo taken'), findsOneWidget);
    expect(find.byKey(const Key('captureFlash')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Photo taken'), findsNothing);
  });

  test(
    'Capture is processed before its only gallery save and controls stay guarded',
    () async {
      final host = DelayedEffectsHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark = false;
      camera.filter = 'fresh';
      camera.beautifier = 'off';
      final capture = camera.capturePhoto();
      await host.renderingStarted.future;
      expect(camera.reviewing, isTrue);
      expect(camera.original!.unsaved, isTrue);
      expect(camera.selected!.id, camera.original!.id);
      expect(camera.busy, isTrue);
      expect(camera.canCapture, isFalse);
      expect(camera.message, 'Photo taken. Preparing effects...');
      expect(host.savedIds, isEmpty);
      expect(camera.original!.unsaved, isTrue);
      host.finishRendering.complete();
      await capture;
      expect(camera.busy, isFalse);
      expect(camera.selected!.id, camera.original!.id);
      expect(camera.history.first.id, 'original-1');
      expect(camera.original!.unsaved, isFalse);
      expect(host.savedIds, ['original-1-final']);
      expect(host.retained, isNull);
      camera.dispose();
    },
  );

  testWidgets(
    'Viewport shows original during processing then finished result',
    (tester) async {
      final host = DelayedEffectsHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.filter = 'fresh';
      camera.beautifier = 'off';
      camera.watermark = false;
      final capture = camera.capturePhoto(review: false);
      await host.renderingStarted.future;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      var preview = tester.widget<CaptureResultPreview>(
        find.byKey(const Key('captureResultPreview')),
      );
      expect(preview.path, camera.original!.path);
      expect(preview.complete, isFalse);
      expect(find.text('Processing photo...'), findsOneWidget);
      expect(find.text('Back to camera'), findsNothing);
      expect(camera.canCapture, isFalse);
      expect(host.savedIds, isEmpty);
      host.finishRendering.complete();
      await capture;
      await tester.pump();
      preview = tester.widget<CaptureResultPreview>(
        find.byKey(const Key('captureResultPreview')),
      );
      expect(preview.path, camera.selected!.path);
      expect(preview.path, isNot(camera.original!.path));
      expect(preview.complete, isTrue);
      expect(find.text('Photo saved'), findsNothing);
      expect(find.text('Back to camera'), findsNothing);
      await tester.pump(const Duration(milliseconds: 999));
      expect(find.byKey(const Key('captureResultPreview')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(const Key('captureResultPreview')), findsNothing);
      expect(camera.canCapture, isTrue);
    },
  );

  testWidgets(
    'Photo review starts clean and saves edits even while comparing Before',
    (tester) async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.filter = 'off';
      camera.beautifier = 'off';
      camera.watermark = false;
      await camera.capturePhoto();
      await tester.pumpAndSettle();
      expect(find.byType(ReviewModeControls), findsNothing);
      expect(find.byType(ReviewTreatmentControls), findsNothing);
      expect(find.text('Share'), findsNothing);
      expect(find.text('Versions and imports'), findsNothing);
      expect(find.byKey(const Key('saveReviewEdits')), findsNothing);
      for (final tool in ['enhance', 'filters', 'beautifier', 'edit']) {
        await openPhotoTool(tester, tool);
        expect(find.byKey(ValueKey('reviewEditor_$tool')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close photo tools'));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('reviewEditor_$tool')), findsNothing);
      }
      await openPhotoTool(tester, 'edit');
      await tester.ensureVisible(find.text('Tighter crop'));
      await tester.tap(find.text('Tighter crop'));
      await tester.pumpAndSettle();
      final editedId = camera.selected!.id;
      expect(editedId, isNot(camera.original!.id));
      await tester.ensureVisible(find.text('Before'));
      await tester.tap(find.text('Before'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('saveReviewEdits')));
      await tester.pumpAndSettle();
      expect(find.text('Save photo'), findsOneWidget);
      await tester.tap(find.byKey(const Key('saveReviewPhotoAs')));
      await tester.pumpAndSettle();
      expect(host.savedIds.last, editedId);
      expect(find.byType(ReviewModeControls), findsNothing);
      expect(find.byKey(const Key('saveReviewEdits')), findsNothing);
      camera.dispose();
    },
  );

  testWidgets(
    'Save offers replace or copy and cancellation preserves the edit',
    (tester) async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.filter = 'off';
      camera.beautifier = 'off';
      camera.watermark = false;
      await camera.capturePhoto();
      await camera.autoEnhanceReview();
      await tester.pumpAndSettle();
      expect(
        find.text('Selected version ready. Original retained.'),
        findsNothing,
      );
      expect(camera.message, isNull);
      final selectedId = camera.selected!.id;
      final saves = host.savedIds.length;
      await tester.tap(find.text('Before'));
      await tester.tap(find.byKey(const Key('saveReviewEdits')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(host.savedIds, hasLength(saves));
      expect(host.replacedIds, isEmpty);
      expect(camera.selected!.id, selectedId);
      await tester.tap(find.byKey(const Key('saveReviewEdits')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('replaceReviewPhoto')));
      await tester.pumpAndSettle();
      expect(host.replacedIds, ['library-original:$selectedId']);
      expect(host.savedIds, hasLength(saves));
      expect(camera.original!.id, selectedId);
      expect(camera.message, 'Photo replaced');
      host.failReplace = true;
      await camera.saveSelected(replaceId: 'library-original');
      await tester.pumpAndSettle();
      expect(
        camera.message,
        'Could not replace photo. You can save a separate copy.',
      );
      expect(camera.selected!.id, selectedId);
      host.cancelReplace = true;
      await camera.saveSelected(replaceId: 'library-original');
      await tester.pumpAndSettle();
      expect(camera.message, isNull);
      expect(camera.selected!.id, selectedId);
      host.replaceTarget = null;
      await camera.variant(crop: true);
      await tester.pumpAndSettle();
      final copyId = camera.selected!.id;
      await tester.tap(find.byKey(const Key('saveReviewEdits')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(find.byKey(const Key('replaceReviewPhoto')))
            .enabled,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('saveReviewPhotoAs')));
      await tester.pumpAndSettle();
      expect(host.savedIds.last, copyId);
      camera.dispose();
    },
  );

  testWidgets('Photo tools remain usable with large text in landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final camera = CameraController(host: FakeHost(), register: false);
    await camera.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(1100, 650),
            textScaler: TextScaler.linear(2.5),
          ),
          child: CameraScreen(controller: camera, onboarding: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    camera.original = PhotoHandle(
      path: 'original.jpg',
      id: 'photo',
      unsaved: false,
    );
    camera.selected = camera.original;
    camera.reviewing = true;
    camera.notifyListeners();
    await tester.pumpAndSettle();
    for (final tool in ['enhance', 'filters', 'beautifier', 'edit']) {
      await openPhotoTool(tester, tool);
      expect(find.byKey(ValueKey('reviewEditor_$tool')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: tool);
      await tester.tap(find.byTooltip('Close photo tools'));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('saveReviewEdits')), findsNothing);
    await camera.autoEnhanceReview();
    await tester.pumpAndSettle();
    expect(find.byType(ReviewModeControls), findsOneWidget);
    for (final tool in ['enhance', 'filters', 'beautifier', 'edit']) {
      await openPhotoTool(tester, tool);
      expect(tester.takeException(), isNull, reason: 'edited $tool');
      await tester.tap(find.byTooltip('Close photo tools'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('saveReviewEdits')));
    await tester.pumpAndSettle();
    expect(find.text('Save photo'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'large-text save choices');
    await tester.tap(find.widgetWithText(TextButton, 'Cancel').last);
    await tester.pumpAndSettle();
    camera.dispose();
  });

  testWidgets(
    'Beautifier requires a photo-specific choice and offers Landscape polish',
    (tester) async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.filter = 'off';
      camera.watermark = false;
      camera.beautifier = 'off';
      await camera.capturePhoto();
      await tester.pumpAndSettle();
      camera.beautifier = 'custom';
      camera.customBeautifier = 'portrait';
      camera.reviewTreatment = 'portrait';
      camera.reviewTreatments['portrait']!['strength'] = 4;
      await openPhotoTool(tester, 'beautifier');
      expect(find.text('Choose a beautifier'), findsOneWidget);
      expect(find.byType(ReviewTreatmentControls), findsNothing);
      expect(host.effectsRecipe, isNull);
      await tester.tap(
        find.byKey(const ValueKey('reviewBeautifierChoice_null')),
      );
      await tester.pumpAndSettle();
      for (final title in [
        'General Enhance',
        'Portrait Polish',
        'Landscape Polish',
        'None (original)',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      await tester.tap(find.text('Landscape Polish'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(camera.selectedTreatment, 'landscape');
      expect(host.effectsRecipe!['treatment'], 'landscape');
      expect(host.effectsRecipe!['strength'], 3);
      expect(camera.customBeautifier, 'portrait');
      expect(camera.beautifier, 'custom');
      expect(find.byKey(const Key('reviewTreatmentMenu')), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('reviewBeautifierChoice_landscape')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('None (original)').last);
      await tester.pumpAndSettle();
      expect(camera.selected!.id, camera.original!.id);
      expect(find.byType(ReviewTreatmentControls), findsNothing);
      await camera.openHistory(
        PhotoHandle(path: 'next.jpg', id: 'next-photo', unsaved: false),
      );
      await tester.pumpAndSettle();
      await openPhotoTool(tester, 'beautifier');
      expect(find.text('Choose a beautifier'), findsOneWidget);
      camera.requestReviewTreatment('landscape');
      await camera.variant();
      await tester.pump(const Duration(milliseconds: 250));
      expect(camera.selected!.id, camera.original!.id);
      camera.dispose();
    },
  );

  testWidgets(
    'One Enhance button opens all tools and Auto uses the photo rather than capture settings',
    (tester) async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.filter = 'off';
      camera.beautifier = 'off';
      camera.watermark = false;
      await camera.capturePhoto();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviewEnhanceButton')), findsOneWidget);
      for (final tool in ['auto', 'enhance', 'filters', 'beautifier', 'edit']) {
        expect(find.byKey(Key('reviewTool_$tool')), findsNothing);
      }
      await tester.tap(find.byKey(const Key('reviewEnhanceButton')));
      await tester.pumpAndSettle();
      for (final label in [
        'Auto',
        'General Enhancer',
        'Filter',
        'Beautifier',
        'Crop and Edit',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Adjust tone, color and detail'), findsOneWidget);
      expect(find.text('Apply a preset color style'), findsOneWidget);
      expect(
        find.text('Automatically apply a balanced enhancement'),
        findsOneWidget,
      );
      expect(
        find.text('Choose a portrait or landscape polish'),
        findsOneWidget,
      );
      expect(
        find.text('Crop, rotate and straighten the photo'),
        findsOneWidget,
      );
      camera.customBeautifier = 'portrait';
      camera.reviewTreatments['enhance']!['strength'] = 5;
      camera.reviewTreatments['enhance']!['flags'] = {'autoTone': false};
      camera.photoAnalysis = {'faceStatus': 'valid', 'faces': []};
      await tester.tap(find.byKey(const Key('reviewTool_auto')));
      await tester.pumpAndSettle();
      expect(camera.selectedTreatment, 'enhance');
      expect(host.effectsRecipe!['strength'], 3);
      expect(host.effectsRecipe!['flags'], isEmpty);
      expect(camera.reviewTreatments['enhance']!['strength'], 5);
      expect(camera.reviewTreatments['enhance']!['flags'], {'autoTone': false});
      expect(find.byKey(const Key('saveReviewEdits')), findsOneWidget);
      camera.photoAnalysis = {
        'faceStatus': 'valid',
        'faces': [{}],
      };
      await camera.autoEnhanceReview();
      expect(camera.selectedTreatment, 'portrait');
      expect(camera.customBeautifier, 'portrait');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close photo tools'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewModeControls), findsOneWidget);
      for (final mode in ['Before', 'After', 'Split']) {
        await tester.tap(find.text(mode));
        await tester.pumpAndSettle();
        expect(
          tester.widget<ReviewComparison>(find.byType(ReviewComparison)).mode,
          mode.toLowerCase(),
        );
        expect(find.byKey(const Key('saveReviewEdits')), findsOneWidget);
      }
      await camera.variant();
      await tester.pumpAndSettle();
      expect(find.byType(ReviewModeControls), findsNothing);
      camera.dispose();
    },
  );

  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'Dali Camera',
      packageName: 'com.dalicamera.dali_camera',
      version: '0.1.0',
      buildNumber: '2001',
      buildSignature: '',
    ),
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('Coach examples open with Guides off at $size and large text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final camera = CameraController(host: FakeHost(), register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      expect(camera.guidesEnabled, isFalse);
      await tester.tap(find.byKey(const Key('coachingToggle')));
      await tester.pumpAndSettle();
      expect(camera.guidanceDetailsVisible, isFalse);
      expect(
        find.byKey(const Key('examplePhotosButton')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('examplePhotosButton')));
      await tester.pumpAndSettle();
      expect(find.byType(ExamplePhotos), findsOneWidget);
      for (final kind in ['pose', 'landscape', 'food']) {
        final chip = find.byKey(Key('exampleCategory_$kind'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        final entry = camera.catalog.entries.firstWhere((e) => e.kind == kind);
        final photo = find.byKey(Key('examplePhoto_${entry.id}'));
        expect(photo.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: photo, matching: find.byType(Image)),
          findsOneWidget,
        );
        await tester.tap(photo);
        await tester.pumpAndSettle();
        expect(find.byType(ReferenceDetails), findsOneWidget);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Close example photos'));
      await tester.pumpAndSettle();
      expect(camera.guidesEnabled, isFalse);
      expect(camera.guidance.entry, isNull);
      expect(camera.canCapture, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    });
  }

  testWidgets('Header and lower controls expose primary camera actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();
    expect(find.text('Dali Cam'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);
    final headerKeys = [
      'situationMenu',
      'manualControlsButton',
      'settingsButton',
      'switchCamera',
    ];
    for (var i = 1; i < headerKeys.length; i++) {
      expect(
        tester.getCenter(find.byKey(Key(headerKeys[i]))).dx,
        greaterThan(tester.getCenter(find.byKey(Key(headerKeys[i - 1]))).dx),
      );
    }
    expect(
      tester.getCenter(find.byKey(const Key('settingsButton'))).dy,
      lessThan(tester.getCenter(find.byKey(const Key('coachingToggle'))).dy),
    );
    await tester.tap(find.byKey(const Key('manualControlsButton')));
    await tester.pumpAndSettle();
    expect(camera.manualWorkspace, isTrue);
    expect(find.byType(ManualPreviewControls), findsOneWidget);
    await tester.tap(find.byKey(const Key('manualControlsButton')));
    await tester.pumpAndSettle();
    expect(find.byType(ManualPreviewControls), findsNothing);
    expect(find.byKey(const Key('captureGuidanceOverlay')), findsNothing);
    await tester.tap(find.byKey(const Key('coachingToggle')));
    await tester.pumpAndSettle();
    expect(camera.coachingEnabled, isTrue);
    expect(find.byKey(const Key('situationMenu')), findsOneWidget);
    expect(find.byKey(const Key('filterToggle')), findsOneWidget);
    expect(find.byKey(const Key('beautifierToggle')), findsOneWidget);
    expect(find.byKey(const Key('guidesToggle')), findsOneWidget);
    expect(find.byKey(const Key('captureGuidanceOverlay')), findsOneWidget);
    expect(find.byType(LiveGuidancePanel), findsNothing);
    expect(camera.canCapture, isTrue);
    await tester.tap(find.text('Examples and details'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveGuidancePanel), findsOneWidget);
    await tester.tap(find.byKey(const Key('coachingToggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('captureGuidanceOverlay')), findsNothing);
    expect(find.byKey(const Key('guidesToggle')), findsNothing);
    await tester.tap(find.byKey(const Key('settingsButton')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Shutter Controls'), findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Beautifier'), findsOneWidget);
    expect(find.text('Focus and Exposure'), findsOneWidget);
    expect(find.text('Photos'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('aboutSettingsGroup')));
    await tester.tap(find.byKey(const Key('aboutSettingsGroup')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Version'));
    expect(find.text('0.1.0 (2001)'), findsOneWidget);
    expect(find.text('Diagnostics'), findsOneWidget);
    expect(find.text('Purchase'), findsNothing);
    expect(find.text('Dali Pro'), findsNothing);
    expect(find.text('Restore purchases'), findsNothing);
    expect(find.text('Import photos'), findsNothing);
    expect(camera.canCapture, isFalse);
    camera.voicePreferred = true;
    camera.voiceShutter();
    await tester.pumpAndSettle();
    expect(
      host.captures,
      0,
      reason: 'A settings sheet must block voice capture',
    );
    await tester.ensureVisible(find.byKey(const Key('helpSettingsGroup')));
    await tester.tap(find.byKey(const Key('helpSettingsGroup')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Quick camera tutorial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick camera tutorial'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your shot'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Review and return'), findsOneWidget);
    await tester.tap(find.text('Start taking photos'));
    await tester.pumpAndSettle();
    expect(camera.canCapture, isTrue);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Manual opens native rail and one live editor at a time', (
    tester,
  ) async {
    final host = ManualHost();
    final camera = CameraController(host: host, register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('manualControlsButton')));
    await tester.pumpAndSettle();
    expect(camera.snapshot!.manualExposure, isFalse);
    expect(find.byKey(const Key('manualToolFocus')), findsOneWidget);
    expect(find.text('Reset Auto'), findsOneWidget);
    expect(find.byKey(const Key('manualFocusPrompt')), findsNothing);
    final preview = tester.getRect(find.byType(AspectRatio).first);
    expect(
      tester.getRect(find.byKey(const Key('manualToolFocus'))).right,
      closeTo(preview.right - 8, .1),
    );
    await tester.tap(find.byKey(const Key('manualToolFocus')));
    await tester.pumpAndSettle();
    expect(
      find.text('Tap a point in the preview to focus there.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('manualFocusPrompt')));
    await tester.pumpAndSettle();
    expect(
      host.lastFocusOnly,
      isNull,
      reason: 'An editor tap must not refocus the live camera behind it',
    );
    await camera.meter(.4, .5);
    await tester.pumpAndSettle();
    expect(host.lastFocusOnly, isTrue);
    await tester.tap(find.byKey(const Key('manualToolBlur')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manualFocusPrompt')), findsNothing);
    tester
        .widget<Slider>(find.byKey(const Key('digitalDepthOfFocus')))
        .onChanged!(3);
    await tester.pumpAndSettle();
    expect(camera.effectiveDepth, 3);
    await tester.tap(find.byKey(const Key('manualToolExposure')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('digitalDepthOfFocus')), findsNothing);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('resetExposureAdjustment')))
          .onPressed,
      isNull,
    );
    expect(find.text('Shutter speed and ISO stay Auto.'), findsOneWidget);
    expect(find.byKey(const Key('manualShutterAuto')), findsNothing);
    expect(find.byKey(const Key('previewShutterSlider')), findsNothing);
    expect(find.byKey(const Key('previewISOSlider')), findsNothing);
    tester
        .widget<Slider>(find.byKey(const Key('proExposureAdjustment')))
        .onChanged!(1);
    await tester.pumpAndSettle();
    expect(camera.snapshot!.manualExposure, isFalse);
    expect(camera.snapshot!.currentEV, 1);
    expect(host.lastEV, 1);
    expect(host.lastExposureLocked, isFalse);
    await tester.ensureVisible(
      find.byKey(const Key('resetExposureAdjustment')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetExposureAdjustment')));
    await tester.pumpAndSettle();
    expect(camera.snapshot!.currentEV, 0);
    expect(host.lastEV, 0);
    expect(host.lastExposureLocked, isFalse);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('resetExposureAdjustment')))
          .onPressed,
      isNull,
    );
    expect(camera.focusX, .4);
    expect(host.lastResetFocus, isFalse);
    await tester.tap(find.byKey(const Key('returnToAutoFromPreview')));
    await tester.pumpAndSettle();
    expect(camera.manualWorkspace, isFalse);
    expect(camera.effectiveDepth, 0);
    expect(camera.focusX, isNull);
    expect(host.lastResetFocus, isTrue);
    expect(find.byKey(const Key('manualPreviewControls')), findsNothing);
    await tester.tap(find.byKey(const Key('manualControlsButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manualPreviewControls')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'Blur focuses a detected face by default and respects a later tap',
    () async {
      final host = ManualHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.enterManual();
      camera.lastFrame = {
        'configurationId': 'test',
        'people': [],
        'faces': [
          {'x': .2, 'y': .3, 'width': .2, 'height': .2},
        ],
      };

      await camera.setDepth(3);
      expect(camera.focusX, closeTo(.3, .0001));
      expect(camera.focusY, closeTo(.4, .0001));

      await camera.meter(.8, .7);
      expect(camera.focusX, .8);
      expect(camera.focusY, .7);
      await camera.setDepth(0);
      expect(camera.focusX, .8);
      camera.dispose();
    },
  );

  testWidgets(
    'Manual editors and review treatment remain usable at large text',
    (tester) async {
      final camera = CameraController(host: ManualHost(), register: false);
      await camera.initialize();
      await camera.enterManual();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 210,
                  child: AnimatedBuilder(
                    animation: camera,
                    builder: (_, _) => ManualPreviewControls(camera: camera),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final entry in {
        'Focus': 'focus',
        'Blur': 'depth',
        'Exposure': 'exposure',
      }.entries) {
        final name = entry.key;
        await tester.tap(find.byKey(Key('manualTool$name')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        expect(find.byKey(Key('manualEditor_${entry.value}')), findsOneWidget);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: ReviewTreatmentControls(camera: camera),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('reviewTreatmentStrength')), findsOneWidget);
      camera.dispose();
    },
  );

  testWidgets(
    'Coaching hierarchy and deliberate slow swipes follow native reference',
    (tester) async {
      final camera = CameraController(host: FakeHost(), register: false);
      await camera.initialize();
      final poses = camera.catalog.entries
          .where((e) => e.kind == 'pose' && e.package == 'masculine')
          .toList();
      camera.choose(poses.first);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AnimatedBuilder(
                animation: camera,
                builder: (_, _) =>
                    LiveGuidancePanel(camera: camera, onExample: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('activeReferenceCard')), findsOneWidget);
      expect(find.byKey(const Key('situationGuidanceCard')), findsNothing);
      expect(find.text(poses.first.cues.join(' ')), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      camera.advice = const Advice(
        type: 'subject_missing',
        recipient: 'Photographer',
        instruction: 'Find the subject',
        tone: AdviceTone.warning,
      );
      await tester.pump();
      expect(camera.canAdvanceGuidance, isFalse);
      camera.next();
      expect(
        camera.guidance.index,
        0,
        reason: 'Urgent framing cannot confirm a creative step',
      );
      camera.choose(poses.first);
      await tester.pump();
      await tester.timedDrag(
        find.byKey(const Key('activeReferenceCard')),
        const Offset(-100, 0),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(camera.guidance.entry!.id, poses[1].id);
      final afterSlowSwipe = camera.guidance.entry!.id;
      await tester.timedDrag(
        find.byKey(const Key('activeReferenceCard')),
        const Offset(-30, 0),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(camera.guidance.entry!.id, afterSlowSwipe);
      camera.setSituation(PhotographicSituation.food);
      camera.choose(camera.catalog.entries.firstWhere((e) => e.kind == 'food'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('activeReferenceCard')), findsOneWidget);
      expect(find.byKey(const Key('situationGuidanceCard')), findsOneWidget);
      expect(find.byKey(const Key('guidedControls')), findsNothing);
      camera.dispose();
    },
  );

  testWidgets('Landscape instruments stay visible and recipes advance by tap', (
    tester,
  ) async {
    final camera = CameraController(host: FakeHost(), register: false);
    await camera.initialize();
    camera.setSituation(PhotographicSituation.landscape);
    final recipe = camera.catalog.entries.firstWhere(
      (entry) => entry.kind == 'landscape',
    );
    camera.choose(recipe);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: camera,
            builder: (_, _) => Column(
              children: [
                LandscapeInstrumentOverlay(state: camera.landscapeInstruments),
                Expanded(
                  child: SingleChildScrollView(
                    child: LiveGuidancePanel(camera: camera, onExample: (_) {}),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('landscapeInstrumentOverlay')), findsOneWidget);
    expect(find.byKey(const Key('landscapeHorizonInstrument')), findsOneWidget);
    expect(
      find.byKey(const Key('landscapeStabilityInstrument')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('landscapeExposureInstrument')),
      findsOneWidget,
    );
    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text(camera.catalog.angleInstruction(recipe)), findsOneWidget);
    expect(camera.canAdvanceGuidance, isTrue);
    camera.next();
    await tester.pump();
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.text(recipe.cues.first), findsOneWidget);
    camera.dispose();
  });

  testWidgets(
    'Review slow swipe uses native distance and does not require a flick',
    (tester) async {
      final offsets = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DistanceSwipe(
              minimumDistance: 60,
              onSwipe: offsets.add,
              child: const SizedBox(width: 300, height: 200),
            ),
          ),
        ),
      );
      await tester.timedDrag(
        find.byType(DistanceSwipe),
        const Offset(-80, 0),
        const Duration(seconds: 2),
      );
      expect(offsets, [1]);
      await tester.timedDrag(
        find.byType(DistanceSwipe),
        const Offset(45, 0),
        const Duration(seconds: 2),
      );
      expect(offsets, [1]);
      await tester.timedDrag(
        find.byType(DistanceSwipe),
        const Offset(90, 0),
        const Duration(seconds: 2),
      );
      expect(offsets, [1, -1]);
    },
  );

  test('Review edits automatically coalesce to the latest settings', () async {
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    camera.original = PhotoHandle(
      path: 'fixture.jpg',
      id: 'source',
      unsaved: false,
    );
    camera.selected = camera.original;
    camera.reviewing = true;
    camera.reviewTreatments['portrait']!['strength'] = 2;
    camera.requestReviewTreatment('portrait');
    camera.reviewTreatments['portrait']!['strength'] = 5;
    camera.requestReviewTreatment('portrait');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(host.effectsRecipe!['strength'], 5);
    expect(camera.selectedTreatment, 'portrait');
    expect(camera.original!.id, 'source');
    camera.reviewTreatments['portrait']!['strength'] = 0;
    camera.requestReviewTreatment('portrait');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(host.effectsRecipe!['strength'], 0);
    camera.dispose();
  });

  test(
    'Review pages metadata, loads previews only, stops at boundaries and defers analysis',
    () async {
      final host = FakeHost()
        ..libraryResult = PhotoLibrary(
          status: 'authorized',
          photos: [
            for (var i = 0; i < 8; i++)
              LibraryPhoto(id: '$i', title: 'Photo $i'),
          ],
        );
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.openPhotoLibrary();
      expect(host.pageRequests, [(0, 1), (1, 30)]);
      expect(camera.reviewCount, 8);
      expect(host.loadedLibraryIds, ['0']);
      expect(host.fullLoads, 0);
      expect(host.analyses, 0);
      await camera.previousPhoto();
      expect(camera.reviewIndex, 0);
      host.failedLibraryId = '1';
      await camera.nextPhoto();
      expect(camera.reviewIndex, 0);
      expect(camera.message, contains('retained'));
      host.failedLibraryId = null;
      for (var i = 0; i < 7; i++) {
        await camera.nextPhoto();
      }
      expect(camera.reviewIndex, 7);
      expect(camera.canNextPhoto, isFalse);
      expect(host.releasedIds.length, greaterThanOrEqualTo(5));
      expect(host.analyses, 0);
      await camera.prepareReviewEdit(analyze: true);
      expect(host.fullLoads, 1);
      expect(host.analyses, 1);
      await camera.returnToCamera();
      expect(camera.libraryPhotos, isEmpty);
      camera.dispose();
    },
  );

  testWidgets(
    'Back to camera responds during review work and reuses the warm session',
    (tester) async {
      final host = DelayedEffectsHost()
        ..libraryResult = PhotoLibrary(
          status: 'authorized',
          photos: [LibraryPhoto(id: 'stored', title: 'Stored photo')],
        );
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      expect(host.starts, 1);

      expect(await camera.openPhotoLibrary(), isTrue);
      await tester.pump();
      expect(camera.reviewing, isTrue);
      expect(host.stops, 0);

      final treatment = camera.applyTreatment('enhance');
      await host.renderingStarted.future;
      expect(camera.busy, isTrue);
      await tester.tap(find.byTooltip('Back to camera'));
      await tester.pump();

      expect(camera.reviewing, isFalse);
      expect(camera.busy, isFalse);
      expect(camera.canCapture, isTrue);
      expect(host.starts, 1);
      expect(host.stops, 0);
      expect(find.byTooltip('Back to camera'), findsNothing);

      host.finishRendering.complete();
      await treatment;
      await tester.pump();
      expect(
        host.releasedIds,
        containsAll(['copy-stored', 'effects-copy-stored']),
      );
      camera.dispose();
    },
  );

  test(
    'Back to camera discards a completed edit and restores the original',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark = false;
      await camera.capturePhoto(review: false);
      final original = camera.original!;
      await camera.openHistory(original);
      await camera.variant(crop: true);
      expect(camera.selected!.id, 'derived-${original.id}');

      await camera.returnToCamera();

      expect(camera.reviewing, isFalse);
      expect(camera.selected, same(original));
      expect(camera.styled, isFalse);
      expect(camera.selectedTreatment, 'original');
      expect(host.releasedIds, contains('derived-${original.id}'));
      camera.dispose();
    },
  );

  test(
    'Denied library stays navigable and unsaved captures are retained',
    () async {
      final host = FakeHost()
        ..libraryResult = PhotoLibrary(photos: [], status: 'denied');
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      expect(await camera.openPhotoLibrary(), isTrue);
      expect(camera.reviewLoading, isFalse);
      expect(camera.message, contains('access'));
      await camera.returnToCamera();
      camera.original = PhotoHandle(
        path: 'pending.jpg',
        id: 'pending',
        unsaved: true,
      );
      await camera.openPhotoLibrary();
      expect(camera.original!.id, 'pending');
      expect(host.loadedLibraryIds, isEmpty);
      camera.dispose();
    },
  );

  test('Quick effect toggles restore configured modes and custom settings', () {
    final camera = CameraController(host: FakeHost(), register: false);
    camera.filter = 'fresh';
    final values = PhotoStyle.fields.map(camera.style.value).toList();
    camera.toggleFilter();
    expect(camera.style.active, isFalse);
    camera.toggleFilter();
    expect(camera.filter, 'fresh');
    expect(PhotoStyle.fields.map(camera.style.value).toList(), values);
    camera.customStyle['exposure'] = 3;
    camera.filter = 'custom';
    camera.toggleFilter();
    camera.toggleFilter();
    expect(camera.style.value('exposure'), 3);
    camera.toggleFilter();
    camera.configureFilterMode('auto');
    expect(camera.filterEnabled, isFalse);
    camera.toggleFilter();
    expect(camera.filter, 'auto');
    camera.beautifier = 'custom';
    camera.toggleBeautifier();
    expect(camera.beautifierEnabled, isFalse);
    camera.configureBeautifierMode('auto');
    expect(camera.beautifierEnabled, isFalse);
    camera.toggleBeautifier();
    expect(camera.beautifier, 'auto');
    camera.dispose();
  });
  testWidgets('Comparison choices remain usable at large text', (tester) async {
    var mode = 'before';
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SizedBox(
              width: 280,
              child: StatefulBuilder(
                builder: (context, update) => ReviewModeControls(
                  value: mode,
                  onChanged: (value) => update(() => mode = value),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Split'));
    await tester.pump();
    expect(mode, 'split');
    expect(tester.takeException(), isNull);
  });
  test(
    'Before exports the original and a failed copy does not become pending',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.capturePhoto();
      await camera.applyTreatment('enhance');
      await camera.saveSelected(originalView: true);
      expect(host.savedIds.last, camera.original!.id);
      await camera.saveSelected();
      expect(host.savedIds.last, camera.selected!.id);
      host.failSave = true;
      await camera.saveSelected(originalView: true);
      expect(camera.original!.unsaved, isFalse);
      expect(camera.selectedTreatment, 'enhance');
      camera.dispose();
    },
  );
  test('Linked ISO preserves exposure and resets in Auto', () async {
    final camera = CameraController(host: ManualHost(), register: false);
    await camera.initialize();
    camera.setLinkedISO(true);
    await camera.changeShutter(1 / 250);
    expect(camera.snapshot!.currentISO, 200);
    await camera.changeLinkedEV(1);
    expect(camera.snapshot!.currentISO, 400);
    await camera.returnAuto();
    expect(camera.linkedISO, isFalse);
    expect(camera.snapshot!.manualExposure, isFalse);
    camera.dispose();
  });
  test(
    'Voice command completes after listening ends and preference survives pause',
    () async {
      final host = FakeHost()..voiceAvailable = true;
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark =
          false; // Voice sequencing does not depend on asset/file rendering.
      await camera.setVoice(true);
      camera.voiceState(false, 'Processing voice command');
      camera.voiceShutter();
      for (var i = 0; i < 100 && camera.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(camera.busy, isFalse);
      expect(host.captures, 1);
      expect(camera.voicePreferred, isTrue);
      await camera.returnToCamera();
      expect(camera.voice, isTrue);
      await camera.setVoice(false);
      camera.voiceShutter();
      expect(host.captures, 1);
      camera.dispose();
    },
  );
  test(
    'Capture and review effects retain originals and use separate settings',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.beautifier = 'auto';
      camera.setSituation(PhotographicSituation.landscape);
      await camera.capturePhoto();
      expect(host.effectsRecipe!['treatment'], 'landscape');
      expect(host.effectsRecipe!['strength'], 3);
      expect(camera.photoAnalysis, isNull);
      expect(host.analyses, 0);
      camera.reviewTreatments['portrait']!['strength'] = 4;
      await camera.applyTreatment('portrait');
      expect(host.effectsRecipe!['strength'], 4);
      expect(camera.selectedTreatment, 'portrait');
      final selected = camera.selected;
      host.failRender = true;
      await camera.applyTreatment('enhance');
      expect(camera.selected, same(selected));
      expect(camera.history.first.id, 'original-1');
      expect(camera.original!.unsaved, isFalse);
      camera.dispose();
    },
  );
  test(
    'Imported selection stops at boundaries, preserves captures and cleans only copies',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark =
          false; // Isolate original/derived cleanup from capture styling.
      await camera.capturePhoto(review: false);
      final captured = camera.original;
      final first = PhotoHandle(path: 'one.png', id: 'one', unsaved: false);
      final second = PhotoHandle(path: 'two.heic', id: 'two', unsaved: false);
      host.importResult = PhotoImport(photos: [first, second], skipped: 1);
      await camera.pick(folder: true);
      expect(host.importedFolder, isTrue);
      expect(camera.reviewPhotos, [first, second]);
      expect(camera.history, [captured]);
      expect(camera.message, contains('1 skipped'));
      await camera.previousPhoto();
      expect(camera.original, same(first));
      await camera.nextPhoto();
      expect(camera.original, same(second));
      await camera.previousPhoto();
      expect(camera.original, same(first));
      await camera.variant(crop: true);
      await camera.nextPhoto();
      expect(host.releasedIds, ['derived-one']);
      host.importResult = PhotoImport(photos: [], skipped: 0);
      await camera.pick();
      expect(camera.original, same(second));
      expect(host.releasedIds, ['derived-one']);
      host.failImport = true;
      await camera.pick();
      expect(camera.original, same(second));
      expect(camera.busy, isFalse);
      expect(camera.message, contains('Could not open photos'));
      await camera.returnToCamera();
      expect(host.releasedIds, ['derived-one', 'one', 'two']);
      expect(camera.original, same(captured));
      expect(camera.importedPhotos, isEmpty);
      expect(camera.canCapture, isTrue);
      camera.dispose();
    },
  );
  test('Import cannot replace a pending original', () async {
    final host = FakeHost()..failSave = true;
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    await camera.capturePhoto();
    final pending = camera.original;
    await camera.pick(folder: true);
    expect(host.importRequests, 0);
    expect(camera.original, same(pending));
    expect(camera.original!.unsaved, isTrue);
    camera.dispose();
  });
  test(
    'Capture routes situation Auto parameters and retains original on filter failure',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.action);
      camera.filter = 'auto';
      await camera.capturePhoto(review: false);
      final expected = PhotoStyle.preset(camera.catalog, 'vivid', 'action');
      expect(
        host.filterParameters,
        PhotoStyle.fields
            .map((field) => expected.value(field).toDouble())
            .toList(),
      );
      expect(camera.styled, isTrue);
      expect(camera.original!.unsaved, isFalse);
      host.failRender = true;
      await camera.capturePhoto(review: false);
      expect(camera.original!.id, 'original-2');
      expect(camera.original!.unsaved, isTrue);
      expect(host.savedIds, ['original-1-final']);
      expect(camera.selected, same(camera.original));
      expect(camera.styled, isFalse);
      expect(camera.canCapture, isFalse);
      host.failRender = false;
      camera.filter = 'off'; // Retry keeps the frozen capture effects.
      await camera.saveSelected();
      expect(host.savedIds, ['original-1-final', 'original-2-final']);
      expect(
        host.filterParameters,
        PhotoStyle.fields
            .map((field) => expected.value(field).toDouble())
            .toList(),
      );
      expect(camera.original!.unsaved, isFalse);
      camera.dispose();
    },
  );
  test(
    'Review navigation protects pending originals and failed variants',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark =
          false; // Isolate original/derived cleanup from capture styling.
      for (var i = 0; i < 3; i++) {
        await camera.capturePhoto(review: false);
      }
      await camera.openHistory(camera.history.first);
      expect(camera.canPreviousPhoto, isFalse);
      expect(camera.canNextPhoto, isTrue);
      await camera.previousPhoto();
      expect(camera.original!.id, 'original-3');
      await camera.nextPhoto();
      expect(camera.original!.id, 'original-2');
      await camera.variant(crop: true);
      final prior = camera.selected;
      host.failRender = true;
      await camera.variant(rotation: 2);
      expect(camera.selected, same(prior));
      expect(host.released, 0);
      await camera.previousPhoto();
      expect(camera.original!.id, 'original-3');
      expect(host.released, 1);
      camera.original!.unsaved = true;
      expect(camera.canNextPhoto, isFalse);
      await camera.nextPhoto();
      expect(camera.original!.id, 'original-3');
      camera.dispose();
    },
  );
  testWidgets('Selection row switches scenes, filters and package navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final camera = CameraController(host: FakeHost(), register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();
    camera.filter = 'off';
    camera.beautifier = 'off';
    camera.guidesEnabled = false;
    camera.persistSettings();
    await tester.pump();
    WidgetController.hitTestWarningShouldBeFatal = true;
    addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message?.startsWith('Situation: Auto:') == true,
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Filters: Off'), findsOneWidget);
    expect(find.byTooltip('Beautifier: Off'), findsOneWidget);
    expect(find.text('Effects'), findsNothing);
    await tester.tap(find.byKey(const Key('coachingToggle')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Guides: Off'), findsOneWidget);
    expect(find.text('Filters'), findsNothing);
    expect(find.text('Beautifier'), findsNothing);
    expect(find.text('Guides'), findsNothing);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.auto_mode)).color,
      Colors.white,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.filter_alt_outlined)).color,
      Colors.grey.shade500,
    );
    expect(camera.guidesEnabled, isFalse);
    await tester.tap(find.byKey(const Key('guidesToggle')));
    await tester.pumpAndSettle();
    expect(camera.guidesEnabled, isTrue);
    await tester.tap(find.text('Examples and details'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('packageGuideCarousel')), findsOneWidget);
    expect(find.text('Male / Masculine'), findsOneWidget);
    expect(find.byKey(const Key('guideThumbnail_M1')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('guideThumbnail_M1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('guideThumbnail_M1')));
    await tester.pumpAndSettle();
    expect(camera.guidance.entry?.id, 'M1');
    await tester.drag(
      find.byKey(const Key('packageGuidePages')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Female / Feminine'), findsOneWidget);

    await tester.tap(find.byKey(const Key('situationMenu')));
    await tester.pumpAndSettle();
    expect(find.text('Group'), findsOneWidget);
    expect(find.text('Use mode defaults'), findsOneWidget);
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('situationOption_auto')),
              matching: find.byIcon(Icons.auto_mode),
            ),
          )
          .color,
      Colors.greenAccent.shade400,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('situationOption_group')),
              matching: find.byIcon(Icons.groups_outlined),
            ),
          )
          .color,
      Colors.grey.shade500,
    );
    await tester.tap(find.byKey(const Key('situationOption_group')));
    await tester.pumpAndSettle();
    expect(camera.activeSituation, PhotographicSituation.group);
    expect(find.byIcon(Icons.groups_outlined), findsOneWidget);
    await tester.tap(find.byKey(const Key('situationMenu')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('situationOption_group')),
              matching: find.byIcon(Icons.groups_outlined),
            ),
          )
          .color,
      Colors.greenAccent.shade400,
    );
    await tester.ensureVisible(find.byKey(const Key('useModeDefaults')));
    await tester.tap(find.byKey(const Key('useModeDefaults')));
    await tester.pumpAndSettle();
    expect(camera.modeDefaultsApplied, isTrue);
    expect(camera.filter, 'auto');
    expect(camera.beautifier, 'auto');
    expect(camera.captureTreatments['portrait']!['preset'], 'Natural');
    await tester.tap(find.byKey(const Key('situationMenu')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('situationOption_food')));
    await tester.tap(find.byKey(const Key('situationOption_food')));
    await tester.pumpAndSettle();
    expect(camera.food, isTrue);
    expect(find.byKey(const Key('packageGuideCarousel')), findsOneWidget);
    expect(find.text('Hero plate'), findsOneWidget);
    await tester.tap(find.byKey(const Key('guideThumbnail_FD1')));
    await tester.pumpAndSettle();
    expect(camera.guidance.entry!.kind, 'food');

    await tester.tap(find.byKey(const Key('guidesToggle')));
    await tester.pumpAndSettle();
    expect(camera.guidesEnabled, isFalse);
    expect(camera.guidance.entry, isNull);
    expect(find.byKey(const Key('packageGuideCarousel')), findsNothing);

    await camera.selectFilterOff();
    await tester.pump();
    expect(camera.filterEnabled, isFalse);
    await tester.tap(find.byKey(const Key('filterToggle')));
    await tester.pumpAndSettle();
    expect(camera.filter, 'auto');
    expect(camera.filterEnabled, isTrue);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.filter_alt_outlined)).color,
      Colors.greenAccent.shade400,
    );
    await tester.tap(find.byKey(const Key('filterToggle')));
    await tester.pumpAndSettle();
    expect(camera.filterEnabled, isFalse);

    await tester.longPress(find.byKey(const Key('filterToggle')));
    await tester.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Customize…'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.byKey(const Key('filterQuick_vivid')));
    await tester.pumpAndSettle();
    expect(camera.filterEnabled, isTrue);
    expect(camera.filterMode, 'custom');
    expect(camera.customFilter, 'vivid');
    expect(camera.filter, 'vivid');

    await tester.longPress(find.byKey(const Key('filterToggle')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('filterQuickOff')));
    await tester.tap(find.byKey(const Key('filterQuickOff')));
    await tester.pumpAndSettle();
    expect(camera.filterEnabled, isFalse);

    expect(camera.beautifierEnabled, isFalse);
    await tester.tap(find.byKey(const Key('beautifierToggle')));
    await tester.pumpAndSettle();
    expect(camera.beautifier, 'auto');
    expect(camera.beautifierEnabled, isTrue);

    await tester.longPress(find.byKey(const Key('beautifierToggle')));
    await tester.pumpAndSettle();
    expect(find.text('Portrait'), findsOneWidget);
    expect(find.text('Landscape'), findsOneWidget);
    expect(find.text('General Enhance'), findsNothing);
    expect(find.text('Customize…'), findsNWidgets(2));
    expect(find.text('Custom'), findsNothing);
    await tester.tap(find.byKey(const Key('beautifierQuickportrait_Max')));
    await tester.pumpAndSettle();
    expect(camera.customBeautifier, 'portrait');
    expect(camera.captureTreatments['portrait']!['preset'], 'Max');
    expect(camera.captureTreatments['portrait']!['strength'], 4);
    expect(camera.captureTreatments['portrait']!['flags'], {
      'eyeEnlargement': true,
      'lipPlumping': true,
    });

    await tester.longPress(find.byKey(const Key('beautifierToggle')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('beautifierQuicklandscape_Dramatic')),
    );
    await tester.pumpAndSettle();
    expect(camera.beautifier, 'custom');
    expect(camera.customBeautifier, 'landscape');
    expect(camera.captureTreatments['landscape']!['preset'], 'Dramatic');
    expect(camera.captureTreatments['landscape']!['strength'], 4);

    await tester.longPress(find.byKey(const Key('beautifierToggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('beautifierQuickOff')));
    await tester.pumpAndSettle();
    expect(camera.beautifierEnabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('Capture Beautifier Auto only selects people and landscapes', () {
    final camera = CameraController(host: FakeHost(), register: false);
    camera.beautifier = 'auto';
    camera.setSituation(PhotographicSituation.food);
    expect(camera.captureTreatment, 'original');
    camera.setSituation(PhotographicSituation.portrait);
    expect(camera.captureTreatment, 'portrait');
    camera.setSituation(PhotographicSituation.landscape);
    expect(camera.captureTreatment, 'landscape');
    expect(camera.captureTreatments.containsKey('enhance'), isFalse);
    camera.dispose();
  });
  test(
    'Mode defaults apply recipes while later user overrides survive',
    () async {
      final host = ManualHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.portrait);

      expect(camera.modeDefaultsApplied, isFalse);
      expect(camera.effectiveDepth, 0);
      await camera.useModeDefaults();
      expect(camera.filter, 'auto');
      expect(camera.filterSource, ShootingSettingSource.modeDefault);
      expect(camera.beautifier, 'auto');
      expect(camera.captureTreatment, 'portrait');
      expect(camera.captureTreatments['portrait']!['preset'], 'Polished');
      expect(camera.effectiveDepth, 2);

      await camera.meter(.7, .6);
      await camera.controls(1, false);
      await camera.selectFilterOff();
      await camera.selectBeautifierOff();
      await camera.setDepth(3);
      camera.setSituation(PhotographicSituation.landscape);
      expect(camera.snapshot!.currentEV, 1);
      expect(camera.focusX, .7);
      expect(camera.focusY, .6);
      expect(camera.filter, 'off');
      expect(camera.filterSource, ShootingSettingSource.userOverride);
      expect(camera.beautifier, 'off');
      expect(camera.beautifierSource, ShootingSettingSource.userOverride);
      expect(camera.effectiveDepth, 3);
      expect(camera.depthSource, ShootingSettingSource.userOverride);

      await camera.useModeDefaults();
      expect(camera.snapshot!.currentEV, 0);
      expect(host.lastResetFocus, isTrue);
      expect(camera.filter, 'auto');
      expect(camera.beautifier, 'auto');
      expect(camera.captureTreatment, 'landscape');
      expect(camera.captureTreatments['landscape']!['preset'], 'Vivid');
      expect(camera.effectiveDepth, 0);
      expect(camera.depthSource, ShootingSettingSource.modeDefault);

      camera.setSituation(PhotographicSituation.portrait);
      expect(camera.effectiveDepth, 2);
      await camera.setDepth(4);
      await camera.returnAuto();
      expect(camera.modeDefaultsApplied, isTrue);
      expect(camera.effectiveDepth, 2);
      expect(camera.depthSource, ShootingSettingSource.modeDefault);
      camera.dispose();
    },
  );
  test(
    'Mode focus waits for a subject and a later tap stays authoritative',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.portrait);
      await camera.useModeDefaults();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(host.shootingModeRequests.last.focusStrategy, 'face');
      expect(host.shootingModeRequests.last.focusX, isNull);
      expect(camera.effectiveFocusSummary, 'Standard focus');

      camera.analysis(
        jsonEncode({
          'schemaVersion': 1,
          'configurationId': 'test',
          'frameId': 'portrait-face',
          'timestamp': 100000,
          'imageWidth': 480,
          'imageHeight': 640,
          'displayRotationDegrees': 0,
          'front': false,
          'peopleStatus': 'valid',
          'people': [],
          'peopleScope': 'multiple',
          'faceStatus': 'valid',
          'faces': [
            {
              'x': .2,
              'y': .3,
              'width': .2,
              'height': .2,
              'confidence': .9,
              'label': 'face',
            },
          ],
          'poseStatus': 'unsupported',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(camera.lastFrame, isNotNull, reason: camera.message);
      expect(
        host.shootingModeRequests,
        hasLength(2),
        reason:
            '${camera.nativeShootingModeResult?.fallbackReason} / ${camera.nativeShootingModeError}',
      );
      expect(host.shootingModeRequests.last.focusX, closeTo(.3, .0001));
      expect(host.shootingModeRequests.last.focusY, closeTo(.4, .0001));
      expect(camera.effectiveFocusSummary, 'Face focus');

      await camera.meter(.8, .7);
      final requestsAfterTap = host.shootingModeRequests.length;
      camera.setSituation(PhotographicSituation.landscape);
      await Future<void>.delayed(Duration.zero);
      expect(host.shootingModeRequests, hasLength(requestsAfterTap));
      expect(camera.effectiveFocusSummary, 'Focus override');
      camera.dispose();
    },
  );
  test(
    'Close-up focus defaults to the center and Action reports motion priority',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.closeUp);
      await camera.useModeDefaults();
      camera.analysis(
        jsonEncode({
          'schemaVersion': 1,
          'configurationId': 'test',
          'frameId': 'close-up',
          'timestamp': 100000,
          'imageWidth': 480,
          'imageHeight': 640,
          'displayRotationDegrees': 0,
          'front': false,
          'peopleStatus': 'valid',
          'people': [],
          'peopleScope': 'multiple',
          'faceStatus': 'valid',
          'faces': [],
          'poseStatus': 'unsupported',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(host.shootingModeRequests.last.focusStrategy, 'near');
      expect(host.shootingModeRequests.last.focusX, .5);
      expect(host.shootingModeRequests.last.focusY, .5);
      expect(camera.effectiveFocusSummary, 'Close focus');
      expect(camera.effectiveCapturePrioritySummary, 'Detail-quality capture');

      camera.setSituation(PhotographicSituation.action);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(host.shootingModeRequests.last.capturePriority, 'motion');
      expect(
        camera.effectiveCapturePrioritySummary,
        'Motion-priority auto exposure',
      );
      camera.dispose();
    },
  );
  test(
    'Failed original save blocks capture and survives a controller recreation',
    () async {
      final host = FakeHost()..failSave = true;
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.capturePhoto();
      expect(camera.original!.unsaved, isTrue);
      expect(camera.canCapture, isFalse);
      expect(host.captures, 1);
      final restored = CameraController(host: host, register: false);
      await restored.initialize();
      expect(restored.reviewing, isTrue);
      host.failSave = false;
      await restored.saveSelected();
      expect(restored.original!.unsaved, isFalse);
      expect(host.retained, isNull);
    },
  );
  test('References preserve contextual advice and person overlays', () async {
    final camera = CameraController(host: FakeHost(), register: false);
    await camera.initialize();
    final frame = jsonEncode({
      'schemaVersion': 1,
      'configurationId': 'test',
      'frameId': 'context',
      'timestamp': 100000,
      'imageWidth': 480,
      'imageHeight': 640,
      'displayRotationDegrees': 0,
      'front': false,
      'peopleStatus': 'valid',
      'people': [],
      'peopleScope': 'multiple',
      'faceStatus': 'valid',
      'faces': [],
      'poseStatus': 'unsupported',
    });
    camera.setSituation(PhotographicSituation.food);
    camera.choose(
      camera.catalog.entries.firstWhere((entry) => entry.kind == 'food'),
    );
    camera.analysis(frame);
    expect(camera.advice.type, 'situation');
    expect(camera.contextualGuidance, isNotNull);

    camera.setSituation(PhotographicSituation.landscape);
    camera.choose(
      camera.catalog.entries.firstWhere((entry) => entry.kind == 'landscape'),
    );
    camera.analysis(frame);
    expect(camera.advice.type, startsWith('catalog_landscape:'));
    expect(camera.contextualGuidance, isNull);
    expect(camera.canAdvanceGuidance, isTrue);
    expect(camera.message, isNull);
    for (final situation in [
      PhotographicSituation.group,
      PhotographicSituation.action,
    ]) {
      camera.setSituation(situation);
      camera.choose(
        camera.catalog.entries.firstWhere((entry) => entry.kind == 'pose'),
      );
      camera.analysis(frame);
      expect(camera.advice.type, isNot('situation'));
      expect(
        camera.canAdvanceGuidance,
        isFalse,
        reason:
            'Missing subject must interrupt group/action posture progression',
      );
      expect(camera.contextualGuidance, isNotNull);
      expect(camera.message, isNull);
    }
    camera.dispose();
  });
  test('Stale session measurements cannot replace current advice', () async {
    final camera = CameraController(host: FakeHost(), register: false);
    await camera.initialize();
    camera.analysis('{"configurationId":"old"}');
    expect(camera.lastFrame, isNull);
    final entry = camera.catalog.entries.first;
    camera.choose(entry);
    camera.next();
    expect(camera.advice.recipient, entry.recipient);
    camera.choose(null);
    expect(camera.guidance.isActive, isFalse);
  });
  testWidgets('Timer cancellation prevents background and duplicate captures', (
    tester,
  ) async {
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    camera.watermark = false; // This check isolates capture sequencing/history.
    camera.timerSeconds = 3;
    final first = camera.requestShutter();
    await tester.pump(const Duration(seconds: 1));
    expect(camera.countdown, 2);
    await camera.requestShutter();
    camera.foreground = false;
    await camera.pause();
    await tester.pump(const Duration(seconds: 3));
    await first;
    expect(host.captures, 0);
    expect(camera.countdown, 0);
    camera.foreground = true;
    await camera.start();
    final second = camera.requestShutter();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await second;
    expect(host.captures, 1);
    expect(camera.reviewing, isFalse);
    expect(camera.history.length, 1);
    expect(camera.canCapture, isTrue);
    camera.dispose();
  });
  testWidgets('Burst stops on release and cannot overwrite a failed save', (
    tester,
  ) async {
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    camera.watermark = false; // This check isolates capture sequencing/history.
    final burst = camera.beginLongPress();
    await tester.pump();
    expect(host.captures, 1);
    camera.endLongPress();
    await tester.pump(const Duration(milliseconds: 350));
    await burst;
    expect(host.captures, 1);
    expect(camera.bursting, isFalse);
    host.failSave = true;
    final failed = camera.beginLongPress();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await failed;
    expect(host.captures, 2);
    expect(camera.original!.unsaved, isTrue);
    expect(camera.reviewing, isTrue);
    expect(camera.canCapture, isFalse);
    expect(camera.history.first.unsaved, isTrue);
    camera.dispose();
  });
  test(
    'Recent history retains 25 saved originals and prunes private copies',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.watermark =
          false; // This check isolates capture sequencing/history.
      for (var i = 0; i < 28; i++) {
        await camera.capturePhoto(review: false);
      }
      expect(camera.history.length, 25);
      expect(host.released, 3);
      await camera.openHistory(camera.history.last);
      expect(camera.reviewing, isTrue);
      expect(camera.original!.id, 'original-4');
      camera.dispose();
    },
  );
  testWidgets('Folder import remains reachable in landscape with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final host = FakeHost();
    final camera = CameraController(host: host, register: false);
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open photo library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Photo options'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Import photos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import photos'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('importFolder')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('importFolder')));
    await tester.pumpAndSettle();
    expect(host.importedFolder, isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Capture thumbnail opens its photo, not the newest library item',
    (tester) async {
      final host = FakeHost()
        ..libraryResult = PhotoLibrary(
          status: 'authorized',
          photos: [LibraryPhoto(id: 'other', title: 'Other photo')],
        );
      final camera = CameraController(host: host, register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      camera.watermark = false;
      camera.filter = 'fresh';
      final capture = camera.capturePhoto(review: false);
      await tester.pump();
      await capture;
      await tester.pumpAndSettle();

      final thumbnail = tester.widget<Image>(
        find.descendant(
          of: find.byTooltip('View last photo'),
          matching: find.byType(Image),
        ),
      );
      expect(
        ((thumbnail.image as ResizeImage).imageProvider as FileImage).file.path,
        'effects.jpg',
      );
      await tester.tap(find.byTooltip('View last photo'));
      await tester.pumpAndSettle();
      expect(camera.reviewing, isTrue);
      expect(camera.original!.id, 'original-1-final');
      expect(camera.history.first.id, 'original-1');
      expect(camera.selected!.id, 'original-1-final');
      expect(host.loadedLibraryIds, isEmpty);

      await camera.returnToCamera();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open photo library'), findsNothing);
      expect(find.byKey(const Key('galleryTile')), findsOneWidget);
      await tester.tap(find.byTooltip('View last photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Photo options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open photo library'));
      await tester.pumpAndSettle();
      expect(camera.original!.id, 'copy-other');
      camera.dispose();
    },
  );
  testWidgets(
    'Shutter, Help and settings remain reachable at large text sizes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final camera = CameraController(host: FakeHost(), register: false);
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      expect(
        MediaQuery.textScalerOf(
          tester.element(find.byKey(const Key('shutter'))),
        ).scale(10),
        25,
      );
      expect(find.byKey(const Key('shutter')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settingsButton')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('helpSettingsGroup')));
      await tester.tap(find.byKey(const Key('helpSettingsGroup')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Camera help'));
      await tester.tap(find.text('Camera help'));
      await tester.pumpAndSettle();
      expect(find.text('Dali Camera Help'), findsOneWidget);
      expect(
        find.textContaining(
          'Your photos and camera analysis stay on your phone',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
