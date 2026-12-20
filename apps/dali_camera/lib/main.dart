import 'photo_metadata_sheet.dart';
import 'app_updates.dart';
import 'capture_layout.dart';
import 'capture_feedback.dart';
import 'capture_result_preview.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'camera_controller.dart';
import 'capture_settings.dart';
import 'manual_preview_controls.dart';
import 'camera_selection_row.dart';
import 'reference_chooser.dart';
import 'example_photos.dart';
import 'reference_details.dart';
import 'photo_effect_controls.dart';
import 'review_comparison.dart';
import 'review_filmstrip.dart';
import 'review_treatment_controls.dart';
import 'camera_header.dart';
import 'coaching_overlay.dart';
import 'live_guidance.dart';
import 'landscape_instruments.dart';
import 'app_settings.dart';
import 'camera_tutorial.dart';
import 'beautifier_quick_sheet.dart';
import 'filter_quick_sheet.dart';
import 'style_sheet.dart';
import 'guided_shot.dart';
import 'guided_shot_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DaliApp());
}

bool canLevelHorizon(Map<String, dynamic>? analysis) {
  final horizon = analysis?['horizon'];
  if (horizon is! Map) return false;
  final angle = horizon['angleDegrees'];
  final confidence = horizon['confidence'];
  return angle is num &&
      angle.abs() > 3 &&
      (confidence == null || (confidence is num && confidence > .55));
}

double orientedPreviewAspect(double value, Orientation orientation) {
  final ratio = value.isFinite && value > 0 ? value : .75;
  return orientation == Orientation.landscape
      ? (ratio < 1 ? 1 / ratio : ratio)
      : (ratio > 1 ? 1 / ratio : ratio);
}

double zoomOutTarget(double current, double minimum, double maximum) {
  if (minimum < 1 && current <= 1.01) return minimum;
  return (current / 1.25).clamp(minimum, maximum).toDouble();
}

double zoomInTarget(double current, double minimum, double maximum) {
  if (current < .99 && maximum >= 1) return 1;
  return (current * 1.25).clamp(minimum, maximum).toDouble();
}

class DaliApp extends StatelessWidget {
  const DaliApp({super.key, this.controller, this.onboarding = true});
  final CameraController? controller;
  final bool onboarding;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Dali Camera',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff2aafbc),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xff080b0f),
      useMaterial3: true,
    ),
    home: CameraScreen(controller: controller, onboarding: onboarding),
  );
}

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.controller, this.onboarding = true});
  final CameraController? controller;
  final bool onboarding;
  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  late final CameraController camera;
  bool compare = true;
  bool splitComparison = false;
  String? reviewSourceId;
  String? reviewVersionId;
  String? reviewTool;
  bool reviewSaveChooserOpen = false;
  bool showReviewThumbnails = false;
  bool reviewFullScreen = false;
  String? reviewBeautifierChoice;
  bool initialized = false;
  bool manualToolsVisible = false;
  int displayTurns = 0;
  int orientationRequest = 0;
  static const layoutChannel = MethodChannel('dali/capture_layout');

  Future<void> updateDisplayRotation() async {
    final request = ++orientationRequest;
    try {
      final turns = await layoutChannel.invokeMethod<int>(
        'displayQuarterTurns',
      );
      if (mounted && request == orientationRequest && turns != null) {
        setState(() => displayTurns = turns % 4);
      }
    } on MissingPluginException {
      // Desktop/widget tests have no handset orientation.
    } on PlatformException {
      // Keep the last known orientation until the next metrics update.
    }
  }

  @override
  void didChangeMetrics() {
    updateDisplayRotation();
  }

  int presentedCameraSheets = 0;
  bool guidedReferenceExpanded = false;
  String? guidedReferenceKey;
  final GlobalKey previewPlatformViewKey = GlobalKey(
    debugLabel: 'camera-preview',
  );
  double pinchZoomStart = 1;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    updateDisplayRotation();
    camera = widget.controller ?? CameraController();
    camera.addListener(refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => initialize());
  }

  Future<void> initialize() async {
    if (!mounted) return;
    initialized = true;
    await camera.initialize();
    if (!mounted || !widget.onboarding) return;
    final preferences = await SharedPreferences.getInstance();
    if (mounted && preferences.getBool('captureHintDismissed') != true) {
      setState(() => captureHintPending = true);
    }
  }

  bool captureHintPending = false;

  Future<void> dismissCaptureHint() async {
    if (!captureHintPending) return;
    setState(() => captureHintPending = false);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('captureHintDismissed', true);
  }

  void refresh() {
    if (mounted) {
      setState(() {
        final referenceKey = camera.guidedShot?.entry.key;
        if (guidedReferenceKey != referenceKey) {
          guidedReferenceKey = referenceKey;
          guidedReferenceExpanded = false;
        }
        if (!camera.reviewing && reviewFullScreen) {
          reviewFullScreen = false;
          unawaited(applyReviewSystemUi());
        }
        if (!camera.manualWorkspace) manualToolsVisible = false;
        final source = camera.original?.id;
        final version = camera.selected?.id;
        if (source != reviewSourceId) {
          reviewTool = null;
          reviewBeautifierChoice = null;
          compare = true;
          splitComparison = false;
        } else if (version != reviewVersionId) {
          compare = false;
          splitComparison = false;
        }
        reviewSourceId = source;
        reviewVersionId = version;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (reviewFullScreen) unawaited(applyReviewSystemUi());
      updateDisplayRotation();
      camera.foreground = true;
      if (initialized) camera.start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      camera.foreground = false;
      camera.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    camera.removeListener(refresh);
    if (reviewFullScreen) {
      reviewFullScreen = false;
      unawaited(applyReviewSystemUi());
    }
    if (widget.controller == null) {
      camera.pause();
      camera.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = MediaQuery.orientationOf(context);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Keep the live preview's bounds and attachment stable under review.
          ExcludeSemantics(
            excluding: camera.reviewing,
            child: IgnorePointer(
              ignoring: camera.reviewing,
              child: SafeArea(child: live(current)),
            ),
          ),
          if (camera.reviewing)
            Material(
              color: reviewFullScreen
                  ? Colors.black
                  : Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(
                top: !reviewFullScreen,
                bottom: !reviewFullScreen,
                left: !reviewFullScreen,
                right: !reviewFullScreen,
                child: review(),
              ),
            ),
        ],
      ),
    );
  }

  Widget live(Orientation orientation) {
    final latestPhoto = camera.original == null
        ? null
        : camera.selected ?? camera.original;
    final zoomMinimum = camera.snapshot?.minimumZoom ?? 1;
    final zoomMaximum = camera.snapshot?.maximumZoom ?? 1;
    final zoomCurrent = camera.snapshot?.currentZoom ?? zoomMinimum;
    final zoomAvailable = zoomMaximum > zoomMinimum + .01;
    final turns = orientation == Orientation.landscape
        ? (displayTurns.isOdd ? displayTurns : 1)
        : (displayTurns == 2 ? 2 : 0);
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(
                width: 112,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('galleryTile'),
                      tooltip: latestPhoto == null
                          ? 'Open photo library'
                          : 'View last photo',
                      icon: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: UprightCaptureControl(
                          child: latestPhoto == null
                              ? Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: .35),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: .5),
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.photo_outlined,
                                    size: 26,
                                  ),
                                )
                              : Image.file(
                                  File(latestPhoto.path),
                                  width: 44,
                                  height: 44,
                                  cacheWidth: 160,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, error, stack) => const Icon(
                                    Icons.photo_outlined,
                                    size: 26,
                                  ),
                                ),
                        ),
                      ),
                      onPressed: camera.busy
                          ? null
                          : latestPhoto == null
                          ? () => cameraSheet(openPhotoLibrary)
                          : camera.openLatest,
                    ),
                  ],
                ),
              ),
              Semantics(
                label: camera.takingPhoto
                    ? 'Taking photo'
                    : camera.busy
                    ? 'Photo processing'
                    : 'Take photo',
                button: true,
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: GestureDetector(
                    onLongPressStart: (_) => camera.beginLongPress(),
                    onLongPressEnd: (_) => camera.endLongPress(),
                    onLongPressCancel: camera.endLongPress,
                    child: FilledButton(
                      key: const Key('shutter'),
                      onPressed: camera.canCapture
                          ? camera.requestShutter
                          : null,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        padding: EdgeInsets.zero,
                      ),
                      child: SizedBox(
                        width: 60,
                        height: 60,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.black.withValues(alpha: .35),
                              width: 3,
                            ),
                          ),
                          child: Center(
                            child: camera.timerSeconds > 0
                                ? UprightCaptureControl(
                                    child: Text(
                                      '${camera.timerSeconds}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 112,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (camera.compactCoachEnabled)
                      HeaderAction(
                        key: const Key('compactIdeasButton'),
                        tooltip: 'Ideas',
                        size: 52,
                        radius: 10,
                        onPressed: () => cameraSheet(examplePhotos),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.photo_library_outlined, size: 20),
                            Text(
                              'Ideas',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    HeaderAction(
                      key: const Key('coachingToggle'),
                      tooltip: camera.compactCoachEnabled
                          ? (camera.compactCoachActive
                                ? 'Turn Coach off'
                                : 'Turn Coach on')
                          : (camera.guidanceShown
                                ? 'Close guidance'
                                : 'Open guidance'),
                      size: 52,
                      radius: 10,
                      selected: camera.guidanceShown,
                      onPressed: camera.compactCoachEnabled
                          ? camera.toggleCompactCoach
                          : () => setState(() {
                              camera.guidanceOverlayVisible =
                                  !camera.guidanceOverlayVisible;
                              camera.guidanceDetailsVisible = false;
                              if (camera.guidanceOverlayVisible &&
                                  !camera.coachingEnabled) {
                                camera.setCoachingEnabled(true);
                              }
                            }),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            camera.guidanceShown
                                ? Icons.lightbulb
                                : Icons.lightbulb_outline,
                            size: 20,
                          ),
                          Text(
                            camera.compactCoachEnabled ? 'Coach' : 'Guide',
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final preview = LayoutBuilder(
      builder: (context, bounds) => Center(
        child: AspectRatio(
          key: const Key('captureViewport'),
          aspectRatio: orientedPreviewAspect(camera.aspectRatio, orientation),
          child: LayoutBuilder(
            builder: (context, previewBounds) => Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onScaleStart: zoomAvailable
                      ? (_) => pinchZoomStart = zoomCurrent
                      : null,
                  onScaleUpdate: zoomAvailable
                      ? (details) {
                          if (details.pointerCount < 2) return;
                          camera.zoom(pinchZoomStart * details.scale);
                        }
                      : null,
                  onTapUp:
                      camera.capturePreviewPath == null &&
                          camera.snapshot?.supportsTap == true
                      ? (details) => camera.meter(
                          details.localPosition.dx / previewBounds.maxWidth,
                          details.localPosition.dy / previewBounds.maxHeight,
                        )
                      : null,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (!camera.livePreviewEnabled)
                        const ColoredBox(color: Colors.black)
                      else if (Platform.isAndroid)
                        AndroidView(
                          key: previewPlatformViewKey,
                          viewType: 'dali/camera',
                        )
                      else if (Platform.isIOS)
                        UiKitView(
                          key: previewPlatformViewKey,
                          viewType: 'dali/camera',
                        )
                      else
                        const Center(
                          child: Text('Use an Android or iOS phone.'),
                        ),
                      if (zoomAvailable)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 10,
                          child: Center(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .62),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: const Key('zoomOut'),
                                    tooltip: 'Zoom out',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: zoomCurrent > zoomMinimum + .01
                                        ? () => camera.zoom(
                                            zoomOutTarget(
                                              zoomCurrent,
                                              zoomMinimum,
                                              zoomMaximum,
                                            ),
                                          )
                                        : null,
                                    icon: const Icon(Icons.remove, size: 18),
                                  ),
                                  SizedBox(
                                    width: 52,
                                    child: Text(
                                      '${zoomCurrent.toStringAsFixed(1)}×',
                                      key: const Key('zoomValue'),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: const Key('zoomIn'),
                                    tooltip: 'Zoom in',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: zoomCurrent < zoomMaximum - .01
                                        ? () => camera.zoom(
                                            zoomInTarget(
                                              zoomCurrent,
                                              zoomMinimum,
                                              zoomMaximum,
                                            ),
                                          )
                                        : null,
                                    icon: const Icon(Icons.add, size: 18),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (camera.guidanceShown &&
                          !camera.guidedShotActive &&
                          !camera.compactCoachMode &&
                          camera.coachingEnabled &&
                          camera.analysisNotice == null &&
                          camera.landscape)
                        Positioned(
                          left: 10,
                          top: 10,
                          child: LandscapeInstrumentOverlay(
                            state: camera.landscapeInstruments,
                          ),
                        ),
                      if (camera.guidanceShown &&
                          !camera.guidedShotActive &&
                          !camera.compactCoachMode &&
                          camera.guidanceDetailsVisible &&
                          camera.coachingEnabled &&
                          camera.analysisNotice == null &&
                          camera.activeSituation.showsPersonOverlay)
                        CoachingOverlay(
                          advice: camera.advice,
                          visualFirst:
                              camera.activeSituation ==
                              PhotographicSituation.portrait,
                          guidedAction: camera.canAdvanceGuidance
                              ? camera.guidance.currentAction
                              : null,
                          animate: camera.livePreviewEnabled,
                          frame: camera.debug ? camera.lastFrame : null,
                        ),
                      if (camera.watermark)
                        Positioned(
                          right: 14,
                          bottom: 64,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: .86,
                              child: Image.asset(
                                'assets/branding/dali-cam-watermark.png',
                                width: 110,
                                semanticLabel: 'Dali Cam watermark preview',
                              ),
                            ),
                          ),
                        ),
                      if (camera.countdown > 0)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .72),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.timer, size: 32),
                                Text(
                                  '${camera.countdown}',
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(
                                    fontSize: 88,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                TextButton(
                                  onPressed: camera.cancelSequence,
                                  child: const Text('Cancel timer'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (camera.bursting)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: .82),
                              borderRadius: BorderRadius.circular(40),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('BURST'),
                                Text(
                                  '${camera.burstCount}',
                                  style: const TextStyle(
                                    fontSize: 42,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (camera.focusX != null && camera.focusY != null)
                        Positioned(
                          left: camera.focusX! * previewBounds.maxWidth - 10,
                          top: camera.focusY! * previewBounds.maxHeight - 10,
                          child: IgnorePointer(
                            child: Semantics(
                              label: 'Focus point',
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: Colors.redAccent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
                                      spreadRadius: 1,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (camera.snapshot?.locked == true ||
                          camera.snapshot?.manualExposure == true)
                        Positioned(
                          top: 10,
                          right: 10,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .68),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Text(
                                camera.snapshot?.manualExposure == true
                                    ? 'M'
                                    : 'AF-L  AE-L',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (camera.manualWorkspace &&
                          manualToolsVisible &&
                          camera.countdown == 0 &&
                          !camera.bursting)
                        ManualPreviewControls(camera: camera),
                      if (camera.capturePreviewPath != null && !camera.bursting)
                        CaptureResultPreview(
                          key: const Key('captureResultPreview'),
                          path: camera.capturePreviewPath!,
                          status: camera.capturePreviewStatus,
                          complete: !camera.busy,
                        ),
                      CaptureFeedback(sequence: camera.capturedPhotoSequence),
                    ],
                  ),
                ),
                if (camera.guidedShotActive &&
                    camera.canCapture &&
                    guidedReferenceExpanded)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Material(
                      key: const Key('guidedReferencePeek'),
                      color: Colors.black.withValues(alpha: .88),
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: (previewBounds.maxWidth * .36).clamp(
                          90.0,
                          150.0,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  tooltip: 'View reference details',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => cameraSheet(
                                    () => showGuidedReference(
                                      camera.guidedShot!.entry,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.open_in_full,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Hide enlarged reference',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => setState(
                                    () => guidedReferenceExpanded = false,
                                  ),
                                  icon: const Icon(Icons.close, size: 20),
                                ),
                              ],
                            ),
                            SizedBox(
                              height: (previewBounds.maxHeight * .42 - 36)
                                  .clamp(32.0, 160.0),
                              child: Image.asset(
                                camera.guidedShot!.entry.asset,
                                fit: BoxFit.contain,
                                semanticLabel: 'Enlarged reference photo',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (camera.guidedShotActive && camera.canCapture)
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 8,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 360,
                          maxHeight:
                              previewBounds.maxHeight *
                              (guidedReferenceExpanded ? .48 : .68),
                        ),
                        child: GuidedShotPanel(
                          session: camera.guidedShot!,
                          cue: camera.guidedLiveCue,
                          onReference: () => setState(
                            () => guidedReferenceExpanded =
                                !guidedReferenceExpanded,
                          ),
                          onNext: () => camera.advanceGuidedShot(),
                          onSkip: () => camera.advanceGuidedShot(skipped: true),
                          onExit: camera.endGuidedShot,
                        ),
                      ),
                    ),
                  ),
                if (captureHintPending &&
                    camera.canCapture &&
                    camera.viewfinderMessage == null &&
                    !camera.guidedShotActive &&
                    !manualToolsVisible &&
                    camera.capturePreviewPath == null &&
                    camera.compactCue == null &&
                    (!camera.guidanceShown || camera.compactCoachMode))
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 60,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 330,
                          maxHeight: previewBounds.maxHeight * .45,
                        ),
                        child: Material(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(12),
                          child: SingleChildScrollView(
                            child: ListTile(
                              onTap: camera.compactCoachEnabled
                                  ? () => cameraSheet(examplePhotos)
                                  : () async {
                                      await dismissCaptureHint();
                                      if (mounted) {
                                        await camera.setCompactCoachEnabled(
                                          true,
                                        );
                                      }
                                    },
                              title: Text(
                                camera.compactCoachEnabled
                                    ? 'Open Ideas to try a reference photo.'
                                    : 'Try the compact layout with Coach, Ideas and Style.',
                              ),
                              trailing: IconButton(
                                tooltip: 'Dismiss camera tip',
                                onPressed: dismissCaptureHint,
                                icon: const Icon(Icons.close),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (camera.compactCue case final cue?)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 66,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 330),
                        child: Material(
                          key: const Key('compactCoachCue'),
                          color: Colors.black.withValues(alpha: .85),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () =>
                                cameraSheet(() => compactCoachDetails(cue)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    cue.direction != null
                                        ? coachingDirectionIcon(cue.direction!)
                                        : cue.tone == AdviceTone.ready
                                        ? Icons.check_circle_outline
                                        : Icons.center_focus_strong,
                                    color: guidanceColor(cue.tone),
                                    size: 27,
                                  ),
                                  const SizedBox(width: 9),
                                  Flexible(
                                    child: Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        cue.instruction,
                                        key: const Key(
                                          'compactCoachInstruction',
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (camera.guidanceShown &&
                    !camera.guidedShotActive &&
                    !camera.compactCoachMode &&
                    camera.analysisNotice == null &&
                    camera.countdown == 0 &&
                    !camera.bursting)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 66,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 360,
                          maxHeight: previewBounds.maxHeight * .48,
                        ),
                        child: Material(
                          key: const Key('captureGuidanceOverlay'),
                          color: Colors.black.withValues(alpha: .82),
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextButton.icon(
                                        key: const Key('examplePhotosButton'),
                                        onPressed: () =>
                                            cameraSheet(examplePhotos),
                                        icon: const Icon(
                                          Icons.photo_library_outlined,
                                        ),
                                        label: const Text('Example photos'),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Close guidance',
                                      onPressed: camera.compactCoachEnabled
                                          ? camera.toggleCompactCoach
                                          : () => setState(
                                              () =>
                                                  camera.guidanceOverlayVisible =
                                                      false,
                                            ),
                                      icon: const Icon(Icons.close),
                                    ),
                                  ],
                                ),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    camera
                                            .contextualGuidance
                                            ?.advice
                                            .instruction ??
                                        camera.advice.instruction,
                                    key: const Key('guidanceInstruction'),
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => setState(
                                    () => camera.guidanceDetailsVisible =
                                        !camera.guidanceDetailsVisible,
                                  ),
                                  child: Text(
                                    camera.guidanceDetailsVisible
                                        ? 'Hide examples and details'
                                        : 'Examples and details',
                                  ),
                                ),
                                if (camera.guidanceDetailsVisible)
                                  LiveGuidancePanel(
                                    camera: camera,
                                    onExample: (entry) =>
                                        cameraSheet(() => details(entry)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (camera.viewfinderMessage == null &&
                    camera.photoOutputReviewPending &&
                    !camera.busy)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Material(
                      color: Colors.black87,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: Text(
                              'Review what Dali Cam includes in new photos.',
                            ),
                          ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: () => cameraSheet(
                                  () => settings(reviewPhotoOutput: true),
                                ),
                                child: const Text('Review photo settings'),
                              ),
                              TextButton(
                                onPressed:
                                    camera.acknowledgePhotoOutputSettings,
                                child: const Text('Dismiss'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (camera.viewfinderMessage != null)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Material(
                      color: Colors.black87,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(camera.viewfinderMessage!),
                            ),
                            if (camera.cameraError != null)
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: camera.start,
                                    child: const Text('Retry camera'),
                                  ),
                                  TextButton(
                                    onPressed: camera.host.openSettings,
                                    child: const Text('Open Settings'),
                                  ),
                                ],
                              ),
                            if (camera.cameraError == null &&
                                camera.message == null &&
                                camera.voiceNotice != null)
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: () => camera.setVoice(true),
                                    child: const Text('Retry voice shutter'),
                                  ),
                                  TextButton(
                                    onPressed: () => camera.setVoice(false),
                                    child: const Text('Turn off voice shutter'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: CameraHeader(
        manualVisible: manualToolsVisible,
        manualMode: camera.manualWorkspace,
        situation: SituationMenuButton(camera: camera),
        onManual: camera.busy || camera.controlBusy
            ? null
            : () async {
                if (!camera.manualWorkspace) await camera.enterManual();
                if (mounted && camera.manualWorkspace) {
                  setState(() => manualToolsVisible = !manualToolsVisible);
                }
              },
        onSettings: camera.busy ? null : () => cameraSheet(settings),
        onSwitch: camera.starting || camera.busy ? null : camera.switchLens,
      ),
    );
    return CaptureRotation(
      turns: turns,
      child: RotatedBox(
        quarterTurns: -turns,
        child: Column(
          children: [
            header,
            Expanded(
              child: RotatedBox(
                quarterTurns: turns,
                child: CaptureRotation(turns: 0, child: preview),
              ),
            ),
            SizedBox(
              height: 54,
              child: CameraSelectionRow(
                camera: camera,
                showGuides: camera.guidanceShown && !camera.guidedShotActive,
                onFilterLongPress: () =>
                    cameraSheet(() => showFilterQuickSheet(context, camera)),
                onBeautifierLongPress: () => cameraSheet(
                  () => showBeautifierQuickSheet(context, camera),
                ),
                onStyle: () =>
                    cameraSheet(() => showStyleSheet(context, camera)),
              ),
            ),
            controls,
          ],
        ),
      ),
    );
  }

  Future<void> compactCoachDetails(Advice cue) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        cue.instruction,
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(switch (cue.recipient) {
                        'Photographer' =>
                          'Adjust the camera position or aim, then check the framing in the viewfinder.',
                        'Subject' =>
                          'Give the person time to make the adjustment.',
                        _ => 'Take the photo whenever you are ready.',
                      }),
                      const SizedBox(height: 16),
                      if (camera.canAdvanceGuidance)
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, 'next'),
                          child: const Text('Next reference step'),
                        ),
                      OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, 'ideas'),
                        child: const Text('Example photos'),
                      ),
                    ],
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'next') camera.next();
    if (action == 'ideas') await examplePhotos();
  }

  Future<void> cameraSheet(Future<void> Function() show) async {
    presentedCameraSheets++;
    camera.setControlsPresented(true);
    try {
      await show();
    } finally {
      presentedCameraSheets--;
      if (mounted) camera.setControlsPresented(presentedCameraSheets > 0);
    }
  }

  Future<void> openReviewTool(String tool) async {
    if (camera.busy || camera.reviewLoading) return;
    if (tool != 'menu') {
      if (!await camera.prepareReviewEdit(analyze: tool == 'edit')) return;
      if (!mounted || !camera.reviewing) return;
    }
    setState(() {
      reviewTool = reviewTool == tool ? null : tool;
      if (tool == 'enhance') camera.reviewTreatment = 'enhance';
      if (tool == 'beautifier' &&
          camera.reviewTreatments.containsKey(reviewBeautifierChoice)) {
        camera.reviewTreatment = reviewBeautifierChoice!;
      }
    });
  }

  bool get hasReviewEdits =>
      camera.original != null &&
      camera.selected != null &&
      camera.selected!.id != camera.original!.id;

  Widget reviewComparisonControls() => ReviewModeControls(
    value: splitComparison
        ? 'split'
        : compare
        ? 'before'
        : 'after',
    onChanged: (value) => setState(() {
      compare = value == 'before';
      splitComparison = value == 'split';
    }),
  );

  Widget reviewEditor() {
    if (reviewTool == 'menu') {
      return Column(
        children: [
          for (final tool in [
            'auto',
            'enhance',
            'filters',
            'beautifier',
            'edit',
          ])
            ListTile(
              key: Key('reviewTool_$tool'),
              leading: Icon(
                {
                  'auto': Icons.auto_awesome,
                  'enhance': Icons.auto_fix_high,
                  'filters': Icons.filter_vintage,
                  'beautifier': Icons.face,
                  'edit': Icons.crop,
                }[tool],
              ),
              title: Text(
                {
                  'auto': 'Auto',
                  'enhance': 'General Enhancer',
                  'filters': 'Filter',
                  'beautifier': 'Beautifier',
                  'edit': 'Crop and Edit',
                }[tool]!,
              ),
              subtitle: Text(
                {
                  'auto': 'Automatically apply a balanced enhancement',
                  'enhance': 'Adjust tone, color and detail',
                  'filters': 'Apply a preset color style',
                  'beautifier': 'Choose a portrait or landscape polish',
                  'edit': 'Crop, rotate and straighten the photo',
                }[tool]!,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: camera.busy
                  ? null
                  : () async {
                      await openReviewTool(tool);
                      if (tool == 'auto') camera.autoEnhanceReview();
                    },
            ),
        ],
      );
    }
    if (reviewTool == 'auto') {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const Text('Auto improves this photo using a balanced treatment.'),
            const SizedBox(height: 8),
            Text(
              'Suggested treatment: ${treatmentTitles[camera.autoReviewTreatment]}',
            ),
            TextButton.icon(
              onPressed: camera.busy ? null : camera.autoEnhanceReview,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Apply Auto'),
            ),
          ],
        ),
      );
    }
    if (reviewTool == 'filters') {
      return CaptureStyleControls(
        camera: camera,
        review: true,
        initiallyExpanded: true,
      );
    }
    if (reviewTool == 'beautifier') {
      return Column(
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('reviewBeautifierChoice_$reviewBeautifierChoice'),
            initialValue: reviewBeautifierChoice,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Beautifier'),
            hint: const Text('Choose a beautifier'),
            items: [
              const DropdownMenuItem(
                value: 'original',
                child: Text('None (original)'),
              ),
              for (final item in treatmentTitles.entries)
                DropdownMenuItem(value: item.key, child: Text(item.value)),
            ],
            onChanged: camera.busy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() => reviewBeautifierChoice = value);
                    if (value == 'original') {
                      camera.variant();
                    } else {
                      final settings = camera.reviewTreatments[value]!;
                      if (settings['strength'] == 0) settings['strength'] = 3;
                      camera.requestReviewTreatment(value);
                    }
                  },
          ),
          if (camera.reviewTreatments.containsKey(reviewBeautifierChoice)) ...[
            ReviewTreatmentControls(
              camera: camera,
              showTreatmentSelector: false,
            ),
            PhotoEffectControls(
              camera: camera,
              review: true,
              showTreatmentSelector: false,
            ),
          ],
        ],
      );
    }
    if (reviewTool == 'enhance') {
      const kinds = ['enhance'];
      return Column(
        children: [
          ReviewTreatmentControls(
            camera: camera,
            allowedTreatments: kinds,
            showTreatmentSelector: false,
          ),
          PhotoEffectControls(
            camera: camera,
            review: true,
            allowedTreatments: kinds,
            showTreatmentSelector: false,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hasReviewEdits) reviewComparisonControls(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: camera.busy ? null : () => camera.variant(crop: true),
              icon: const Icon(Icons.crop),
              label: const Text('Tighter crop'),
            ),
            OutlinedButton.icon(
              onPressed: camera.busy
                  ? null
                  : () => camera.variant(rotation: -90),
              icon: const Icon(Icons.rotate_left),
              label: const Text('Rotate left'),
            ),
            OutlinedButton.icon(
              onPressed: camera.busy
                  ? null
                  : () => camera.variant(rotation: 90),
              icon: const Icon(Icons.rotate_right),
              label: const Text('Rotate right'),
            ),
            for (final treatment in ['reframe', 'level'])
              OutlinedButton(
                onPressed:
                    camera.busy ||
                        camera.photoAnalysis?[treatment == 'reframe'
                                ? 'reframe'
                                : 'horizon'] ==
                            null ||
                        (treatment == 'level' &&
                            !canLevelHorizon(camera.photoAnalysis))
                    ? null
                    : () => camera.applyTreatment(treatment),
                child: Text(
                  treatment == 'reframe' ? 'Auto reframe' : 'Level horizon',
                ),
              ),
            TextButton.icon(
              onPressed: camera.busy ? null : () => camera.variant(),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Reset edits'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> saveReviewPhoto() async {
    if (reviewSaveChooserOpen ||
        camera.busy ||
        camera.original == null ||
        camera.selected == null) {
      return;
    }
    if (camera.original!.unsaved) {
      await camera.saveSelected();
      return;
    }
    setState(() => reviewSaveChooserOpen = true);
    try {
      final source = camera.original!;
      final edited = camera.selected!;
      String? target;
      try {
        target = await camera.host.replacementTarget(source);
      } catch (_) {
        // A read-only or unavailable source can still be saved as a new photo.
      }
      if (!mounted ||
          camera.original?.id != source.id ||
          camera.selected?.id != edited.id ||
          camera.busy) {
        return;
      }
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save photo'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                key: const Key('replaceReviewPhoto'),
                leading: const Icon(Icons.save),
                title: const Text('Replace original'),
                subtitle: Text(
                  target == null
                      ? 'Unavailable for this source'
                      : 'Update the existing photo in Photos',
                ),
                enabled: target != null,
                onTap: target == null
                    ? null
                    : () => Navigator.pop(ctx, 'replace'),
              ),
              ListTile(
                key: const Key('saveReviewPhotoAs'),
                leading: const Icon(Icons.add_photo_alternate),
                title: const Text('Save as a new photo'),
                subtitle: const Text('Keep the original unchanged'),
                onTap: () => Navigator.pop(ctx, 'copy'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (choice == null ||
          !mounted ||
          camera.original?.id != source.id ||
          camera.selected?.id != edited.id ||
          camera.busy) {
        return;
      }
      await camera.saveSelected(replaceId: choice == 'replace' ? target : null);
      if (camera.message == 'Photo replaced' ||
          camera.message == 'Selected copy saved to Photos') {
        await camera.commitReviewEdits();
        if (mounted) setState(() => reviewTool = null);
      }
    } finally {
      if (mounted) setState(() => reviewSaveChooserOpen = false);
    }
  }

  Future<void> discardReviewPhoto() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved photo?'),
        content: const Text(
          'This removes the recovery copy. Save it first to keep it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep photo'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirm == true) await camera.discard();
  }

  Future<bool> leaveReviewEdits() async {
    if (!hasReviewEdits) {
      setState(() => reviewTool = null);
      return true;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keep your edits?'),
        content: const Text('Save the edited photo or discard these changes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Discard edits'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return false;
    if (choice == 'save') {
      await saveReviewPhoto();
      if (hasReviewEdits) return false;
    } else {
      await camera.variant();
    }
    if (mounted) setState(() => reviewTool = null);
    return true;
  }

  Future<void> applyReviewSystemUi() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(
        reviewFullScreen
            ? SystemUiMode.immersiveSticky
            : SystemUiMode.edgeToEdge,
      );
    } on PlatformException {
      // The photo can still fill the app viewport if system bars are enforced.
    } on MissingPluginException {
      // Widget tests and non-mobile hosts may not provide system UI controls.
    }
  }

  void toggleReviewFullScreen() {
    if (!camera.reviewing || camera.original == null) return;
    setState(() => reviewFullScreen = !reviewFullScreen);
    unawaited(applyReviewSystemUi());
  }

  Future<void> backToCamera() async {
    if (reviewFullScreen) {
      toggleReviewFullScreen();
      return;
    }
    if (await leaveReviewEdits()) await camera.returnToCamera();
  }

  Future<void> browseReview(int direction) async {
    if (camera.busy || camera.reviewLoading) return;
    if (!await leaveReviewEdits()) return;
    if (direction > 0) {
      await camera.nextPhoto();
    } else {
      await camera.previousPhoto();
    }
  }

  Future<void> showPhotoInfo() async {
    final title = camera.reviewTitle;
    final basic = camera.reviewInfo == null
        ? null
        : Map<String, dynamic>.from(camera.reviewInfo!);
    final metadata = camera.readReviewMetadata();
    final edited = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => PhotoMetadataSheet(
        title: title,
        basic: basic,
        metadata: metadata,
        onEdit: camera.editReviewMetadata,
        localWatermarkOwnerId: camera.watermarkOwnerId,
        watermarkCreationUnlocked: camera.watermarkUnlocked,
      ),
    );
    if (edited == true && mounted) await saveReviewPhoto();
  }

  Future<void> deletePhoto() async {
    if (camera.original?.unsaved == true) {
      await discardReviewPhoto();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete photo from library?'),
        content: const Text(
          'Your phone may ask you to confirm moving this photo to trash or deleting it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await camera.deleteReviewPhoto();
  }

  Widget review() => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) backToCamera();
    },
    child: Column(
      children: [
        if (!reviewFullScreen)
          SizedBox(
            height: 52,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Back to camera',
                  onPressed: backToCamera,
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    camera.reviewTitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Photo options',
                  enabled: !camera.busy && !camera.reviewLoading,
                  onSelected: (value) async {
                    if (!await leaveReviewEdits()) return;
                    if (value == 'thumbnails') {
                      setState(
                        () => showReviewThumbnails = !showReviewThumbnails,
                      );
                      return;
                    }
                    if (value == 'library') await openPhotoLibrary();
                    if (value == 'import') await choosePhotos();
                    if (value == 'settings') await camera.host.openSettings();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'thumbnails',
                      child: Text('Show or hide thumbnails'),
                    ),
                    PopupMenuItem(
                      value: 'library',
                      child: Text('Open photo library'),
                    ),
                    PopupMenuItem(
                      value: 'import',
                      child: Text('Import photos'),
                    ),
                    PopupMenuItem(
                      value: 'settings',
                      child: Text('Photo access settings'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          key: const Key('reviewImageArea'),
          child: camera.original == null || camera.selected == null
              ? Center(
                  child: Text(
                    camera.reviewLoading
                        ? 'Loading photo...'
                        : 'No accessible photos',
                  ),
                )
              : ReviewPhotoViewer(
                  key: ValueKey(camera.reviewAssetId ?? camera.original!.id),
                  before: camera.original!.path,
                  after: camera.selected!.path,
                  mode: splitComparison
                      ? 'split'
                      : compare
                      ? 'before'
                      : 'after',
                  onSwipe: browseReview,
                  onZoom: () => camera.prepareReviewEdit(),
                  onToggleFullScreen: toggleReviewFullScreen,
                  fullScreen: reviewFullScreen,
                ),
        ),
        if (!reviewFullScreen) ...[
          if (showReviewThumbnails &&
              camera.reviewCount > 0 &&
              reviewTool == null)
            ReviewFilmstrip(
              camera: camera,
              onSelect: (index) async {
                if (await leaveReviewEdits()) {
                  await camera.selectReviewPhoto(index);
                }
              },
            ),
          if (reviewTool == null && camera.guidedCaptureForReview != null)
            TextButton.icon(
              key: const Key('guidedReferenceComparison'),
              onPressed: camera.busy || camera.reviewLoading
                  ? null
                  : () => compareGuidedPhoto(camera.guidedCaptureForReview!),
              icon: const Icon(Icons.compare_outlined),
              label: const Text('Compare with reference'),
            ),
          if (camera.busy || camera.reviewLoading)
            const LinearProgressIndicator(minHeight: 2),
          if (camera.message != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                camera.message!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (camera.message?.contains('Try again') == true &&
              !camera.reviewLoading)
            TextButton(
              onPressed: camera.retryReviewLoad,
              child: const Text('Retry'),
            ),
          if (hasReviewEdits) reviewComparisonControls(),
          if (reviewTool != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height *
                    (MediaQuery.sizeOf(context).width >
                            MediaQuery.sizeOf(context).height
                        ? (reviewTool == 'menu' ? .35 : .25)
                        : (reviewTool == 'menu' ? .54 : .32)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          {
                            'menu': 'Edit photo',
                            'auto': 'Auto',
                            'enhance': 'General Enhancer',
                            'filters': 'Filter',
                            'beautifier': 'Beautifier',
                            'edit': 'Crop and Edit',
                          }[reviewTool]!,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close photo tools',
                        onPressed: () => setState(() => reviewTool = null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      key: ValueKey('reviewEditor_$reviewTool'),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: reviewEditor(),
                    ),
                  ),
                ],
              ),
            ),
          if (reviewTool != null ||
              hasReviewEdits ||
              camera.original?.unsaved == true)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: camera.busy ? null : leaveReviewEdits,
                    child: const Text('Cancel'),
                  ),
                  const Spacer(),
                  if (hasReviewEdits || camera.original?.unsaved == true)
                    FilledButton(
                      key: const Key('saveReviewEdits'),
                      onPressed: camera.busy ? null : saveReviewPhoto,
                      child: Text(
                        camera.original?.unsaved == true
                            ? 'Retry save'
                            : 'Save',
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            height: 56,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: 'Share',
                  onPressed:
                      camera.busy ||
                          camera.reviewLoading ||
                          camera.original == null
                      ? null
                      : () => camera.shareReviewPhoto(originalView: compare),
                  icon: const Icon(Icons.ios_share),
                ),
                IconButton(
                  tooltip: camera.reviewInfo?['favoriteSupported'] == true
                      ? 'Favorite'
                      : 'Favorite unavailable for this photo',
                  onPressed:
                      camera.busy ||
                          camera.reviewLoading ||
                          camera.reviewInfo?['favoriteSupported'] != true
                      ? null
                      : camera.toggleFavorite,
                  icon: Icon(
                    camera.reviewInfo?['favorite'] == true
                        ? Icons.favorite
                        : Icons.favorite_border,
                  ),
                ),
                IconButton(
                  key: const Key('reviewEnhanceButton'),
                  tooltip: 'Edit',
                  onPressed:
                      camera.busy ||
                          camera.reviewLoading ||
                          camera.original == null
                      ? null
                      : () => openReviewTool('menu'),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Info',
                  onPressed: camera.original == null ? null : showPhotoInfo,
                  icon: const Icon(Icons.info_outline),
                ),
                IconButton(
                  tooltip: camera.original?.unsaved == true
                      ? 'Discard unsaved photo'
                      : 'Delete',
                  onPressed:
                      camera.busy ||
                          camera.reviewLoading ||
                          (camera.reviewAssetId == null &&
                              camera.original?.unsaved != true)
                      ? null
                      : deletePhoto,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );

  Future<void> openFullScreen({String? mode}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FullScreenReview(
        before: camera.original!.path,
        after: camera.selected!.path,
        initialMode:
            mode ??
            (splitComparison
                ? 'split'
                : compare
                ? 'before'
                : 'after'),
      ),
    ),
  );

  Future<void> openPhotoLibrary() async {
    final opened = await camera.openPhotoLibrary();
    if (!mounted) return;
    setState(() {
      compare = true;
      splitComparison = false;
    });
    if (!opened) await choosePhotos();
  }

  Future<void> choosePhotos() async {
    final folder = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  camera.message ??
                      'Import up to 20 photos, or 50 from a folder',
                ),
              ),
              if (camera.message?.contains('denied') == true)
                ListTile(
                  leading: const Icon(Icons.settings),
                  title: const Text('Open Photos settings'),
                  onTap: camera.host.openSettings,
                ),
              ListTile(
                key: const Key('importPhotos'),
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Select photos'),
                onTap: () => Navigator.pop(context, false),
              ),
              ListTile(
                key: const Key('importFolder'),
                leading: const Icon(Icons.folder_open),
                title: const Text('Open folder'),
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (folder == null || !mounted) return;
    await camera.pick(folder: folder);
    if (mounted) setState(() => compare = true);
  }

  Future<void> examplePhotos() async {
    await dismissCaptureHint();
    if (!mounted) return;
    final selected = await showModalBottomSheet<CatalogEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .85,
        child: ExamplePhotos(
          catalog: camera.catalog,
          initialKind: camera.catalogKind,
          onExample: (entry) async {
            final shot = await referenceDetails(entry, syncSelection: false);
            if (shot != null && ctx.mounted) Navigator.pop(ctx, shot);
          },
        ),
      ),
    );
    if (mounted && selected != null) camera.beginGuidedShot(selected);
  }

  Future<void> chooser() async {
    camera.cancelSequence();
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .85,
        child: ReferenceChooser(
          catalog: camera.catalog,
          kind: camera.catalogKind,
          selected: camera.guidance.entry,
          onExample: (entry) async {
            final shot = await referenceDetails(entry);
            if (shot != null && ctx.mounted) Navigator.pop(ctx, (guided: shot));
          },
        ),
      ),
    );
    if (!mounted) return;
    if (result == 'natural') camera.choose(null);
    if (result is CatalogEntry) camera.choose(result);
    if (result case (guided: final CatalogEntry entry)) {
      camera.beginGuidedShot(entry);
    }
  }

  Future<void> details(CatalogEntry item) async {
    final shot = await referenceDetails(item);
    if (mounted && shot != null) camera.beginGuidedShot(shot);
  }

  Future<CatalogEntry?> referenceDetails(
    CatalogEntry item, {
    bool syncSelection = true,
  }) => showModalBottomSheet<CatalogEntry>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * .85,
      child: ReferenceDetails(
        camera: camera,
        initial: item,
        syncSelection: syncSelection,
      ),
    ),
  );
  Future<void> showGuidedReference(CatalogEntry entry) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .85,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                ListTile(
                  title: Text(entry.title),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Done'),
                  ),
                ),
                Expanded(child: Image.asset(entry.asset, fit: BoxFit.contain)),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    camera.catalog.lightDescription(entry),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> compareGuidedPhoto(GuidedShotAttempt attempt) async {
    if (camera.busy || camera.reviewLoading || camera.selected == null) return;
    final photo = camera.selected!;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => GuidedShotComparison(
        attempt: attempt,
        photoPath: photo.path,
        canLeaveReview: camera.original?.unsaved != true,
      ),
    );
    if (!mounted || result == null || camera.original?.unsaved == true) return;
    if (result != 'retry' && result != 'done') return;
    if (!await leaveReviewEdits()) return;
    if (!mounted) return;
    if (result == 'done' && camera.guidedShot?.entry.key == attempt.entry.key) {
      camera.endGuidedShot();
    }
    await camera.returnToCamera();
    if (result == 'retry' && mounted) camera.retryGuidedShot(attempt);
  }

  Future<void> recentPhotos() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * .65,
      child: Column(
        children: [
          const ListTile(
            title: Text('Recent photos'),
            subtitle: Text(
              'Up to 25 saved originals. Gallery copies stay in Photos.',
            ),
          ),
          Expanded(
            child: GridView.count(
              crossAxisCount: 3,
              children: camera.history
                  .map(
                    (photo) => InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        camera.openHistory(photo);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              File(photo.path),
                              cacheWidth: 320,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.broken_image),
                            ),
                            if (photo.unsaved)
                              const Align(
                                alignment: Alignment.bottomCenter,
                                child: Text('Save needed'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );

  Future<void> editWatermarkProfile() async {
    var publicId = camera.watermarkPublicId;
    String? error;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Offline watermark profile'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Stored on this device. Dali does not require an account, upload photos, or contact a verification server.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('watermarkPublicId'),
                initialValue: publicId,
                enabled: !saving,
                maxLength: 40,
                onChanged: (value) => publicId = value,
                decoration: const InputDecoration(
                  labelText: 'Public watermark ID',
                  hintText: 'Example: GLICX-PHOTO',
                  helperText:
                      'Optional. Public IDs are not globally reserved or identity-verified yet.',
                ),
              ),
              const SizedBox(height: 8),
              const Text('Generated owner ID'),
              SelectableText(camera.watermarkOwnerId),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: camera.watermarkOwnerId),
                  );
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(content: Text('Owner ID copied')),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy owner ID'),
              ),
              TextButton.icon(
                key: const Key('copyWatermarkRecoveryCode'),
                onPressed: saving
                    ? null
                    : () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: camera.createWatermarkRecoveryCode(),
                          ),
                        );
                        if (dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text('Identity recovery code copied'),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.key_outlined),
                label: const Text('Copy recovery code'),
              ),
              TextButton.icon(
                key: const Key('restoreWatermarkProfile'),
                onPressed: saving
                    ? null
                    : () async {
                        var recoveryCode = '';
                        String? restoreError;
                        var restoring = false;
                        final restored = await showDialog<bool>(
                          context: dialogContext,
                          builder: (restoreContext) => StatefulBuilder(
                            builder: (restoreContext, setRestoreState) => AlertDialog(
                              title: const Text('Restore identity'),
                              scrollable: true,
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Paste a Dali identity recovery code. This replaces the current Owner ID and Public ID.',
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'On a different device or after reinstalling, Android creates a new protected signing key. The Owner ID is restored, but the signing-key fingerprint changes.',
                                  ),
                                  const SizedBox(height: 16),
                                  TextField(
                                    key: const Key('watermarkRecoveryCode'),
                                    enabled: !restoring,
                                    minLines: 3,
                                    maxLines: 6,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    onChanged: (value) => recoveryCode = value,
                                    decoration: InputDecoration(
                                      labelText: 'Recovery code',
                                      errorText: restoreError,
                                    ),
                                  ),
                                ],
                              ),
                              actions: [
                                TextButton(
                                  onPressed: restoring
                                      ? null
                                      : () => Navigator.pop(
                                          restoreContext,
                                          false,
                                        ),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  key: const Key(
                                    'confirmRestoreWatermarkProfile',
                                  ),
                                  onPressed: restoring
                                      ? null
                                      : () async {
                                          setRestoreState(() {
                                            restoring = true;
                                            restoreError = null;
                                          });
                                          final result = await camera
                                              .restoreWatermarkProfile(
                                                recoveryCode,
                                              );
                                          if (!restoreContext.mounted) {
                                            return;
                                          }
                                          if (result == null) {
                                            Navigator.pop(restoreContext, true);
                                          } else {
                                            setRestoreState(() {
                                              restoring = false;
                                              restoreError = result;
                                            });
                                          }
                                        },
                                  child: const Text('Restore'),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (restored == true &&
                            dialogContext.mounted &&
                            mounted) {
                          Navigator.pop(dialogContext);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Offline identity restored'),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.settings_backup_restore),
                label: const Text('Restore from recovery code'),
              ),
              const Divider(),
              TextButton.icon(
                key: const Key('resetWatermarkProfile'),
                onPressed: saving
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: dialogContext,
                          builder: (confirmationContext) => AlertDialog(
                            title: const Text('Create a new identity?'),
                            content: const Text(
                              'This replaces the owner ID and clears the public watermark ID. Existing photos keep their old IDs and will no longer appear as yours on this device.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(confirmationContext, false),
                                child: const Text('Keep current identity'),
                              ),
                              FilledButton(
                                key: const Key('confirmResetWatermarkProfile'),
                                onPressed: () =>
                                    Navigator.pop(confirmationContext, true),
                                child: const Text('Create new identity'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        final reset = await camera.resetWatermarkProfile();
                        if (!dialogContext.mounted) return;
                        if (reset) Navigator.pop(dialogContext);
                      },
                icon: const Icon(Icons.restart_alt),
                label: const Text('Create new identity'),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(dialogContext).colorScheme.error,
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('saveWatermarkProfile'),
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      final result = await camera.setWatermarkPublicId(
                        publicId,
                      );
                      if (!dialogContext.mounted) return;
                      if (result == null) {
                        Navigator.pop(dialogContext);
                      } else {
                        setDialogState(() {
                          saving = false;
                          error = result;
                        });
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> showWatermarkFeatures() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AnimatedBuilder(
        animation: camera.watermarkEntitlement,
        builder: (dialogContext, _) {
          final entitlement = camera.watermarkEntitlement;
          final unlocked = entitlement.unlocked;
          final busy = entitlement.loading || entitlement.enabling;
          return AlertDialog(
            title: Row(
              children: [
                Icon(unlocked ? Icons.lock_open : Icons.lock_outline),
                const SizedBox(width: 12),
                const Expanded(child: Text('Watermark features')),
              ],
            ),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unlocked
                      ? 'Hidden watermark tools and your offline photographer profile are available.'
                      : 'Enable free hidden watermark tools and your offline photographer profile. Choose which marks to add in Photos settings.',
                ),
                const SizedBox(height: 16),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.fingerprint),
                  title: Text('Pixel and metadata watermarks'),
                  subtitle: Text(
                    'Pixels adds an invisible signal to the image. Metadata adds an identifier to EXIF. Both combines them. Off adds neither.',
                  ),
                ),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.badge_outlined),
                  title: Text('Your photographer identity'),
                  subtitle: Text(
                    'Set a public ID and preserve an offline recovery code.',
                  ),
                ),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.cloud_off_outlined),
                  title: Text('Private and offline'),
                  subtitle: Text(
                    'Photos and watermark settings stay on your device. No account or payment is required.',
                  ),
                ),
                if (entitlement.loading) const LinearProgressIndicator(),
                if (entitlement.message case final message?) ...[
                  const SizedBox(height: 12),
                  Text(message),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(unlocked ? 'Done' : 'Not now'),
              ),
              if (!unlocked)
                FilledButton.icon(
                  key: const Key('enableWatermarkFeatures'),
                  onPressed: busy ? null : camera.enableWatermarkFeatures,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(entitlement.enabling ? 'Enabling…' : 'Enable'),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> settings({bool reviewPhotoOutput = false}) async {
    camera.cancelSequence();
    await camera.refreshPhotoLocation();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => AnimatedBuilder(
        animation: camera,
        builder: (ctx, _) {
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .85,
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    'Settings',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Done'),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        const CheckForUpdatesTile(),
                        const Divider(),
                        ShutterSettings(camera: camera),
                        CaptureStyleControls(camera: camera),
                        PhotoEffectControls(camera: camera),
                        FocusExposureSettings(
                          camera: camera,
                          onManual: () async {
                            await camera.enterManual();
                            if (ctx.mounted && camera.manualWorkspace) {
                              manualToolsVisible = false;
                              Navigator.pop(ctx);
                              refresh();
                            }
                          },
                        ),
                        ExpansionTile(
                          key: const Key('photoSettingsGroup'),
                          title: const Text('Photos'),
                          initiallyExpanded: reviewPhotoOutput,
                          children: [
                            if (camera.photoOutputReviewPending)
                              const ListTile(
                                title: Text('Review your photo settings'),
                                subtitle: Text(
                                  'Your existing settings have been kept. Choose what to include in future photos.',
                                ),
                              ),
                            SwitchListTile(
                              key: const Key('visibleWatermarkSetting'),
                              secondary: const Icon(Icons.image_outlined),
                              title: const Text('Visible Dali watermark'),
                              subtitle: const Text(
                                'Adds the Dali Cam signature to new photos.',
                              ),
                              value: camera.watermark,
                              onChanged: camera.busy
                                  ? null
                                  : camera.setVisibleWatermark,
                            ),
                            ListTile(
                              key: const Key('watermarkProfile'),
                              leading: Icon(
                                camera.watermarkUnlocked
                                    ? Icons.badge_outlined
                                    : Icons.lock_outline,
                              ),
                              title: const Text('Offline watermark profile'),
                              subtitle: Text(
                                camera.watermarkUnlocked
                                    ? camera.watermarkProfileDescription
                                    : 'Enable watermark features',
                              ),
                              trailing: Icon(
                                camera.watermarkUnlocked
                                    ? Icons.chevron_right
                                    : Icons.workspace_premium_outlined,
                              ),
                              onTap: camera.busy
                                  ? null
                                  : camera.watermarkUnlocked
                                  ? editWatermarkProfile
                                  : showWatermarkFeatures,
                            ),
                            ListTile(
                              key: const Key('hiddenWatermarkSetting'),
                              leading: const Icon(Icons.fingerprint),
                              title: const Text('Hidden Dali watermark'),
                              subtitle: Text(
                                camera.watermarkUnlocked
                                    ? 'Pixels embeds an invisible signal in the image. Metadata adds an EXIF identifier. Both adds both marks. Off adds neither.'
                                    : 'Enable free watermark features to create hidden watermarks. Detection remains available.',
                              ),
                              onTap: camera.watermarkUnlocked
                                  ? null
                                  : showWatermarkFeatures,
                              trailing: camera.watermarkUnlocked
                                  ? DropdownButton<String>(
                                      key: const Key('hiddenWatermarkMode'),
                                      value: camera.hiddenWatermarkMode,
                                      onChanged: camera.busy
                                          ? null
                                          : (value) {
                                              if (value != null) {
                                                camera.setHiddenWatermarkMode(
                                                  value,
                                                );
                                              }
                                            },
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'both',
                                          child: Text('Both'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'pixels',
                                          child: Text('Pixels'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'metadata',
                                          child: Text('Metadata'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'off',
                                          child: Text('Off'),
                                        ),
                                      ],
                                    )
                                  : const Icon(Icons.lock_outline),
                            ),
                            SwitchListTile(
                              key: const Key('photoLocationToggle'),
                              secondary: const Icon(Icons.location_on_outlined),
                              title: const Text('Save photo location'),
                              subtitle: Text(camera.photoLocationDescription),
                              value: camera.photoLocationEnabled,
                              onChanged:
                                  camera.busy || camera.photoLocationUpdating
                                  ? null
                                  : camera.setPhotoLocationEnabled,
                            ),
                            if (camera.photoLocationEnabled &&
                                camera.photoLocationStatus ==
                                    'permissionDenied')
                              TextButton(
                                onPressed: camera.host.openSettings,
                                child: const Text('Open location permissions'),
                              ),
                            SwitchListTile(
                              key: const Key('captureDebugToggle'),
                              secondary: const Icon(Icons.bug_report_outlined),
                              title: const Text(
                                'Save capture debug information',
                              ),
                              subtitle: const Text(
                                'Stores guidance and effect settings in photo metadata for troubleshooting. Nothing is uploaded.',
                              ),
                              value: camera.saveCaptureDebug,
                              onChanged: camera.busy
                                  ? null
                                  : camera.setSaveCaptureDebug,
                            ),
                            if (camera.photoOutputReviewPending)
                              TextButton(
                                onPressed:
                                    camera.acknowledgePhotoOutputSettings,
                                child: const Text(
                                  'Done reviewing photo settings',
                                ),
                              ),
                          ],
                        ),
                        ExpansionTile(
                          key: const Key('coachSettingsGroup'),
                          title: const Text('Coach'),
                          children: [
                            SwitchListTile(
                              key: const Key('compactCoachSetting'),
                              title: const Text('Compact Coach preview'),
                              subtitle: const Text(
                                'Try one short live framing cue in Portrait and Person + Scene. Switch off to use the current Guide view.',
                              ),
                              value: camera.compactCoachEnabled,
                              onChanged: camera.busy
                                  ? null
                                  : camera.setCompactCoachEnabled,
                            ),
                          ],
                        ),
                        ExpansionTile(
                          key: const Key('aboutSettingsGroup'),
                          title: const Text('About'),
                          children: [
                            const AboutSettingsContent(),
                            ExpansionTile(
                              title: const Text('Diagnostics'),
                              children: [
                                SwitchListTile(
                                  title: const Text('Debug overlay'),
                                  value: camera.debug,
                                  onChanged: (value) {
                                    camera.debug = value;
                                    refresh();
                                  },
                                ),
                                TextButton(
                                  onPressed: () => Clipboard.setData(
                                    ClipboardData(text: jsonEncode(camera.log)),
                                  ),
                                  child: const Text('Copy diagnostic log'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        ExpansionTile(
                          key: const Key('helpSettingsGroup'),
                          title: const Text('Help'),
                          children: [
                            HelpSettingsContent(
                              onTutorial: () async {
                                Navigator.pop(ctx);
                                await Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    fullscreenDialog: true,
                                    builder: (_) => const CameraTutorial(),
                                  ),
                                );
                              },
                              onHelp: () async {
                                Navigator.pop(ctx);
                                await help();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> help() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Dali Camera Help'),
      content: const SingleChildScrollView(
        child: Text(
          'Take a photo\nChoose Auto, Portrait, Landscape, Food, or another Situation at the top. Each Situation coordinates coaching, effects, focus, and capture behavior. Open Situation to see what was applied; Use mode defaults clears overrides and applies the full recipe. Action favors a shorter automatic exposure in good light and returns to standard Auto in low light or on unsupported cameras. Tap Coach to turn framing cues on or off. Open Ideas to browse reference photos. In the classic layout, open Guide and tap Example photos. Tap a thumbnail for the full photo. You can browse with coaching off. Choose Try this shot on a guided example to follow its camera and posing steps. Use Next or Skip, and take a photo whenever ready. In review, Compare with reference offers Try again and Done. Pinch the preview or use − and + to zoom. Tap the shutter for one photo, or hold it for a paced burst.\n\nManual controls\nTap M to open Focus, Blur, and Exposure. Focus lets you choose a point in the preview and overrides mode focus until Use mode defaults is selected. Blur softens the background around the subject. Exposure adjusts EV while shutter speed and ISO remain automatic. Reset Auto clears the manual adjustments.\n\nFilters and Beautifier\nWith the compact Coach preview enabled, open Style for Filters and Beautifier, choose Off, Auto or Presets, or open Detailed adjustments. In the regular Guide view, use the individual quick buttons beside the preview. Auto follows the active Situation. A Custom or Off choice overrides the mode until you select Use mode defaults. Enabled effects and any selected visible signature are applied before the photo is saved.\n\nPhotos and review\nThe lower-left tile shows your latest photo. Before the first photo, its placeholder opens the photo library. In review, use Share, Favorite, Info, Delete, or Edit. Double-tap the photo to enter full screen, and double-tap again to restore the controls. Pinch to zoom, and swipe at normal zoom to browse. Photo options provides the library, thumbnails, and photo import. Before, After, and Split help compare edits.\n\nSettings\nThe top-right gear contains shutter controls, Filters, Beautifier, Focus and Exposure, Photos, About, and Help. Use Photos to choose the visible signature, hidden watermarks, photo location and capture debug metadata. New installations start with all four off. Watermark tools are free. Changes apply to future captures. New installs use compact Coach. Switch layouts under Settings > Coach. In the compact layout, tap Coach to turn cues off and use Ideas to browse examples. The tutorial is under Help.\n\nPrivacy\nYour photos and camera analysis stay on your phone. On Android, Google ML Kit collects technical diagnostics, feature usage, and device or installation identifiers. Read the privacy policy under Settings > About for details.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}

IconData directionIcon(String direction) => switch (direction) {
  'left' => Icons.arrow_back,
  'right' => Icons.arrow_forward,
  'up' => Icons.arrow_upward,
  'down' => Icons.arrow_downward,
  'closer' => Icons.zoom_in,
  'farther' => Icons.zoom_out,
  'rotateLeft' => Icons.rotate_left,
  _ => Icons.rotate_right,
};
