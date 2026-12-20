import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:flutter/foundation.dart';

import 'watermark_identity.dart';
import 'photo_storage.dart';
import 'watermark_entitlement.dart';
import 'compact_coach.dart';
import 'guided_shot.dart';

class CameraController extends ChangeNotifier implements CameraEvents {
  CameraController({
    CameraHostApi? host,
    bool register = true,
    WatermarkEntitlement? watermarkEntitlement,
  }) : host = host ?? CameraHostApi(),
       watermarkEntitlement =
           watermarkEntitlement ??
           (host == null
               ? LocalWatermarkEntitlement()
               : FixedWatermarkEntitlement(unlocked: false)),
       _ownsWatermarkEntitlement = watermarkEntitlement == null {
    livePreviewEnabled = register;
    if (register) CameraEvents.setUp(this);
    this.watermarkEntitlement.addListener(_watermarkEntitlementChanged);
    guidance = CatalogSession(null, catalog);
  }
  final CameraHostApi host;
  final WatermarkEntitlement watermarkEntitlement;
  final bool _ownsWatermarkEntitlement;
  bool _disposed = false;
  late final bool livePreviewEnabled;
  final catalog = SharedCatalog();
  final engine = CoachingEngine();
  late CatalogSession guidance;
  CameraSnapshot? snapshot;
  PhotoHandle? original;
  PhotoHandle? selected;
  bool busy = false;
  String? capturePreviewPath;
  String capturePreviewStatus = '';
  Timer? _capturePreviewTimer;

  bool takingPhoto = false;
  int capturedPhotoSequence = 0;
  String? _pendingCaptureRecipe;
  String? _pendingCaptureId;
  bool reviewing = false;
  bool _returningToCamera = false;
  bool starting = false;
  bool foreground = true;
  bool front = false;
  PhotographicSituation shootingMode = PhotographicSituation.auto;
  final situationClassifier = SituationClassifier();
  final subjectMotionTracker = SubjectMotionTracker();
  final landscapeInstruments = LandscapeInstrumentState();
  final landscapeCreativeCoach = LandscapeCreativeCoach();
  PhotographicSituation get activeSituation =>
      shootingMode == PhotographicSituation.auto
      ? situationClassifier.recommendation
      : shootingMode;
  ShootingModeRecipe get activeShootingRecipe =>
      shootingModeRecipe(activeSituation);
  bool _modeDefaultsApplied = false;
  bool get modeDefaultsApplied => _modeDefaultsApplied;
  ShootingSettingSource filterSource = ShootingSettingSource.modeDefault;
  ShootingSettingSource beautifierSource = ShootingSettingSource.userOverride;
  ShootingSettingSource depthSource = ShootingSettingSource.modeDefault;
  ShootingSettingSource focusSource = ShootingSettingSource.modeDefault;
  ShootingModeResult? nativeShootingModeResult;
  String? nativeShootingModeError;
  int _shootingModeRequestGeneration = 0;
  String? _nativeShootingModeRequestKey;

  String get shootingModeLabel => shootingMode == PhotographicSituation.auto
      ? 'Auto: ${activeSituation.title}'
      : activeSituation.title;

  String get effectiveFilterSummary {
    if (!filterEnabled) return 'Filter off';
    if (filterMode == 'auto') {
      return '${activeShootingRecipe.filterTitle} filter';
    }
    if (customFilter == 'custom') return 'Custom filter';
    final data = catalog.data['filters'][customFilter];
    return '${data?['title'] ?? customFilter} filter';
  }

  String get effectiveBeautifierSummary {
    if (!beautifierEnabled || captureTreatment == 'original') {
      return 'Beauty off';
    }
    final settings = captureTreatments[captureTreatment];
    return '${settings?['preset'] ?? 'Custom'} beauty';
  }

  String get effectiveFocusSummary {
    if (focusSource == ShootingSettingSource.userOverride) {
      return 'Focus override';
    }
    if (!_modeDefaultsApplied) return 'Focus unchanged';
    final result = nativeShootingModeResult;
    if (result == null) return 'Applying focus';
    if (result.appliedFocusStrategy ==
        activeShootingRecipe.focusStrategy.name) {
      return activeShootingRecipe.focusStrategy.summary;
    }
    return 'Standard focus';
  }

  String get effectiveCapturePrioritySummary {
    if (!_modeDefaultsApplied) return 'Camera unchanged';
    final applied = nativeShootingModeResult?.appliedCapturePriority;
    return switch (applied) {
      'motion' => 'Motion-priority auto exposure',
      'portrait' => 'Portrait-quality capture',
      'detail' => 'Detail-quality capture',
      'standard' => 'Standard auto exposure',
      _ => 'Applying camera settings',
    };
  }

  String get effectiveShootingModeSummary => [
    isCoachingActive ? activeShootingRecipe.coachingSummary : 'Coaching off',
    effectiveFilterSummary,
    effectiveBeautifierSummary,
    effectiveDepth > 0 ? 'Blur $effectiveDepth' : 'Blur off',
    if (_modeDefaultsApplied) effectiveFocusSummary,
    if (_modeDefaultsApplied) effectiveCapturePrioritySummary,
  ].join(' · ');
  // Compatibility for existing capture tests and stored filter selection.
  bool get landscape => activeSituation == PhotographicSituation.landscape;
  set landscape(bool value) => setSituation(
    value ? PhotographicSituation.landscape : PhotographicSituation.portrait,
  );
  bool get food => activeSituation == PhotographicSituation.food;
  set food(bool value) => setSituation(
    value ? PhotographicSituation.food : PhotographicSituation.portrait,
  );
  String get catalogKind => activeSituation.catalogKind ?? 'pose';
  String guidanceDetail = '';
  SituationGuidance? contextualGuidance;
  void setSituation(PhotographicSituation value) {
    if (shootingMode == value) return;
    shootingMode = value;
    nativeShootingModeResult = null;
    nativeShootingModeError = null;
    _nativeShootingModeRequestKey = null;
    subjectMotionTracker.reset();
    landscapeInstruments.reset();
    landscapeCreativeCoach.reset();
    choose(null);
    _refreshAppliedModeDefaults();
    if (lastFrame != null) analysis(jsonEncode(lastFrame));
  }

  int timerSeconds = 0;
  int countdown = 0;
  int _sequence = 0;
  bool bursting = false;
  int burstCount = 0;
  String longPress = 'burst';
  bool shutterSound = true;
  String voicePhrase = '';
  String _filter = 'off';
  String customFilter = 'natural';
  String filterMode = 'auto';
  String get filter => _filter;
  bool get filterEnabled => filter != 'off';
  set filter(String value) {
    _filter = value;
    if (value == 'auto') {
      filterMode = 'auto';
    } else if (value != 'off') {
      filterMode = 'custom';
      customFilter = value;
    }
  }

  void useFilterMode(String mode) {
    filterSource = mode == 'auto'
        ? ShootingSettingSource.modeDefault
        : ShootingSettingSource.userOverride;
    filter = mode == 'custom' ? customFilter : mode;
  }

  void configureFilterMode(String mode) {
    if (mode != 'auto' && mode != 'custom') return;
    filterSource = mode == 'auto'
        ? ShootingSettingSource.modeDefault
        : ShootingSettingSource.userOverride;
    filterMode = mode;
    if (filterEnabled) useFilterMode(mode);
  }

  void setCustomFilter(String value) {
    filterSource = ShootingSettingSource.userOverride;
    customFilter = value;
    filterMode = 'custom';
    if (filterEnabled) filter = value;
  }

  void toggleFilter() {
    if (filterEnabled) {
      filterSource = ShootingSettingSource.userOverride;
      filter = 'off';
    } else {
      useFilterMode(filterMode);
    }
    persistSettings();
  }

  Future<void> selectFilterAuto() async {
    filterSource = ShootingSettingSource.modeDefault;
    filterMode = 'auto';
    filter = 'auto';
    await persistSettings();
  }

  Future<void> selectFilterPreset(String preset) async {
    final filters = catalog.data['filters'] as Map;
    if (!filters.containsKey(preset)) return;
    filterSource = ShootingSettingSource.userOverride;
    customFilter = preset;
    filterMode = 'custom';
    filter = preset;
    await persistSettings();
  }

  Future<void> selectFilterCustom() async {
    filterSource = ShootingSettingSource.userOverride;
    if (customFilter != 'custom' || customStyle.isEmpty) {
      final seed = configuredStyle;
      customStyle = {
        for (final field in PhotoStyle.fields) field: seed.value(field),
      };
    }
    customFilter = 'custom';
    filterMode = 'custom';
    filter = 'custom';
    await persistSettings();
  }

  Future<void> selectFilterOff() async {
    filterSource = ShootingSettingSource.userOverride;
    filter = 'off';
    await persistSettings();
  }

  Map<String, int> customStyle = {};
  bool watermark = false;
  bool photoOutputReviewPending = false;

  Future<void> setVisibleWatermark(bool enabled) async {
    if (busy) return;
    watermark = enabled;
    await persistSettings();
  }

  Future<void> acknowledgePhotoOutputSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (await prefs.setBool('photoOutputReviewPending', false)) {
      photoOutputReviewPending = false;
      notifyListeners();
    }
  }

  String hiddenWatermarkMode = 'off';
  String watermarkOwnerId = _randomWatermarkToken(12);
  String watermarkPublicId = '';
  bool saveCaptureDebug = false;
  bool guidanceOverlayVisible = false;
  bool guidanceDetailsVisible = false;
  bool compactCoachEnabled = false;
  bool compactCoachActive = true;
  final compactCoach = CompactCoach();
  Timer? _compactCoachExpiry;
  String? _lastCompactFrameId;

  bool get guidanceShown =>
      compactCoachEnabled ? compactCoachActive : guidanceOverlayVisible;
  bool get compactCoachMode =>
      compactCoachEnabled && activeSituation.supportsPoseGuidance;
  GuidedShotSession? guidedShot;
  final Map<String, GuidedShotAttempt> _guidedAttempts = {};
  bool get guidedShotActive => guidedShot != null;
  GuidedShotAttempt? get guidedCaptureForReview =>
      reviewing && !reviewingLibrary && !reviewingImport
      ? _guidedAttempts[_historyReviewId ?? original?.id]
      : null;
  Advice? get _guidedFrameEvidence =>
      guidedShotActive &&
          isCoachingActive &&
          canCapture &&
          analysisNotice == null
      ? compactCoach.visible
      : null;
  Advice? get guidedLiveCue {
    final evidence = _guidedFrameEvidence;
    final session = guidedShot;
    // Save reference-specific proportion adjustments for the framing step.
    // Earlier creative setup and posing steps remain available.
    if (evidence?.type == 'reference_framing' &&
        session != null &&
        session.index < session.steps.length - 1) {
      return null;
    }
    return evidence?.tone == AdviceTone.ready ? null : evidence;
  }

  void beginGuidedShot(CatalogEntry entry) {
    if (!GuidedShotSession.supports(entry) ||
        busy ||
        reviewing ||
        !foreground ||
        original?.unsaved == true) {
      return;
    }
    cancelSequence();
    _resetCompactCoach();
    guidedShot = GuidedShotSession(entry, catalog);
    notifyListeners();
  }

  void advanceGuidedShot({bool skipped = false}) {
    if (!canCapture ||
        guidedShot == null ||
        (!skipped && guidedLiveCue != null)) {
      return;
    }
    guidedShot!.advance(skipped: skipped);
    _resetCompactCoach();
    notifyListeners();
  }

  void endGuidedShot() {
    if (guidedShot == null) return;
    guidedShot = null;
    _resetCompactCoach();
    engine.reset();
    subjectMotionTracker.reset();
    landscapeInstruments.reset();
    landscapeCreativeCoach.reset();
    contextualGuidance = null;
    lastFrame = null;
    advice =
        guidance.advice ??
        const Advice(
          type: 'waiting',
          recipient: 'Camera',
          instruction: 'Frame your scene.',
          tone: AdviceTone.waiting,
        );
    notifyListeners();
  }

  void retryGuidedShot(GuidedShotAttempt attempt) {
    if (guidedShot?.entry.key != attempt.entry.key) {
      beginGuidedShot(attempt.entry);
    }
    guidedShot?.restoreAttempt(attempt);
    _resetCompactCoach();
    notifyListeners();
  }

  bool get isCoachingActive =>
      coachingEnabled && (!compactCoachEnabled || compactCoachActive);
  Advice? get compactCue =>
      !guidedShotActive &&
          compactCoachMode &&
          compactCoachActive &&
          coachingEnabled &&
          canCapture &&
          cameraError == null &&
          analysisNotice == null
      ? compactCoach.visible
      : null;

  Future<void> setCompactCoachEnabled(bool enabled) async {
    compactCoachEnabled = enabled;
    guidanceDetailsVisible = false;
    _resetCompactCoach();
    if (enabled && compactCoachActive && !coachingEnabled) {
      setCoachingEnabled(true);
    }
    await persistSettings();
  }

  Future<void> toggleCompactCoach() async {
    compactCoachActive = !compactCoachActive;
    guidanceDetailsVisible = false;
    _resetCompactCoach();
    if (compactCoachActive && !coachingEnabled) setCoachingEnabled(true);
    await persistSettings();
  }

  void _resetCompactCoach() {
    _compactCoachExpiry?.cancel();
    _lastCompactFrameId = null;
    compactCoach.reset();
  }

  void _updateCompactCoach(NativeFrame packet, List<PhotoIssue> issues) {
    final session = guidedShot;
    final enabled = session != null
        ? isCoachingActive
        : compactCoachMode && compactCoachActive;
    if (!enabled || !canCapture) {
      _resetCompactCoach();
      return;
    }
    final now = DateTime.now();
    final frame = packet.frame;
    final age = now.difference(frame.timestamp);
    if (age > CompactCoach.frameTimeout ||
        age < const Duration(milliseconds: -500)) {
      _resetCompactCoach();
      return;
    }
    if (_lastCompactFrameId == frame.frameId) return;
    _lastCompactFrameId = frame.frameId;
    final Advice candidate;
    if (session?.entry.kind == 'landscape') {
      final horizon = frame.horizon.value;
      if (!frame.horizon.isUsable ||
          horizon == null ||
          (frame.horizon.confidence ?? 0) <= .55 ||
          !horizon.angleDegrees.isFinite) {
        _resetCompactCoach();
        return;
      }
      candidate = horizon.angleDegrees.abs() > 3
          ? Advice(
              type: 'horizon_tilted',
              recipient: 'Photographer',
              instruction: horizon.angleDegrees > 0
                  ? 'Tilt left'
                  : 'Tilt right',
              tone: AdviceTone.warning,
            )
          : const Advice(
              type: 'horizon_ready',
              recipient: 'Camera',
              instruction: 'Horizon looks level',
              tone: AdviceTone.ready,
            );
    } else {
      final person = packet.measurements.personBox;
      if (!frame.people.isUsable ||
          person == null ||
          person.confidence <= .45) {
        _resetCompactCoach();
        return;
      }
      final issue = issues.where((issue) => issue.confidence > .45).firstOrNull;
      final fallback = session == null ? guidance.advice : null;
      if (issue == null &&
          fallback == null &&
          (!frame.faces.isUsable ||
              (packet.measurements.faceBox?.confidence ?? 0) <= .45 ||
              person.confidence < .65)) {
        _resetCompactCoach();
        return;
      }
      if (issue != null) {
        candidate = CompactCoach.fromIssue(issue, mirrored: frame.mirrored);
      } else if (session != null) {
        final reliablePeople = frame.people.value!
            .where((box) => box.confidence > .45)
            .length;
        // A close match is meaningful only for a reliable single-person
        // detection in the same portrait orientation as the pilot reference.
        if (packet.aspectRatio >= 1 ||
            person.confidence < .75 ||
            reliablePeople != 1) {
          _resetCompactCoach();
          return;
        }
        candidate = session.portraitFraming(
          person.rect,
          mirrored: frame.mirrored,
        );
      } else {
        candidate =
            fallback ??
            const Advice(
              type: 'ready',
              recipient: 'Camera',
              instruction: 'Framing looks good',
              tone: AdviceTone.ready,
            );
      }
    }
    final context =
        '${packet.configurationId}:${frame.displayRotationDegrees}:${frame.lensFacing}:${activeSituation.name}:${session?.entry.key ?? guidance.entry?.id}:${session?.index ?? guidance.index}';
    compactCoach.update(candidate, context, now);
    _compactCoachExpiry?.cancel();
    _compactCoachExpiry = Timer(CompactCoach.frameTimeout - age, () {
      _resetCompactCoach();
      notifyListeners();
    });
  }

  Future<void> setSaveCaptureDebug(bool enabled) async {
    if (busy) return;
    saveCaptureDebug = enabled;
    await persistSettings();
  }

  bool get watermarkUnlocked => watermarkEntitlement.unlocked;
  bool get metadataHiddenWatermarkEnabled =>
      watermarkUnlocked &&
      (hiddenWatermarkMode == 'both' || hiddenWatermarkMode == 'metadata');
  bool get pixelHiddenWatermarkEnabled =>
      watermarkUnlocked &&
      (hiddenWatermarkMode == 'both' || hiddenWatermarkMode == 'pixels');

  void _watermarkEntitlementChanged() => notifyListeners();

  Future<void> enableWatermarkFeatures() => watermarkEntitlement.enable();

  Future<void> setHiddenWatermarkMode(String mode) async {
    if (busy) return;
    if (!watermarkUnlocked) {
      message = 'Enable watermark features first.';
      notifyListeners();
      return;
    }
    if (!['both', 'pixels', 'metadata', 'off'].contains(mode)) return;
    hiddenWatermarkMode = mode;
    await persistSettings();
  }

  static String _randomWatermarkToken(int length) {
    final random = math.Random.secure();
    final bytes = List<int>.generate(length, (index) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String get watermarkProfileDescription {
    final publicId = watermarkPublicId.isEmpty
        ? 'No public ID'
        : watermarkPublicId;
    final shortOwner = watermarkOwnerId.length > 8
        ? watermarkOwnerId.substring(0, 8)
        : watermarkOwnerId;
    return '$publicId · owner $shortOwner… · on-device only';
  }

  Future<String?> setWatermarkPublicId(String value) async {
    if (busy) return 'Wait for the current camera operation to finish.';
    if (!watermarkUnlocked) return 'Enable watermark features first.';
    final normalized = value.trim();
    if (normalized.isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{2,39}$').hasMatch(normalized)) {
      return 'Use 3–40 letters, numbers, periods, underscores, or hyphens.';
    }
    watermarkPublicId = normalized;
    await persistSettings();
    return null;
  }

  Future<bool> resetWatermarkProfile() async {
    if (busy || !watermarkUnlocked) return false;
    watermarkOwnerId = _randomWatermarkToken(12);
    watermarkPublicId = '';
    await persistSettings();
    return true;
  }

  String createWatermarkRecoveryCode() => createDaliIdentityRecovery(
    ownerId: watermarkOwnerId,
    publicId: watermarkPublicId,
  );

  Future<String?> restoreWatermarkProfile(String recoveryCode) async {
    if (busy) return 'Wait for the current camera operation to finish.';
    if (!watermarkUnlocked) return 'Enable watermark features first.';
    final recovery = parseDaliIdentityRecovery(recoveryCode);
    if (recovery == null) {
      return 'This recovery code is invalid, incomplete, or damaged.';
    }
    watermarkOwnerId = recovery.ownerId;
    watermarkPublicId = recovery.publicId;
    await persistSettings();
    return null;
  }

  String _newHiddenWatermark() {
    return createDali2Watermark(
      ownerId: watermarkOwnerId,
      photoId: _randomWatermarkToken(12),
      publicId: watermarkPublicId,
    );
  }

  String? _captureDebugMetadata(
    String? watermarkIdentity, {
    Advice? compactAdvice,
  }) {
    final hiddenMark = metadataHiddenWatermarkEnabled
        ? watermarkIdentity
        : null;
    final pixelPayload = pixelHiddenWatermarkEnabled ? watermarkIdentity : null;
    if (!saveCaptureDebug) {
      return hiddenMark == null && !pixelHiddenWatermarkEnabled
          ? null
          : jsonEncode({
              'hiddenWatermark': ?hiddenMark,
              'hiddenWatermarkPixels': pixelHiddenWatermarkEnabled,
              'pixelWatermarkPayload': ?pixelPayload,
            });
    }
    final effectiveCoachingEnabled = isCoachingActive;
    final compactPresentation = compactCoachMode || guidedShotActive;
    final currentAdvice = compactPresentation
        ? compactAdvice
        : contextualGuidance?.advice ?? advice;
    final visible =
        (guidedShotActive || effectiveCoachingEnabled) &&
        (compactPresentation ? compactAdvice != null : guidanceShown) &&
        countdown == 0 &&
        !bursting;
    return jsonEncode({
      'schema': 'dali.capture-debug.v1',
      'hiddenWatermark': ?hiddenMark,
      'hiddenWatermarkPixels': pixelHiddenWatermarkEnabled,
      'pixelWatermarkPayload': ?pixelPayload,
      'shutterRequestedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'shootingMode': shootingMode.name,
      'resolvedSituation': activeSituation.name,
      'frontCamera': front,
      'zoom': snapshot?.currentZoom,
      'coachingEnabled': effectiveCoachingEnabled,
      'guidanceVisible': visible,
      'guidanceDetailsVisible':
          visible && !guidedShotActive && guidanceDetailsVisible,
      'instructionShown': visible ? currentAdvice?.instruction : null,
      'computedInstruction': effectiveCoachingEnabled
          ? currentAdvice?.instruction
          : null,
      'instructionType': effectiveCoachingEnabled ? currentAdvice?.type : null,
      'recipient': effectiveCoachingEnabled ? currentAdvice?.recipient : null,
      'tone': effectiveCoachingEnabled ? currentAdvice?.tone.name : null,
      'detail': effectiveCoachingEnabled && !compactPresentation
          ? contextualGuidance?.detail ?? guidanceDetail
          : null,
      if (guidedShot case final session?)
        'guide': {
          'id': session.entry.id,
          'title': session.entry.title,
          'package': session.entry.package,
          'step': session.index + 1,
          'complete': session.complete,
          'cue': session.complete ? null : session.instruction,
        }
      else if (guidance.entry != null)
        'guide': {
          'id': guidance.entry!.id,
          'title': guidance.entry!.title,
          'package': guidance.entry!.package,
          'step': guidance.index + 1,
          'complete': guidance.complete,
          'cue': guidance.complete ? null : guidance.cues[guidance.index],
        },
      'filterSelection': filter,
      'filterMode': filterMode,
      'beautifierSelection': beautifier,
      'beautifierMode': beautifierMode,
      'beautifierPreset': captureTreatments[captureTreatment]?['preset'],
      'shootingRecipe': {
        'situation': activeShootingRecipe.situation.name,
        'summary': effectiveShootingModeSummary,
        'modeDefaultsApplied': modeDefaultsApplied,
        'filterSource': filterSource.name,
        'beautifierSource': beautifierSource.name,
        'depthSource': depthSource.name,
        'focusSource': focusSource.name,
        'nativeResult': nativeShootingModeResult == null
            ? null
            : {
                'requestedFocus':
                    nativeShootingModeResult!.requestedFocusStrategy,
                'appliedFocus': nativeShootingModeResult!.appliedFocusStrategy,
                'requestedCapturePriority':
                    nativeShootingModeResult!.requestedCapturePriority,
                'appliedCapturePriority':
                    nativeShootingModeResult!.appliedCapturePriority,
                'fallback': nativeShootingModeResult!.fallbackReason,
              },
        'nativeError': nativeShootingModeError,
      },
      'captureRecipe': (jsonDecode(_pendingCaptureRecipe!) as Map)
        ..remove('pixelWatermarkPayload'),
      // The renderer sets this only after the capture's processing succeeds.
      'captureEffectsApplied': false,
    });
  }

  Future<Map<String, dynamic>> readReviewMetadata() async {
    final photo = selected ?? original;
    if (photo == null) return {};
    final asset = reviewAssetId;
    final useLibrary = asset != null && !_reviewFullResolution && !styled;
    final json = await host
        .photoMetadata(useLibrary ? asset : photo.path, useLibrary)
        .timeout(const Duration(seconds: 30));
    return Map<String, dynamic>.from(jsonDecode(json) as Map);
  }

  Future<bool> editReviewMetadata(Map<String, String> metadata) async {
    if (metadata['hiddenWatermark'] == 'add' && !watermarkUnlocked) {
      message = 'Enable watermark features to add a watermark.';
      notifyListeners();
      return false;
    }
    if (!await prepareReviewEdit()) return false;
    final source = selected;
    if (source == null || busy) return false;
    final revision = ++_reviewRevision;
    busy = true;
    notifyListeners();
    try {
      final updates = Map<String, String>.of(metadata);
      if (updates['hiddenWatermark'] == 'add') {
        updates['hiddenWatermark'] = _newHiddenWatermark();
      }
      final result = await host.editPhotoMetadata(source, jsonEncode(updates));
      if (_disposed || !reviewing || revision != _reviewRevision) {
        await _release(result);
        return false;
      }
      if (source.id != original?.id) await _release(source);
      selected = result;
      styled = true;
      selectedTreatment = 'metadata';
      message = 'Metadata updated. Save to keep changes.';
      return true;
    } catch (error) {
      debugPrint('Metadata update failed: $error');
      message = 'Could not update metadata. Try again.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  bool photoLocationEnabled = false;
  bool photoLocationUpdating = false;
  String photoLocationStatus = 'waiting';

  String get photoLocationDescription => !photoLocationEnabled
      ? 'New photos will not include location.'
      : switch (photoLocationStatus) {
          'permissionDenied' =>
            'Location permission is needed. Photos still work without it.',
          'servicesDisabled' =>
            'Device location services are off. Photos will save without location.',
          'ready' =>
            'Adds your capture location to new photos, including shared copies.',
          'approximate' =>
            'Adds the approximate location allowed by your device.',
          'unavailable' =>
            'Location is unavailable. Photos will save without it.',
          _ =>
            'Adds location when a recent fix is available. Photos do not wait for GPS.',
        };

  Future<void> setPhotoLocationEnabled(bool enabled) async {
    if (photoLocationUpdating || busy) return;
    photoLocationEnabled = enabled;
    await refreshPhotoLocation(requestPermission: enabled);
    await persistSettings();
  }

  Future<void> refreshPhotoLocation({bool requestPermission = false}) async {
    if (photoLocationUpdating) return;
    photoLocationUpdating = true;
    notifyListeners();
    try {
      final request = photoLocationEnabled && requestPermission;
      photoLocationStatus = await host.configurePhotoLocation(
        photoLocationEnabled,
        request,
      );
    } catch (_) {
      photoLocationStatus = 'unavailable';
    } finally {
      photoLocationUpdating = false;
      notifyListeners();
    }
  }

  bool styled = false;
  String _beautifier = 'off';
  String beautifierMode = 'auto';
  String get beautifier => _beautifier;
  bool get beautifierEnabled => beautifier != 'off';
  set beautifier(String value) {
    _beautifier = value;
    if (value == 'auto' || value == 'custom') beautifierMode = value;
  }

  void configureBeautifierMode(String mode) {
    if (mode != 'auto' && mode != 'custom') return;
    beautifierSource = mode == 'auto'
        ? ShootingSettingSource.modeDefault
        : ShootingSettingSource.userOverride;
    beautifierMode = mode;
    if (beautifierEnabled) beautifier = mode;
  }

  void toggleBeautifier() {
    beautifierSource = beautifierEnabled
        ? ShootingSettingSource.userOverride
        : beautifierMode == 'auto'
        ? ShootingSettingSource.modeDefault
        : ShootingSettingSource.userOverride;
    beautifier = beautifierEnabled ? 'off' : beautifierMode;
    persistSettings();
  }

  String customBeautifier = 'portrait';
  int depthLevel = 0;
  bool _modeDepthActive = false;
  Timer? _focusIndicator;
  bool _depthFocusIsAutomatic = false;
  String selectedTreatment = 'original';
  Map<String, dynamic>? photoAnalysis;
  String? analysisError;
  final Map<String, Map<String, dynamic>> captureTreatments = {
    'portrait': {
      'strength': 3,
      'preset': 'Polished',
      'flags': <String, bool>{'lipPlumping': false},
    },
    'landscape': {'strength': 3, 'preset': 'Vivid', 'flags': <String, bool>{}},
  };
  final Map<String, Map<String, dynamic>> reviewTreatments = {
    'enhance': {'strength': 0, 'flags': <String, bool>{}},
    'portrait': {
      'strength': 0,
      'flags': <String, bool>{'lipPlumping': true},
    },
    'landscape': {'strength': 0, 'flags': <String, bool>{}},
  };
  String reviewTreatment = 'enhance';
  Timer? _reviewUpdate;
  int _reviewRevision = 0;
  PosePackageId coachingPackage = PosePackageId.neutral;
  String get configuredBeautifierTreatment => beautifierMode == 'custom'
      ? customBeautifier
      : switch (activeSituation) {
          PhotographicSituation.portrait ||
          PhotographicSituation.group ||
          PhotographicSituation.personScene => 'portrait',
          PhotographicSituation.landscape => 'landscape',
          _ => 'original',
        };
  String get captureTreatment =>
      beautifierEnabled ? configuredBeautifierTreatment : 'original';

  Future<void> selectBeautifierAuto() async {
    beautifierSource = ShootingSettingSource.modeDefault;
    beautifierMode = 'auto';
    beautifier = 'auto';
    await persistSettings();
  }

  Future<void> resetCaptureStyle() async {
    useFilterMode('auto');
    configureBeautifierMode('auto');
    beautifier = 'auto';
    await persistSettings();
  }

  Future<void> selectBeautifierOff() async {
    beautifierSource = ShootingSettingSource.userOverride;
    beautifier = 'off';
    await persistSettings();
  }

  void showPresetGuidance(String guidance) {
    message = guidance;
    notifyListeners();
  }

  Future<void> selectBeautifierPreset(String treatment, String preset) async {
    if (!['portrait', 'landscape'].contains(treatment)) return;
    final supported = treatment == 'portrait'
        ? const ['Natural', 'Polished', 'Glam', 'Max', 'Custom']
        : const ['Natural', 'Vivid', 'Dramatic', 'Custom'];
    if (!supported.contains(preset)) return;
    _configureCaptureBeautifierPreset(treatment, preset);
    beautifierSource = ShootingSettingSource.userOverride;
    customBeautifier = treatment;
    beautifierMode = 'custom';
    beautifier = 'custom';
    await persistSettings();
  }

  void _configureCaptureBeautifierPreset(String treatment, String preset) {
    final settings = captureTreatments[treatment]!;
    settings['preset'] = preset;
    if (preset == 'Custom') return;
    settings['strength'] = preset == 'Natural'
        ? 2
        : (preset == 'Polished' || preset == 'Vivid')
        ? 3
        : preset == 'Glam'
        ? 5
        : 4;
    settings['flags'] = treatment == 'portrait'
        ? <String, bool>{
            'eyeEnlargement': preset == 'Polished' || preset == 'Max',
            'lipPlumping': preset == 'Max',
          }
        : <String, bool>{'sky': preset != 'Natural'};
  }

  void _refreshAppliedModeDefaults() {
    if (!_modeDefaultsApplied) return;
    final recipe = activeShootingRecipe;
    if (filterSource == ShootingSettingSource.modeDefault) {
      filterMode = 'auto';
      filter = 'auto';
    }
    if (beautifierSource == ShootingSettingSource.modeDefault) {
      final treatment = recipe.beautifierTreatment;
      final preset = recipe.beautifierPreset;
      beautifierMode = 'auto';
      if (treatment != null && preset != null) {
        _configureCaptureBeautifierPreset(treatment, preset);
        beautifier = 'auto';
      } else {
        beautifier = 'off';
      }
    }
    if (depthSource == ShootingSettingSource.modeDefault) {
      depthLevel = recipe.blurLevel;
      _modeDepthActive = true;
      if (focusSource == ShootingSettingSource.modeDefault) {
        focusX = null;
        focusY = null;
        _depthFocusIsAutomatic = depthLevel > 0;
        if (_depthFocusIsAutomatic) _setAutomaticDepthFocus();
      }
    }
    unawaited(_applyNativeShootingMode());
    unawaited(updateDepthPreview());
    notifyListeners();
  }

  ({double x, double y})? _nativeModeFocusPoint(
    ShootingFocusStrategy strategy,
  ) {
    final frame = lastFrame;
    if (frame == null) return null;
    Iterable<Map> boxes(String key) =>
        (frame[key] as List? ?? const []).whereType<Map>();
    num area(Map box) =>
        (box['width'] as num? ?? 0) * (box['height'] as num? ?? 0);
    Map? largest(Iterable<Map> values) => values.fold<Map?>(
      null,
      (selected, value) =>
          selected == null || area(value) > area(selected) ? value : selected,
    );
    Map? box;
    if (strategy == ShootingFocusStrategy.group) {
      final faces = boxes('faces').toList();
      if (faces.isNotEmpty) {
        final left = faces
            .map((value) => (value['x'] as num).toDouble())
            .reduce(math.min);
        final top = faces
            .map((value) => (value['y'] as num).toDouble())
            .reduce(math.min);
        final right = faces
            .map(
              (value) =>
                  (value['x'] as num).toDouble() +
                  (value['width'] as num).toDouble(),
            )
            .reduce(math.max);
        final bottom = faces
            .map(
              (value) =>
                  (value['y'] as num).toDouble() +
                  (value['height'] as num).toDouble(),
            )
            .reduce(math.max);
        return (x: (left + right) / 2, y: (top + bottom) / 2);
      }
    } else if (strategy == ShootingFocusStrategy.face) {
      box = largest(boxes('faces'));
    } else if (strategy == ShootingFocusStrategy.subject) {
      box = largest(boxes('people'));
      box ??= frame['salientObject'] as Map?;
    } else if (strategy == ShootingFocusStrategy.near) {
      box = frame['salientObject'] as Map?;
      box ??= largest(boxes('people'));
      box ??= largest(boxes('faces'));
      if (box == null) return (x: .5, y: .5);
    }
    if (box == null) return null;
    return (
      x: ((box['x'] as num).toDouble() + (box['width'] as num).toDouble() / 2)
          .clamp(0.0, 1.0),
      y: ((box['y'] as num).toDouble() + (box['height'] as num).toDouble() / 2)
          .clamp(0.0, 1.0),
    );
  }

  Future<void> _applyNativeShootingMode() async {
    final current = snapshot;
    if (!_modeDefaultsApplied ||
        current == null ||
        focusSource == ShootingSettingSource.userOverride) {
      return;
    }
    final recipe = activeShootingRecipe;
    final point = _nativeModeFocusPoint(recipe.focusStrategy);
    final key = [
      current.configurationId,
      recipe.situation.name,
      recipe.focusStrategy.name,
      point == null ? 'none' : 'target',
    ].join(':');
    if (_nativeShootingModeRequestKey == key) return;
    _nativeShootingModeRequestKey = key;
    final generation = ++_shootingModeRequestGeneration;
    final requestId = '${current.configurationId}:$generation';
    nativeShootingModeError = null;
    try {
      final result = await host.applyShootingMode(
        ShootingModeRequest(
          configurationId: current.configurationId,
          requestId: requestId,
          focusStrategy: recipe.focusStrategy.name,
          capturePriority: recipe.capturePriority.name,
          focusX: point?.x,
          focusY: point?.y,
        ),
      );
      if (_disposed ||
          generation != _shootingModeRequestGeneration ||
          snapshot?.configurationId != result.configurationId ||
          focusSource == ShootingSettingSource.userOverride) {
        return;
      }
      nativeShootingModeResult = result;
    } catch (error) {
      if (generation != _shootingModeRequestGeneration) return;
      nativeShootingModeError = '$error';
      nativeShootingModeResult = null;
    }
    notifyListeners();
  }

  Future<void> useModeDefaults() async {
    await _control(
      (current) =>
          host.setManualExposure(current.configurationId, null, null, true),
    );
    filterSource = ShootingSettingSource.modeDefault;
    beautifierSource = ShootingSettingSource.modeDefault;
    depthSource = ShootingSettingSource.modeDefault;
    focusSource = ShootingSettingSource.modeDefault;
    nativeShootingModeResult = null;
    nativeShootingModeError = null;
    _nativeShootingModeRequestKey = null;
    _modeDefaultsApplied = true;
    _refreshAppliedModeDefaults();
    await persistSettings();
  }

  final List<PhotoHandle> history = [];
  final Map<String, PhotoHandle> _savedCaptures = {};
  final List<PhotoHandle> importedPhotos = [];
  final List<LibraryPhoto> libraryPhotos = [];
  final Map<int, PhotoHandle> _libraryCache = {};
  int _libraryIndex = -1;
  String? _historyReviewId;
  bool get reviewingLibrary => _libraryIndex >= 0;
  String get reviewTitle => reviewingLibrary
      ? libraryPhotos[_libraryIndex].title
      : reviewInfo?['date'] is num && (reviewInfo!['date'] as num) > 0
      ? DateTime.fromMillisecondsSinceEpoch(
          (reviewInfo!['date'] as num).toInt(),
        ).toLocal().toString().split('.').first
      : 'Photo review';
  bool get reviewingImport => importedPhotos.any(
    (photo) => photo.id == (_historyReviewId ?? original?.id),
  );
  List<PhotoHandle> get reviewPhotos =>
      reviewingImport ? importedPhotos : history;
  int get reviewCount =>
      reviewingLibrary ? libraryPhotos.length : reviewPhotos.length;
  int get reviewIndex => reviewingLibrary
      ? _libraryIndex
      : reviewPhotos.indexWhere(
          (photo) => photo.id == (_historyReviewId ?? original?.id),
        );
  bool reviewLoading = false;
  int? _failedReviewIndex;
  bool _libraryHasMore = false;
  int _reviewLoad = 0;
  String? reviewAssetId;
  Map<String, dynamic>? reviewInfo;
  bool _reviewFullResolution = true;
  bool get canPreviousPhoto =>
      !busy && !reviewLoading && original?.unsaved != true && reviewIndex > 0;
  bool get canNextPhoto =>
      !busy &&
      !reviewLoading &&
      original?.unsaved != true &&
      reviewIndex >= 0 &&
      (reviewIndex < reviewCount - 1 || (reviewingLibrary && _libraryHasMore));

  Future<void> previousPhoto() async {
    if (canPreviousPhoto) await selectReviewPhoto(reviewIndex - 1);
  }

  Future<void> nextPhoto() async {
    if (!canNextPhoto) return;
    if (reviewingLibrary && reviewIndex == reviewCount - 1) {
      await _loadMoreLibrary();
    }
    if (!reviewing) return;
    if (reviewIndex < reviewCount - 1) await selectReviewPhoto(reviewIndex + 1);
  }

  Future<void> selectReviewPhoto(int index) async {
    if (busy || reviewLoading || index < 0 || index >= reviewCount) return;
    if (reviewingLibrary) {
      await _openLibraryIndex(index);
    } else {
      await openHistory(reviewPhotos[index]);
    }
  }

  String reviewThumbnailPath(int index) =>
      (_savedCaptures[reviewPhotos[index].id] ?? reviewPhotos[index]).path;

  Future<void> loadMoreReviewPhotos() async {
    if (!busy && !reviewLoading && reviewingLibrary && _libraryHasMore) {
      await _loadMoreLibrary();
    }
  }

  Future<void> _loadMoreLibrary() async {
    final token = _reviewLoad;
    reviewLoading = true;
    notifyListeners();
    try {
      final page = await host.listPhotoPage(libraryPhotos.length, 30);
      if (token != _reviewLoad || !reviewing) return;
      _libraryHasMore = page.photos.length == 30;
      final ids = libraryPhotos.map((p) => p.id).toSet();
      libraryPhotos.addAll(page.photos.where((p) => ids.add(p.id)));
    } catch (e) {
      if (token == _reviewLoad) {
        debugPrint('Loading more photos failed: $e');
        message = 'Could not load more photos. Try again.';
      }
    } finally {
      if (token == _reviewLoad) {
        reviewLoading = false;
        notifyListeners();
      }
    }
  }

  /// Opens the newest accessible asset without enumerating the whole library.
  Future<bool> openPhotoLibrary() async {
    if (busy || reviewLoading) return true;
    cancelSequence();
    if (original?.unsaved == true) {
      await openLatest();
      return true;
    }
    final token = ++_reviewLoad;
    reviewing = true;
    reviewLoading = true;
    message = null;
    notifyListeners();
    await _pauseForReview();
    try {
      final page = await host.listPhotoPage(0, 1);
      if (token != _reviewLoad || _disposed) return true;
      if (page.photos.isEmpty) {
        message = page.status == 'denied'
            ? 'Allow Photos access in Settings or import a photo.'
            : 'No accessible photos.';
        return true;
      }
      final first = await host.loadPhotoPreview(page.photos.first.id, 1600);
      if (token != _reviewLoad || _disposed) {
        await _release(first);
        return true;
      }
      if (!await _prepareReviewReplacement(token)) {
        await _release(first);
        return true;
      }
      libraryPhotos.addAll(page.photos);
      _libraryCache[0] = first;
      _libraryHasMore = true;
      reviewLoading = false;
      await _openLibraryIndex(0);
      if (reviewing && _libraryIndex == 0) await _loadMoreLibrary();
      return true;
    } catch (e) {
      if (token == _reviewLoad) {
        debugPrint('Opening photo library failed: $e');
        message = 'Could not open photos. Try again.';
      }
      return true;
    } finally {
      if (token == _reviewLoad) {
        reviewLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _openLibraryIndex(int index) async {
    if (busy || index < 0 || index >= libraryPhotos.length) return;
    final token = ++_reviewLoad;
    reviewLoading = true;
    message = null;
    notifyListeners();
    final id = libraryPhotos[index].id;
    try {
      final photo =
          _libraryCache[index] ?? await host.loadPhotoPreview(id, 1600);
      if (_disposed || token != _reviewLoad) {
        if (!_libraryCache.containsValue(photo)) await _release(photo);
        return;
      }
      await _releaseVariant();
      if (token != _reviewLoad) {
        await _release(photo);
        return;
      }
      _libraryCache[index] = photo;
      _libraryIndex = index;
      _failedReviewIndex = null;
      original = photo;
      selected = photo;
      reviewAssetId = id;
      reviewInfo = null;
      _reviewFullResolution = false;
      styled = false;
      selectedTreatment = 'original';
      photoAnalysis = null;
      analysisError = null;
      reviewing = true;
      await _pauseForReview();
      notifyListeners();
      unawaited(refreshReviewInfo());
      // Keep only three private copies. Listing never decodes the whole library.
      for (final old in _libraryCache.keys.toList()) {
        if (_libraryCache.length <= 3) break;
        if (old != index) await _release(_libraryCache.remove(old)!);
      }
    } catch (e) {
      if (token == _reviewLoad) {
        _failedReviewIndex = index;
        debugPrint('Loading library photo failed: $e');
        message = 'Could not load photo. Previous photo retained. Try again.';
      }
    } finally {
      if (token == _reviewLoad) {
        reviewLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> retryReviewLoad() async {
    if (busy || reviewLoading) return;
    if (_failedReviewIndex != null &&
        _failedReviewIndex! < libraryPhotos.length) {
      await _openLibraryIndex(_failedReviewIndex!);
    } else {
      await openPhotoLibrary();
    }
  }

  Future<void> refreshReviewInfo() async {
    final id = reviewAssetId;
    if (id == null) return;
    try {
      final info = jsonDecode(await host.photoInfo(id)) as Map<String, dynamic>;
      if (reviewAssetId == id && reviewing) {
        reviewInfo = info;
        notifyListeners();
      }
    } catch (_) {
      /* Metadata must not delay viewing. */
    }
  }

  Future<void> toggleFavorite() async {
    final id = reviewAssetId;
    if (id == null || busy || reviewInfo?['favoriteSupported'] != true) return;
    busy = true;
    notifyListeners();
    try {
      await host.setPhotoFavorite(id, reviewInfo?['favorite'] != true);
      await refreshReviewInfo();
    } catch (e) {
      if (e is! PlatformException || e.code != 'cancelled') {
        debugPrint('Changing favorite failed: $e');
        message = 'Could not change favorite. Please retry.';
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> deleteReviewPhoto() async {
    final id = reviewAssetId;
    if (id == null || busy) return;
    busy = true;
    notifyListeners();
    try {
      await host.deleteLibraryPhoto(id);
      final index = _libraryIndex;
      final retained = history.where((p) => p.id == _historyReviewId).toList();
      for (final photo in retained) {
        if (await host.replacementTarget(photo) == id) {
          history.remove(photo);
          final saved = _savedCaptures.remove(photo.id);
          if (saved != null && saved != photo) await _release(saved);
          await _release(photo);
        }
      }
      await _persistHistory();
      await _releaseVariant();
      final copies = _libraryCache.values.toList();
      _libraryCache.clear();
      for (final photo in copies) {
        await _release(photo);
      }
      _historyReviewId = null;
      original = null;
      selected = null;
      reviewAssetId = null;
      reviewInfo = null;
      if (index >= 0) {
        libraryPhotos.removeAt(index);
        _libraryIndex = -1;
        busy = false;
        if (libraryPhotos.isEmpty && _libraryHasMore) await _loadMoreLibrary();
        if (libraryPhotos.isNotEmpty) {
          await _openLibraryIndex(math.min(index, libraryPhotos.length - 1));
        }
      } else {
        // Refresh the accessible library after deleting a retained capture's asset.
        busy = false;
        await openPhotoLibrary();
      }
      if (original == null) message = 'No accessible photos.';
    } catch (e) {
      if (e is! PlatformException || e.code != 'cancelled') {
        debugPrint('Deleting photo failed: $e');
        message = 'Could not delete photo. Please retry.';
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> prepareReviewEdit({bool analyze = false}) async {
    if (busy || reviewLoading || original == null) return false;
    reviewLoading = true;
    notifyListeners();
    final token = _reviewLoad;
    try {
      if (!_reviewFullResolution && reviewAssetId != null) {
        final full = await host.loadLibraryPhoto(reviewAssetId!);
        if (token != _reviewLoad || !reviewing) {
          await _release(full);
          return false;
        }
        final previous = original!;
        original = full;
        selected = full;
        _reviewFullResolution = true;
        if (_libraryIndex >= 0) _libraryCache[_libraryIndex] = full;
        if (!history.contains(previous) && !importedPhotos.contains(previous)) {
          await _release(previous);
        }
      }
      if (analyze && photoAnalysis == null) await _analyzeStill();
      return token == _reviewLoad && reviewing;
    } catch (e) {
      debugPrint('Loading full photo failed: $e');
      if (token == _reviewLoad) {
        message = 'Could not load full photo. Please retry.';
      }
      return false;
    } finally {
      if (token == _reviewLoad) {
        reviewLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> shareReviewPhoto({bool originalView = false}) async {
    if (!await prepareReviewEdit()) return;
    if (busy || original == null || !_reviewFullResolution) return;
    try {
      await host.share(originalView ? original! : selected!);
    } catch (e) {
      debugPrint('Sharing photo failed: $e');
      message = 'Could not share photo. Please retry.';
      notifyListeners();
    }
  }

  Future<void> _clearLibraryPhotos() async {
    final copies = _libraryCache.values.toList();
    _libraryCache.clear();
    libraryPhotos.clear();
    _libraryIndex = -1;
    for (final photo in copies) {
      await _release(photo);
    }
  }

  Future<bool> _prepareReviewReplacement(
    int token, {
    bool clearImports = false,
  }) async {
    bool current() => !_disposed && reviewing && token == _reviewLoad;
    // Back can invalidate this load during any native cleanup call. Check
    // between calls so an old load cannot clear a newer review's photos.
    if (!current()) return false;
    await _releaseVariant();
    if (!current()) return false;
    await _releaseStandaloneOriginal();
    if (!current()) return false;
    await _clearLibraryPhotos();
    if (!current()) return false;
    if (clearImports) await _clearImportedPhotos();
    return current();
  }

  PhotoStyle get style => filter == 'custom'
      ? PhotoStyle(customStyle)
      : PhotoStyle.preset(catalog, filter, activeSituation.name);
  PhotoStyle get configuredStyle {
    final selected = filterMode == 'auto' ? 'auto' : customFilter;
    return selected == 'custom'
        ? PhotoStyle(customStyle)
        : PhotoStyle.preset(catalog, selected, activeSituation.name);
  }

  bool get sequenceActive => countdown > 0 || bursting;
  bool debug = false;
  bool voice = false;
  bool voicePreferred = false;
  String voiceStatus = 'Off';
  String? voiceNotice;
  String? analysisNotice;
  int _voiceRequest = 0;
  bool _depthUpdating = false;
  bool controlBusy = false;
  bool _zoomRequestActive = false;
  double? _pendingZoom;
  bool manualWorkspace = false;
  bool coachingEnabled = true;
  bool guidesEnabled = false;
  bool controlsPresented = false;

  void toggleGuides() {
    guidesEnabled = !guidesEnabled;
    if (!guidesEnabled) choose(null);
    persistSettings();
  }

  void setControlsPresented(bool value) {
    controlsPresented = value;
    if (value) {
      cancelSequence();
      _resetCompactCoach();
    }
    notifyListeners();
  }

  void setCoachingEnabled(bool enabled) {
    if (coachingEnabled == enabled) return;
    coachingEnabled = enabled;
    _resetCompactCoach();
    engine.reset();
    landscapeInstruments.reset();
    landscapeCreativeCoach.reset();
    if (!enabled) {
      guidance = CatalogSession(null, catalog);
      guidanceDetail = '';
    } else if (lastFrame != null) {
      analysis(jsonEncode(lastFrame));
    }
    notifyListeners();
  }

  int get effectiveDepth =>
      manualWorkspace || _modeDepthActive ? depthLevel : 0;
  bool linkedISO = false;
  double linkedExposureProduct = 100 / 125;
  double linkedEV = 0;
  double? focusX;
  double? focusY;
  String? message;
  String? cameraError;
  String? get viewfinderMessage =>
      cameraError ??
      message ??
      voiceNotice ??
      (isCoachingActive ? analysisNotice : null);
  double aspectRatio = 0.75;
  Map<String, dynamic>? lastFrame;
  Advice advice = const Advice(
    type: 'waiting',
    recipient: 'Camera',
    instruction: 'Starting camera',
    tone: AdviceTone.waiting,
  );
  final List<Map<String, Object?>> log = [];
  bool get canCapture => _captureReady && !sequenceActive;
  bool get _captureReady =>
      foreground &&
      !busy &&
      !controlBusy &&
      !starting &&
      !reviewing &&
      !controlsPresented &&
      snapshot?.ready == true &&
      original?.unsaved != true;

  Future<void> initialize() async {
    await watermarkEntitlement.initialize();
    if (livePreviewEnabled) await _loadPreferences();
    try {
      original = await host.recover();
      if (_pendingCaptureId != original?.id) _pendingCaptureRecipe = null;
      _pendingCaptureId = original?.id;
      selected = _savedCaptures[original?.id] ?? original;
      reviewing = original != null;
      if (original != null) {
        history.removeWhere((photo) => photo.id == original!.id);
        history.insert(0, original!);
      } else {
        original = history.firstOrNull;
        selected = _savedCaptures[original?.id] ?? original;
      }
      if (_privatePhotoHistoryRestored) {
        await host.reconcilePrivatePhotos([
          ...history.map((photo) => photo.path),
          ..._savedCaptures.values.map((photo) => photo.path),
        ]);
      }
    } catch (e) {
      debugPrint('Photo recovery failed: $e');
      message = 'Photo recovery needs attention. Check your saved photos.';
    }
    notifyListeners();
    if (!reviewing) {
      await start();
    } else {
      photoAnalysis = null;
      analysisError = null;
    }
  }

  Future<void> start() async {
    if (starting || reviewing || !foreground || busy) return;
    starting = true;
    _resetCompactCoach();
    cameraError = null;
    analysisNotice = null;
    lastFrame = null;
    contextualGuidance = null;
    engine.reset();
    subjectMotionTracker.reset();
    landscapeInstruments.reset();
    landscapeCreativeCoach.reset();
    notifyListeners();
    try {
      snapshot = await host.start(front);
      nativeShootingModeResult = null;
      nativeShootingModeError = null;
      _nativeShootingModeRequestKey = null;
      manualWorkspace = false;
      focusX = null;
      focusY = null;
      _depthFocusIsAutomatic = false;
      _refreshAppliedModeDefaults();
      aspectRatio = snapshot!.aspectRatio;
      if (foreground && !reviewing) {
        await refreshPhotoLocation();
      }
      if (!foreground || reviewing) {
        await host.stop();
        snapshot = null;
      }
    } catch (e) {
      debugPrint('Camera startup failed: $e');
      cameraError =
          'Camera could not start. Retry or check camera access in Settings.';
      snapshot = null;
    } finally {
      starting = false;
      notifyListeners();
    }
    if (snapshot?.ready == true && voicePreferred && foreground && !reviewing) {
      unawaited(_resumeVoice());
    }
  }

  Future<void> pause() async {
    _resetCompactCoach();
    _voiceRequest++;
    cancelSequence();
    snapshot = null;
    voice = false;
    notifyListeners();
    try {
      await host.setVoiceEnabled(false);
    } catch (e) {
      debugPrint('Voice shutter pause failed: $e');
    }
    try {
      await host.stop();
    } catch (e) {
      debugPrint('Camera stop failed: $e');
    }
  }

  Future<void> _pauseForReview() async {
    _resetCompactCoach();
    _voiceRequest++;
    cancelSequence();
    try {
      await host.setVoiceEnabled(false);
    } catch (_) {}
    voice = false;
    notifyListeners();
  }

  Future<void> switchLens() async {
    if (busy || starting || reviewing) return;
    cancelSequence();
    front = !front;
    await start();
  }

  Future<void> capturePhoto({
    bool review = true,
    bool fromSequence = false,
  }) async {
    if (fromSequence ? !_captureReady : !canCapture) return;
    final session = guidedShot;
    final attempt = session?.attempt(_guidedFrameEvidence);
    final cueAtShutter = session == null
        ? compactCue
        : guidedLiveCue ??
              Advice(
                type: 'guided_shot_${session.entry.key}_${session.index}',
                recipient: session.recipient,
                instruction: session.instruction,
                tone: AdviceTone.waiting,
              );
    _resetCompactCoach();
    busy = true;
    takingPhoto = true;
    _capturePreviewTimer?.cancel();
    capturePreviewPath = null;
    final watermarkIdentity =
        metadataHiddenWatermarkEnabled || pixelHiddenWatermarkEnabled
        ? _newHiddenWatermark()
        : null;
    _pendingCaptureRecipe = _captureRecipe(watermarkIdentity);
    message = 'Taking photo...';
    notifyListeners();
    final captureTimer = Stopwatch()..start();
    var previousStage = 0;
    void recordStage(String stage) {
      final elapsed = captureTimer.elapsedMilliseconds;
      if (kDebugMode) {
        debugPrint(
          'CAPTURE_TIMING: $stage=${elapsed - previousStage}ms total=${elapsed}ms',
        );
      }
      previousStage = elapsed;
    }

    try {
      final prior = selected;
      original = await host.capture(
        shutterSound,
        _captureDebugMetadata(watermarkIdentity, compactAdvice: cueAtShutter),
      );
      recordStage('camera');
      takingPhoto = false;
      capturedPhotoSequence++;
      _pendingCaptureId = original!.id;
      if (attempt != null) {
        _guidedAttempts[original!.id] = attempt;
        if (_guidedAttempts.length > 25) {
          _guidedAttempts.remove(_guidedAttempts.keys.first);
        }
      }
      if (prior != null &&
          !history.any((p) => p.id == prior.id) &&
          !_savedCaptures.containsValue(prior)) {
        await _release(prior);
      }
      selected = original;
      _historyReviewId = original!.id;
      reviewAssetId = null;
      reviewInfo = null;
      _reviewFullResolution = true;
      capturePreviewPath = original!.path;
      capturePreviewStatus = 'Processing photo...';
      styled = false;
      selectedTreatment = 'original';
      photoAnalysis = null;
      analysisError = null;
      history.removeWhere((photo) => photo.id == original!.id);
      history.insert(0, original!);
      message = 'Photo taken. Preparing photo...';
      notifyListeners();
      await _persistHistory();
      reviewing = review;
      if (reviewing) {
        notifyListeners();
        await _pauseForReview();
      }
      await _saveCapturedPhoto(onStage: recordStage);
      if (reviewing) {
        _historyReviewId = original!.id;
        original = selected;
        styled = false;
        selectedTreatment = 'original';
        reviewAssetId = await host.replacementTarget(original!);
        unawaited(refreshReviewInfo());
        message = 'Photo saved to Photos';
        notifyListeners();
        photoAnalysis = null;
        analysisError = null;
        message = 'Photo saved to Photos';
      }
    } catch (error) {
      debugPrint('Photo capture or save failed: $error');
      capturePreviewPath = null;
      if (original?.unsaved == true) {
        message = 'Your original is retained. Retry save or share the photo.';
        reviewing = true;
        notifyListeners();
        await _pauseForReview();
      } else {
        message = 'Photo could not be completed. Try the shutter again.';
      }
    } finally {
      takingPhoto = false;
      busy = false;
      if (!reviewing && capturePreviewPath != null) {
        message = null;
        _capturePreviewTimer = Timer(const Duration(seconds: 1), () {
          capturePreviewPath = null;
          notifyListeners();
        });
      }
      notifyListeners();
    }
  }

  String _captureRecipe([String? watermarkIdentity]) {
    final treatment = beautifier == 'off' ? 'original' : captureTreatment;
    final settings = captureTreatments[treatment];
    final captureStyle = style;
    return jsonEncode({
      'version': 1,
      'treatment': treatment,
      'strength': settings?['strength'] ?? 0,
      'flags': settings?['flags'] ?? {},
      'filter': PhotoStyle.fields
          .map((field) => captureStyle.value(field).toDouble())
          .toList(),
      'depth': effectiveDepth,
      if (focusX != null && focusY != null) 'focus': {'x': focusX, 'y': focusY},
      'watermark': watermark,
      'hiddenWatermarkPixels': pixelHiddenWatermarkEnabled,
      if (pixelHiddenWatermarkEnabled && watermarkIdentity != null)
        'pixelWatermarkPayload': watermarkIdentity,
    });
  }

  Future<void> _saveCapturedPhoto({void Function(String)? onStage}) async {
    final source = original!;
    _pendingCaptureId = source.id;
    _pendingCaptureRecipe ??= _captureRecipe();
    final request = jsonDecode(_pendingCaptureRecipe!) as Map<String, dynamic>;
    final mark = request.remove('watermark') == true;
    final needsEffects =
        mark ||
        request['treatment'] != 'original' ||
        (request['depth'] as num) > 0 ||
        (request['filter'] as List).any((value) => value != 0);
    if (selected?.id == source.id && needsEffects) {
      message = 'Photo taken. Preparing effects...';
      notifyListeners();
      if (mark) {
        final bytes = await rootBundle.load(
          'assets/branding/dali-cam-watermark.png',
        );
        final file = File('${Directory.systemTemp.path}/dali-watermark.png');
        await file.writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          flush: true,
        );
        request['watermarkPath'] = file.path;
      }
      request['capturePipeline'] = true;
      final result = await host.renderEffects(source, jsonEncode(request));
      selected = PhotoHandle(
        path: result.path,
        id: '${source.id}-final',
        unsaved: true,
        mimeType: result.mimeType,
      );
      styled = true;
      selectedTreatment = 'styled';
      if (capturePreviewPath != null) capturePreviewPath = selected!.path;
      onStage?.call('effects');
      notifyListeners();
    }
    message = 'Saving photo...';
    capturePreviewStatus = 'Saving photo...';
    notifyListeners();
    await host.saveCaptured(source, selected!);
    source.unsaved = false;
    selected!.unsaved = false;
    _savedCaptures[source.id] = selected!;
    _pendingCaptureRecipe = null;
    _pendingCaptureId = null;
    onStage?.call('gallery');
    await _persistHistory();
    message = 'Photo saved to Photos';
    capturePreviewStatus = 'Photo saved';
  }

  Future<void> _saveOriginal() async {
    final photo = original;
    if (photo == null) return;
    final wasUnsaved = photo.unsaved;
    try {
      await host.save(photo);
      photo.unsaved = false;
      await _persistHistory();
      message = 'Original saved to Photos';
    } catch (e) {
      photo.unsaved = wasUnsaved;
      debugPrint('Original photo save failed: $e');
      message = 'Original retained. Check Photos access and retry save.';
    }
  }

  Future<void> saveSelected({
    bool originalView = false,
    String? replaceId,
  }) async {
    if (busy || selected == null) return;
    busy = true;
    notifyListeners();
    try {
      if (replaceId != null) {
        if (original?.unsaved == true) {
          throw StateError('This photo has not been saved yet');
        }
        await host.replacePhoto(replaceId, selected!);
        message = 'Photo replaced';
      } else if (original?.unsaved == true) {
        await _saveCapturedPhoto();
      } else if (originalView || selected?.id == original?.id) {
        await _saveOriginal();
      } else {
        await host.save(selected!);
        message = 'Selected copy saved to Photos';
      }
    } catch (e) {
      debugPrint('Photo save or replacement failed: $e');
      message =
          replaceId != null && e is PlatformException && e.code == 'cancelled'
          ? null
          : replaceId != null
          ? 'Could not replace photo. You can save a separate copy.'
          : 'Save failed. Your original is retained. Check Photos access and retry.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> discard() async {
    if (busy || original == null) return;
    try {
      await _releaseVariant();
      await host.discard(original!);
      _pendingCaptureRecipe = null;
      _pendingCaptureId = null;
      history.removeWhere((photo) => photo.id == original!.id);
      await _persistHistory();
      original = null;
      selected = null;
      await returnToCamera();
    } catch (e) {
      debugPrint('Discard failed: $e');
      message = 'Could not discard photo. Please retry.';
      notifyListeners();
    }
  }

  Future<void> pick({bool folder = false}) async {
    if (busy) return;
    cancelSequence();
    if (original?.unsaved == true) {
      message =
          'Save or discard the retained original before choosing other photos.';
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final result = await host.pickPhotos(folder);
      if (_disposed) {
        for (final photo in result.photos) {
          await _release(photo);
        }
        return;
      }
      if (result.photos.isNotEmpty) {
        await _releaseVariant();
        await _clearImportedPhotos();
        await _clearLibraryPhotos();
        _historyReviewId = null;
        reviewAssetId = null;
        reviewInfo = null;
        _reviewFullResolution = true;
        importedPhotos.addAll(result.photos);
        original = importedPhotos.first;
        selected = _savedCaptures[original?.id] ?? original;
        styled = false;
        selectedTreatment = 'original';
        reviewing = true;
        await _pauseForReview();
        photoAnalysis = null;
        analysisError = null;
        message = result.skipped > 0
            ? '${result.photos.length} photos opened; ${result.skipped} skipped. Imports are limited to 50 photos.'
            : '${result.photos.length} ${result.photos.length == 1 ? 'photo' : 'photos'} opened';
      }
    } catch (e) {
      debugPrint('Photo import failed: $e');
      message = 'Could not open photos. Please retry.';
    } finally {
      busy = false;
      notifyListeners();
      if (!reviewing) await start();
    }
  }

  Future<void> openLatest() async {
    if (original == null || busy) return;
    reviewing = true;
    message = null;
    if (original?.unsaved != true && selected != null) {
      if (history.any((p) => p.id == original!.id)) {
        _historyReviewId = original!.id;
      }
      original = selected;
      selectedTreatment = 'original';
      styled = false;
      reviewAssetId = await host.replacementTarget(original!);
      unawaited(refreshReviewInfo());
    }
    _reviewFullResolution = true;
    await _pauseForReview();
    photoAnalysis = null;
    analysisError = null;
    notifyListeners();
  }

  Future<void> returnToCamera() async {
    if (_returningToCamera) return;
    if (!reviewing) {
      if (snapshot?.ready == true) {
        await _resumeVoice();
      } else if (!busy) {
        await start();
      }
      return;
    }
    _returningToCamera = true;
    ++_reviewLoad;
    _failedReviewIndex = null;
    reviewLoading = false;
    reviewAssetId = null;
    reviewInfo = null;
    _capturePreviewTimer?.cancel();
    _reviewUpdate?.cancel();
    _reviewRevision++;
    capturePreviewPath = null;
    final cleanup = <PhotoHandle>[];
    try {
      final reviewedOriginal = original;
      final reviewSelection = selected;
      if (reviewSelection != null &&
          reviewSelection.id != reviewedOriginal?.id) {
        cleanup.add(reviewSelection);
      }
      selected = reviewedOriginal;
      styled = false;
      selectedTreatment = 'original';
      if (reviewingImport || reviewingLibrary) {
        cleanup.addAll(importedPhotos);
        cleanup.addAll(_libraryCache.values);
        importedPhotos.clear();
        _libraryCache.clear();
        libraryPhotos.clear();
        _libraryIndex = -1;
        original = history.firstOrNull;
        selected = _savedCaptures[original?.id] ?? original;
        styled = false;
      }
      reviewing = false;
      busy = false;
      message = null;
      notifyListeners();
      if (snapshot?.ready == true) {
        await _resumeVoice();
      } else {
        while (busy && !_disposed && !reviewing) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        if (!_disposed && !reviewing) await start();
      }
    } finally {
      _returningToCamera = false;
    }
    if (cleanup.isNotEmpty) {
      await _releaseReviewCopies(cleanup);
    }
  }

  Future<void> _releaseReviewCopies(List<PhotoHandle> photos) async {
    final released = <String>{};
    for (final photo in photos) {
      if (released.add(photo.id)) await _release(photo);
    }
  }

  Future<void> variant({
    double rotation = 0,
    bool crop = false,
    double strength = 0,
  }) async {
    if (busy || original == null) return;
    _reviewUpdate?.cancel();
    _reviewRevision++;
    final revision = _reviewRevision;
    final source = original!;
    busy = true;
    notifyListeners();
    try {
      final result = rotation == 0 && !crop && strength == 0
          ? source
          : await host.render(source, rotation, crop, strength);
      if (_disposed ||
          !reviewing ||
          original?.id != source.id ||
          revision != _reviewRevision) {
        if (result.id != source.id) await _release(result);
        return;
      }
      await _releaseVariant();
      styled = false;
      selected = result;
      selectedTreatment = crop ? 'crop' : 'original';
      message = null;
    } catch (e) {
      debugPrint('Preparing photo version failed: $e');
      message = 'Could not prepare this version. Please retry.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void cancelSequence() {
    _sequence++;
    countdown = 0;
    bursting = false;
    notifyListeners();
  }

  Future<void> requestShutter({bool forceTimer = false}) async {
    if (!canCapture) return;
    final epoch = ++_sequence;
    final configuration = snapshot?.configurationId;
    countdown = forceTimer && timerSeconds == 0 ? 3 : timerSeconds;
    while (countdown > 0) {
      notifyListeners();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (_disposed || epoch != _sequence) return;
      if (!foreground ||
          reviewing ||
          snapshot?.configurationId != configuration) {
        cancelSequence();
        return;
      }
      countdown--;
    }
    notifyListeners();
    if (epoch == _sequence) await capturePhoto(review: guidedShotActive);
  }

  Future<void> beginLongPress() async {
    if (!canCapture) return;
    if (longPress == 'timer') {
      await requestShutter(forceTimer: true);
      return;
    }
    if (longPress != 'burst') return;
    final epoch = ++_sequence;
    bursting = true;
    burstCount = 0;
    notifyListeners();
    while (!_disposed &&
        bursting &&
        epoch == _sequence &&
        _captureReady &&
        burstCount < 25) {
      final prior = original?.id;
      await capturePhoto(review: false, fromSequence: true);
      if (original?.id != prior && original?.unsaved != true) {
        burstCount++;
      } else {
        break;
      }
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (epoch == _sequence) {
      bursting = false;
      message = '$burstCount burst photos saved';
      notifyListeners();
    }
  }

  void endLongPress() {
    if (longPress == 'burst') cancelSequence();
  }

  Future<void> openHistory(PhotoHandle photo) async {
    if (busy || reviewLoading || original?.unsaved == true) return;
    final imported = importedPhotos.contains(photo);
    final token = ++_reviewLoad;
    reviewing = true;
    reviewLoading = true;
    message = null;
    notifyListeners();
    await _pauseForReview();
    try {
      final asset = imported ? null : await host.replacementTarget(photo);
      final display =
          _savedCaptures[photo.id] ??
          (asset == null ? photo : await host.loadPhotoPreview(asset, 1600));
      if (token != _reviewLoad || _disposed) {
        if (display != photo && !_savedCaptures.containsValue(display)) {
          await _release(display);
        }
        return;
      }
      if (!await _prepareReviewReplacement(token, clearImports: !imported)) {
        if (display != photo && !_savedCaptures.containsValue(display)) {
          await _release(display);
        }
        return;
      }
      _historyReviewId = photo.id;
      original = display;
      selected = display;
      reviewAssetId = asset;
      reviewInfo = null;
      _reviewFullResolution =
          asset == null || _savedCaptures.containsKey(photo.id);
      styled = false;
      selectedTreatment = 'original';
      photoAnalysis = null;
      analysisError = null;
      unawaited(refreshReviewInfo());
    } catch (e) {
      debugPrint('Loading saved photo failed: $e');
      if (token == _reviewLoad) {
        message = 'Could not load saved photo. Please retry.';
      }
    } finally {
      if (token == _reviewLoad) {
        reviewLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> commitReviewEdits() async {
    final photo = selected;
    if (photo == null) return;
    final previous = original;
    final copied = message == 'Selected copy saved to Photos';
    final target = await host.replacementTarget(photo) ?? reviewAssetId;
    if (copied && target != null) {
      final cached = _libraryCache.values.toList();
      _libraryCache.clear();
      for (final old in cached) {
        if (old != photo && old != previous) await _release(old);
      }
      libraryPhotos.clear();
      libraryPhotos.add(LibraryPhoto(id: target, title: 'Saved photo'));
      _libraryIndex = 0;
      _libraryHasMore = true;
      _historyReviewId = null;
    }
    original = photo;
    if (!copied &&
        _historyReviewId != null &&
        _savedCaptures.containsKey(_historyReviewId)) {
      _savedCaptures[_historyReviewId!] = photo;
      await _persistHistory();
    }
    if (previous != null &&
        !history.contains(previous) &&
        !_savedCaptures.containsValue(previous) &&
        !importedPhotos.contains(previous)) {
      await _release(previous);
    }
    selectedTreatment = 'original';
    styled = false;
    if (_libraryIndex >= 0) _libraryCache[_libraryIndex] = photo;
    reviewAssetId = target;
    reviewInfo = null;
    photoAnalysis = null;
    notifyListeners();
    unawaited(refreshReviewInfo());
  }

  Future<void> applyStyle() async {
    if (busy || original == null) return;
    final source = original!;
    final revision = ++_reviewRevision;
    busy = true;
    notifyListeners();
    try {
      final result = await _renderStyle(source);
      if (_disposed ||
          !reviewing ||
          original?.id != source.id ||
          revision != _reviewRevision) {
        await _release(result);
        return;
      }
      await _releaseVariant();
      selected = result;
      styled = true;
      selectedTreatment = 'styled';
      message = null;
    } catch (e) {
      debugPrint('Styling photo failed: $e');
      message = 'Could not style photo. Please retry.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<PhotoHandle> _renderStyle(PhotoHandle source) async {
    String? markPath;
    if (watermark) {
      final bytes = await rootBundle.load(
        'assets/branding/dali-cam-watermark.png',
      );
      final file = File('${Directory.systemTemp.path}/dali-watermark.png');
      await file.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
      markPath = file.path;
    }
    final selectedStyle = style;
    if (beautifier != 'off' || effectiveDepth > 0) {
      final settings = captureTreatments[captureTreatment];
      return host.renderEffects(
        source,
        jsonEncode({
          'version': 1,
          'treatment': captureTreatment,
          'strength': settings?['strength'] ?? 0,
          'flags': settings?['flags'] ?? {},
          'filter': PhotoStyle.fields
              .map((field) => selectedStyle.value(field).toDouble())
              .toList(),
          'depth': effectiveDepth,
          if (focusX != null && focusY != null)
            'focus': {'x': focusX, 'y': focusY},
          'watermarkPath': ?markPath,
        }),
      );
    }
    return host.renderFilter(
      source,
      selectedStyle.matrix,
      PhotoStyle.fields
          .map((field) => selectedStyle.value(field).toDouble())
          .toList(),
      markPath,
    );
  }

  Future<void> _analyzeStill() async {
    final source = original;
    final revision = _reviewRevision;
    photoAnalysis = null;
    analysisError = null;
    if (source == null) return;
    try {
      final result =
          jsonDecode(await host.analyzePhoto(source)) as Map<String, dynamic>;
      if (reviewing &&
          revision == _reviewRevision &&
          original?.id == source.id &&
          result['sourceId'] == source.id) {
        if (result['imageWidth'] != null) {
          final measured = NativeFrame(result);
          if (measured.poseAnalysis != null) {
            result['poseAnalysis'] = measured.poseAnalysis!.toJson();
          }
          result['issues'] = engine
              .issues(
                measured.measurements,
                includePosture: true,
                posePackage: coachingPackage,
              )
              .where(
                (issue) =>
                    !(issue.type == 'face_missing' &&
                        result['faceStatus'] != 'valid'),
              )
              .map(
                (issue) => {
                  'type': issue.type,
                  'instruction': issue.instruction,
                  'recipient': issue.recipient,
                  'severity': issue.severity,
                },
              )
              .toList();
        }
        photoAnalysis = result;
      }
    } catch (error) {
      if (reviewing &&
          revision == _reviewRevision &&
          original?.id == source.id) {
        debugPrint('Photo analysis failed: $error');
        analysisError = 'Photo analysis unavailable.';
      }
    }
    notifyListeners();
  }

  void requestReviewTreatment(String treatment) {
    reviewTreatment = treatment;
    _reviewRevision++;
    _reviewUpdate?.cancel();
    final sourceId = original?.id;
    final revision = _reviewRevision;
    void update() {
      if (_disposed ||
          !reviewing ||
          original?.id != sourceId ||
          revision != _reviewRevision) {
        return;
      }
      if (busy) {
        _reviewUpdate = Timer(const Duration(milliseconds: 200), update);
        return;
      }
      unawaited(applyTreatment(treatment));
    }

    _reviewUpdate = Timer(const Duration(milliseconds: 200), update);
    unawaited(persistSettings());
  }

  String get autoReviewTreatment =>
      photoAnalysis?['faceStatus'] == 'valid' &&
          photoAnalysis?['faces'] is List &&
          (photoAnalysis!['faces'] as List).isNotEmpty
      ? 'portrait'
      : 'enhance';

  Future<void> autoEnhanceReview() async {
    if (busy || original == null) return;
    _reviewUpdate?.cancel();
    _reviewRevision++;
    if (!await prepareReviewEdit(analyze: true)) return;
    await applyTreatment(autoReviewTreatment, strength: 3, flags: {});
  }

  Future<void> applyTreatment(
    String treatment, {
    int? strength,
    Map<String, bool>? flags,
  }) async {
    if (busy || original == null) return;
    final source = original!;
    final revision = _reviewRevision;
    busy = true;
    notifyListeners();
    try {
      final settings = reviewTreatments[treatment];
      final result = await host.renderEffects(
        source,
        jsonEncode({
          'version': 1,
          'treatment': treatment,
          'strength': strength ?? settings?['strength'] ?? 0,
          'flags': flags ?? settings?['flags'] ?? {},
        }),
      );
      if (_disposed ||
          original?.id != source.id ||
          revision != _reviewRevision) {
        await _release(result);
        return;
      }
      await _releaseVariant();
      selected = result;
      selectedTreatment = treatment;
      styled = false;
      message = null;
    } catch (error) {
      debugPrint('Preparing photo version failed: $error');
      message = 'Could not prepare this version. Please retry.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void setCoachingPackage(PosePackageId value) {
    coachingPackage = value;
    final analysis = photoAnalysis;
    if (analysis != null && analysis['imageWidth'] != null) {
      analysis['issues'] = engine
          .issues(
            NativeFrame(analysis).measurements,
            includePosture: true,
            posePackage: value,
          )
          .where(
            (issue) =>
                !(issue.type == 'face_missing' &&
                    analysis['faceStatus'] != 'valid'),
          )
          .map(
            (issue) => {
              'type': issue.type,
              'instruction': issue.instruction,
              'recipient': issue.recipient,
              'severity': issue.severity,
            },
          )
          .toList();
    }
    persistSettings();
  }

  Future<void> _release(PhotoHandle photo) async {
    try {
      await host.releasePhoto(photo);
    } catch (_) {
      /* Retain on cleanup failure. */
    }
  }

  Future<void> _releaseStandaloneOriginal() async {
    final photo = original;
    if (photo != null &&
        !photo.unsaved &&
        !history.contains(photo) &&
        !_savedCaptures.containsValue(photo) &&
        !importedPhotos.contains(photo) &&
        !_libraryCache.containsValue(photo)) {
      await _release(photo);
    }
  }

  Future<void> _releaseVariant() async {
    final photo = selected;
    if (photo != null &&
        photo.id != original?.id &&
        !history.any((p) => p.id == photo.id) &&
        !_savedCaptures.containsValue(photo) &&
        !importedPhotos.any((p) => p.id == photo.id)) {
      await _release(photo);
    }
  }

  Future<void> _clearImportedPhotos() async {
    final previous = List<PhotoHandle>.of(importedPhotos);
    importedPhotos.clear();
    for (final photo in previous) {
      await _release(photo);
    }
  }

  bool _privatePhotoHistoryRestored = true;

  Future<void> _loadPreferences() async {
    _privatePhotoHistoryRestored = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final returningInstall =
          prefs.containsKey('watermarkOwnerId') ||
          prefs.containsKey('welcomeSeen') ||
          prefs.containsKey('photoOutputSettingsVersion');
      final savedCompactLayout = prefs.getBool('compactCoachEnabled');
      compactCoachEnabled = savedCompactLayout ?? !returningInstall;
      if (savedCompactLayout == null) {
        await prefs.setBool('compactCoachEnabled', compactCoachEnabled);
      }
      await _loadPhotoOutputPreferences(prefs);
      final savedOwnerId = prefs.getString('watermarkOwnerId');
      if (savedOwnerId != null &&
          RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(savedOwnerId)) {
        watermarkOwnerId = savedOwnerId;
      } else {
        await prefs.setString('watermarkOwnerId', watermarkOwnerId);
      }
      final savedPublicId = prefs.getString('watermarkPublicId') ?? '';
      watermarkPublicId =
          RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{2,39}$').hasMatch(savedPublicId)
          ? savedPublicId
          : '';
      timerSeconds = [0, 3, 5, 10].contains(prefs.getInt('timerSeconds'))
          ? prefs.getInt('timerSeconds')!
          : 0;
      final pendingRecipe =
          jsonDecode(prefs.getString('pendingCaptureRecipe') ?? '{}') as Map;
      _pendingCaptureId = pendingRecipe['id'] as String?;
      _pendingCaptureRecipe = pendingRecipe['recipe'] as String?;
      longPress = prefs.getString('longPress') ?? 'burst';
      shutterSound = prefs.getBool('shutterSound') ?? true;
      voicePhrase = prefs.getString('voicePhrase') ?? '';
      voicePreferred = prefs.getBool('voicePreferred') ?? false;
      guidesEnabled = prefs.getBool('guidesEnabled') ?? false;
      compactCoachActive = prefs.getBool('compactCoachActive') ?? true;
      final savedFilterValue = prefs.getString('filter') ?? 'auto';
      final savedFilter = savedFilterValue == 'blueSky'
          ? 'natural'
          : savedFilterValue;
      final savedFilterMode = prefs.getString('filterMode');
      filterMode = savedFilterMode == 'custom' ? 'custom' : 'auto';
      filter =
          [
            'auto',
            'off',
            'custom',
            ...(catalog.data['filters'] as Map).keys,
          ].contains(savedFilter)
          ? savedFilter
          : 'off';
      if (savedFilter == 'off') {
        filterMode = savedFilterMode == 'custom' ? 'custom' : 'auto';
      }
      filterSource = filterEnabled && filterMode == 'auto'
          ? ShootingSettingSource.modeDefault
          : ShootingSettingSource.userOverride;
      final storedCustomFilter = prefs.getString('customFilter');
      final savedCustomFilter = storedCustomFilter == 'blueSky'
          ? 'natural'
          : storedCustomFilter;
      if (savedCustomFilter != null &&
          [
            'custom',
            ...(catalog.data['filters'] as Map).keys,
          ].contains(savedCustomFilter)) {
        customFilter = savedCustomFilter;
      }
      final savedBeauty = prefs.getString('beautifier');
      final savedBeautifierMode = prefs.getString('beautifierMode');
      beautifierMode = savedBeautifierMode == 'custom' ? 'custom' : 'auto';
      beautifier = ['auto', 'custom', 'off'].contains(savedBeauty)
          ? savedBeauty!
          : 'off';
      if (beautifier == 'off') {
        beautifierMode = savedBeautifierMode == 'custom' ? 'custom' : 'auto';
      }
      beautifierSource = beautifierEnabled && beautifierMode == 'auto'
          ? ShootingSettingSource.modeDefault
          : ShootingSettingSource.userOverride;
      customBeautifier = prefs.getString('customBeautifier') ?? 'portrait';
      if (!captureTreatments.containsKey(customBeautifier)) {
        customBeautifier = 'portrait';
      }
      reviewTreatment = prefs.getString('reviewTreatment') ?? 'enhance';
      final savedPackage = prefs.getString('coachingPackage');
      coachingPackage =
          PosePackageId.values
              .where((value) => value.name == savedPackage)
              .firstOrNull ??
          PosePackageId.neutral;
      if (!reviewTreatments.containsKey(reviewTreatment)) {
        reviewTreatment = 'enhance';
      }
      depthLevel = 0; // Native depth is a session setting.
      for (final entry in {
        'captureTreatments': captureTreatments,
        'reviewTreatments': reviewTreatments,
      }.entries) {
        final saved = jsonDecode(prefs.getString(entry.key) ?? '{}') as Map;
        for (final key in entry.value.keys) {
          final profile = saved[key];
          if (profile is Map) {
            entry.value[key] = {
              'preset': profile['preset'] as String? ?? 'Custom',
              'strength': ((profile['strength'] as num?)?.toInt() ?? 0).clamp(
                0,
                5,
              ),
              'flags': Map<String, bool>.from(profile['flags'] as Map? ?? {}),
            };
          }
        }
      }
      final styleData =
          jsonDecode(prefs.getString('customStyle') ?? '{}') as Map;
      customStyle = styleData.map(
        (k, v) => MapEntry(k as String, (v as num).toInt()),
      );
      customStyle['blueSky'] = 0;
      final photoDirectory = Platform.isIOS
          ? await const MethodChannel(
              'dali/photo-storage',
            ).invokeMethod<String>('directory')
          : null;
      for (final data
          in jsonDecode(prefs.getString('history') ?? '[]') as List) {
        final restoredPath = restorePrivatePhotoPath(
          data['path'] as String,
          photoDirectory,
        );
        if (File(restoredPath).existsSync()) {
          if (data['saved'] case final Map saved) {
            final savedPath = restorePrivatePhotoPath(
              saved['path'] as String,
              photoDirectory,
            );
            if (File(savedPath).existsSync()) {
              _savedCaptures[data['id'] as String] = PhotoHandle(
                path: savedPath,
                id: saved['id'] as String,
                unsaved: false,
                mimeType: saved['mimeType'] as String?,
              );
            }
          }
          history.add(
            PhotoHandle(
              path: restoredPath,
              id: data['id'] as String,
              unsaved: data['unsaved'] == true,
              mimeType: data['mimeType'] as String?,
            ),
          );
        }
      }
      _privatePhotoHistoryRestored = true;
      await host.setVoicePhrase(voicePhrase);
    } catch (e) {
      debugPrint('Restoring settings failed: $e');
      message = 'Saved settings could not be restored. Review your settings.';
    }
  }

  Future<void> _loadPhotoOutputPreferences(SharedPreferences prefs) async {
    final migrated = prefs.getInt('photoOutputSettingsVersion') == 1;
    if (migrated) {
      watermark = prefs.getBool('watermark') ?? false;
      saveCaptureDebug = prefs.getBool('saveCaptureDebug') ?? false;
      photoLocationEnabled = prefs.getBool('photoLocationEnabled') ?? false;
      hiddenWatermarkMode = prefs.getString('hiddenWatermarkMode') ?? 'off';
      photoOutputReviewPending =
          prefs.getBool('photoOutputReviewPending') ?? false;
    } else {
      // Older releases wrote an owner ID on their first launch, and also
      // persisted their defaults whenever any settings changed.
      final existingInstall = [
        'watermarkOwnerId',
        'watermarkRemoved',
        'watermarkLifetimeUnlocked',
        'watermark',
        'hiddenWatermarkMode',
        'saveCaptureDebug',
        'photoLocationEnabled',
        'photoLocationPermissionRequested',
        'history',
      ].any(prefs.containsKey);
      if (existingInstall) {
        watermark =
            prefs.getBool('watermarkRemoved') != true &&
            !watermarkUnlocked &&
            (prefs.getBool('watermark') ?? true);
        hiddenWatermarkMode = watermarkUnlocked
            ? prefs.getString('hiddenWatermarkMode') ?? 'both'
            : 'off';
        saveCaptureDebug = prefs.getBool('saveCaptureDebug') ?? true;
        photoLocationEnabled = prefs.getBool('photoLocationEnabled') ?? true;
        photoOutputReviewPending = true;
      }
      await prefs.setBool('watermark', watermark);
      await prefs.setString('hiddenWatermarkMode', hiddenWatermarkMode);
      await prefs.setBool('saveCaptureDebug', saveCaptureDebug);
      await prefs.setBool('photoLocationEnabled', photoLocationEnabled);
      await prefs.setBool('photoOutputReviewPending', photoOutputReviewPending);
      await prefs.setInt('photoOutputSettingsVersion', 1);
    }
    if (!['both', 'pixels', 'metadata', 'off'].contains(hiddenWatermarkMode)) {
      hiddenWatermarkMode = 'off';
    }
  }

  Future<void> persistSettings() async {
    notifyListeners();
    if (!livePreviewEnabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('timerSeconds', timerSeconds);
      await prefs.setString('longPress', longPress);
      await prefs.setBool('shutterSound', shutterSound);
      await prefs.setBool('photoLocationEnabled', photoLocationEnabled);
      await prefs.setBool('saveCaptureDebug', saveCaptureDebug);
      await prefs.setString('hiddenWatermarkMode', hiddenWatermarkMode);
      await prefs.setString('watermarkOwnerId', watermarkOwnerId);
      await prefs.setString('watermarkPublicId', watermarkPublicId);
      await prefs.setString('filter', filter);
      await prefs.setString('filterMode', filterMode);
      await prefs.setString('customFilter', customFilter);
      await prefs.setString('voicePhrase', voicePhrase);
      await prefs.setBool('voicePreferred', voicePreferred);
      await prefs.setBool('guidesEnabled', guidesEnabled);
      await prefs.setBool('compactCoachEnabled', compactCoachEnabled);
      await prefs.setBool('compactCoachActive', compactCoachActive);
      await prefs.setBool('watermark', watermark);
      await prefs.setString('customStyle', jsonEncode(customStyle));
      await prefs.setString('beautifier', beautifier);
      await prefs.setString('beautifierMode', beautifierMode);
      await prefs.setString('customBeautifier', customBeautifier);
      await prefs.setString('reviewTreatment', reviewTreatment);
      await prefs.setString('coachingPackage', coachingPackage.name);

      await prefs.setString('captureTreatments', jsonEncode(captureTreatments));
      await prefs.setString('reviewTreatments', jsonEncode(reviewTreatments));
      await host.setVoicePhrase(voicePhrase);
    } catch (e) {
      debugPrint('Saving settings failed: $e');
      message = 'Could not save settings. Please retry.';
      notifyListeners();
    }
  }

  Future<void> _persistHistory() async {
    // Commit the retained list before removing private saved copies.
    final keep = history.where((p) => p.unsaved).toList();
    keep.addAll(history.where((p) => !p.unsaved).take(25));
    if (livePreviewEnabled) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'pendingCaptureRecipe',
          jsonEncode({
            'id': _pendingCaptureId,
            'recipe': _pendingCaptureRecipe,
          }),
        );
        final saved = await prefs.setString(
          'history',
          jsonEncode(
            keep
                .map(
                  (p) => {
                    'path': p.path,
                    'id': p.id,
                    'unsaved': p.unsaved,
                    'mimeType': p.mimeType,
                    if (_savedCaptures[p.id] case final saved?)
                      'saved': {
                        'path': saved.path,
                        'id': saved.id,
                        'mimeType': saved.mimeType,
                      },
                  },
                )
                .toList(),
          ),
        );
        if (!saved) return;
      } catch (_) {
        return;
      }
    }
    final dropped = history.where((p) => !keep.contains(p)).toList();
    history
      ..clear()
      ..addAll(keep);
    for (final photo in dropped) {
      final saved = _savedCaptures.remove(photo.id);
      if (saved != null && saved.id != photo.id) await _release(saved);
      await _release(photo);
    }
  }

  void choose(CatalogEntry? entry) {
    _resetCompactCoach();
    cancelSequence();
    guidanceDetail = '';
    contextualGuidance = null;
    guidance = CatalogSession(entry, catalog);
    engine.reset();
    advice =
        guidance.advice ??
        const Advice(
          type: 'waiting',
          recipient: 'Camera',
          instruction: 'Frame your scene. Take a photo when you are ready.',
          tone: AdviceTone.waiting,
        );
    notifyListeners();
  }

  void adjacentReference(int offset) {
    final item = guidance.entry;
    if (item == null) return;
    final entries = catalog.entries
        .where(
          (entry) => entry.kind == item.kind && entry.package == item.package,
        )
        .toList();
    final index = entries.indexWhere((entry) => entry.id == item.id);
    choose(entries[(index + offset + entries.length) % entries.length]);
  }

  bool get canAdvanceGuidance =>
      guidance.isActive &&
      !guidance.complete &&
      advice.type == guidance.advice?.type;

  void next() {
    if (!canAdvanceGuidance) return;
    _resetCompactCoach();
    guidance.advance();
    engine.reset();
    advice = guidance.advice ?? advice;
    notifyListeners();
  }

  Future<void> _control(
    Future<CameraSnapshot> Function(CameraSnapshot) action,
  ) async {
    final current = snapshot;
    if (current == null || busy || controlBusy || starting) return;
    controlBusy = true;
    notifyListeners();
    try {
      final result = await action(current);
      if (foreground && snapshot?.configurationId == result.configurationId) {
        snapshot = result;
      }
    } catch (e) {
      debugPrint('Camera control failed: $e');
      message = 'Camera adjustment unavailable. Please retry.';
    } finally {
      controlBusy = false;
      notifyListeners();
    }
  }

  Future<void> controls(double ev, bool locked) => _control(
    (current) => host.setControls(current.configurationId, ev, locked),
  );
  Future<void> zoom(double value) async {
    final initial = snapshot;
    final minimum = initial?.minimumZoom;
    final maximum = initial?.maximumZoom;
    if (initial == null ||
        minimum == null ||
        maximum == null ||
        busy ||
        starting ||
        reviewing ||
        (controlBusy && !_zoomRequestActive) ||
        !value.isFinite) {
      return;
    }
    _pendingZoom = value.clamp(minimum, maximum).toDouble();
    if (_zoomRequestActive) return;
    _zoomRequestActive = true;
    controlBusy = true;
    notifyListeners();
    try {
      while (_pendingZoom != null) {
        final requested = _pendingZoom!;
        _pendingZoom = null;
        final current = snapshot;
        if (current == null || busy || starting || reviewing) break;
        try {
          final result = await host.setZoom(current.configurationId, requested);
          if (foreground &&
              snapshot?.configurationId == result.configurationId) {
            snapshot = result;
          }
        } catch (e) {
          debugPrint('Camera zoom failed: $e');
          message = 'Zoom unavailable. Please retry.';
          _pendingZoom = null;
        }
        notifyListeners();
      }
    } finally {
      _zoomRequestActive = false;
      controlBusy = false;
      notifyListeners();
    }
  }

  Future<void> meter(double x, double y) async {
    if (snapshot?.supportsTap != true || controlBusy || busy || reviewing) {
      return;
    }
    focusX = x.clamp(0, 1);
    focusY = y.clamp(0, 1);
    focusSource = ShootingSettingSource.userOverride;
    _shootingModeRequestGeneration++;
    _nativeShootingModeRequestKey = null;
    nativeShootingModeResult = null;
    nativeShootingModeError = null;
    if (effectiveDepth > 0) _depthFocusIsAutomatic = false;
    _focusIndicator?.cancel();
    if (!manualWorkspace) {
      _focusIndicator = Timer(const Duration(seconds: 2), () {
        if (!_disposed && !manualWorkspace) {
          focusX = null;
          focusY = null;
          notifyListeners();
        }
      });
    }
    await _control(
      (current) => host.meter(current.configurationId, x, y, manualWorkspace),
    );
  }

  Future<void> manual(double seconds, double iso) => _control(
    (current) =>
        host.setManualExposure(current.configurationId, seconds, iso, false),
  );
  void setLinkedISO(bool value) {
    linkedISO = value;
    linkedExposureProduct =
        (snapshot?.currentISO ?? 100) * (snapshot?.currentShutter ?? 1 / 125);
    linkedEV = 0;
    notifyListeners();
  }

  Future<void> enableManualExposure() {
    final seconds = snapshot?.currentShutter ?? 1 / 125;
    final iso = snapshot?.currentISO ?? 100;
    linkedExposureProduct = seconds * iso;
    linkedEV = 0;
    return manual(seconds, iso);
  }

  Future<void> changeShutter(double seconds) {
    if (!linkedISO) {
      linkedEV = 0;
      linkedExposureProduct = seconds * (snapshot?.currentISO ?? 100);
    }
    return manual(
      seconds,
      linkedISO
          ? (linkedExposureProduct / seconds * math.pow(2, linkedEV))
                .clamp(snapshot!.minimumISO!, snapshot!.maximumISO!)
                .toDouble()
          : snapshot?.currentISO ?? 100,
    );
  }

  Future<void> changeISO(double iso) {
    linkedExposureProduct = iso * (snapshot?.currentShutter ?? 1 / 125);
    linkedEV = 0;
    return manual(snapshot?.currentShutter ?? 1 / 125, iso);
  }

  Future<void> changeLinkedEV(double ev) {
    linkedEV = ev;
    final seconds = snapshot?.currentShutter ?? 1 / 125;
    return manual(
      seconds,
      (linkedExposureProduct / seconds * math.pow(2, ev))
          .clamp(snapshot!.minimumISO!, snapshot!.maximumISO!)
          .toDouble(),
    );
  }

  Future<void> enterManual() async {
    await returnAuto(stayInManual: true);
    await updateDepthPreview();
  }

  Future<void> setDepth(int value) async {
    depthSource = ShootingSettingSource.userOverride;
    depthLevel = value.clamp(0, 5);
    if (depthLevel > 0 && (focusX == null || focusY == null)) {
      _depthFocusIsAutomatic = true;
      _setAutomaticDepthFocus();
    } else if (depthLevel == 0 && _depthFocusIsAutomatic) {
      focusX = null;
      focusY = null;
      _depthFocusIsAutomatic = false;
    }
    notifyListeners();
    await updateDepthPreview();
  }

  void _setAutomaticDepthFocus() {
    final faces = lastFrame?['faces'] as List? ?? const [];
    final face = faces.whereType<Map>().firstOrNull;
    if (face != null) {
      focusX =
          ((face['x'] as num).toDouble() +
                  (face['width'] as num).toDouble() / 2)
              .clamp(0.0, 1.0);
      focusY =
          ((face['y'] as num).toDouble() +
                  (face['height'] as num).toDouble() / 2)
              .clamp(0.0, 1.0);
    } else {
      focusX = .5;
      focusY = .5;
    }
  }

  Future<void> returnAuto({bool stayInManual = false}) async {
    await _control(
      (current) => host.setManualExposure(
        current.configurationId,
        null,
        null,
        !stayInManual,
      ),
    );
    if (snapshot?.manualExposure != true) {
      linkedISO = false;
      linkedEV = 0;
      manualWorkspace = stayInManual;
      if (!stayInManual) {
        depthSource = ShootingSettingSource.modeDefault;
        focusSource = ShootingSettingSource.modeDefault;
        focusX = null;
        focusY = null;
        if (_modeDefaultsApplied) {
          depthLevel = activeShootingRecipe.blurLevel;
          _modeDepthActive = true;
          _depthFocusIsAutomatic = depthLevel > 0;
          if (_depthFocusIsAutomatic) _setAutomaticDepthFocus();
        } else {
          _modeDepthActive = false;
          depthLevel = 0;
          _depthFocusIsAutomatic = false;
        }
      }
    }
    await updateDepthPreview();
    notifyListeners();
  }

  Future<void> setVoice(bool value) async {
    voicePreferred = value;
    if (!value) {
      voice = false;
      voiceNotice = null;
      voiceStatus = 'Off';
    }
    notifyListeners();
    await persistSettings();
    await _resumeVoice();
  }

  Future<void> _resumeVoice() async {
    final request = ++_voiceRequest;
    final value = voicePreferred && foreground && !reviewing;
    try {
      final listening = await host.setVoiceEnabled(value);
      if (request != _voiceRequest) return;
      voice = listening && voicePreferred && foreground && !reviewing;
      voiceStatus = voice
          ? 'Listening on device'
          : value
          ? 'Unavailable on this phone'
          : 'Off';
      if (value && !voice) {
        voiceNotice = 'On-device voice shutter is unavailable on this phone.';
      } else {
        voiceNotice = null;
      }
    } catch (e) {
      if (request != _voiceRequest) return;
      voice = false;
      if (e is PlatformException && e.code == 'voice_paused') {
        voiceStatus = 'Paused';
        voiceNotice = null;
      } else {
        debugPrint('Voice shutter startup failed: $e');
        voiceNotice =
            'Voice shutter could not start. Try turning it on again. '
            'You can still use the shutter button.';
        voiceStatus = 'Voice shutter unavailable';
      }
    }
    notifyListeners();
  }

  @override
  void analysis(String json) {
    if (reviewing || !foreground || snapshot == null) return;
    try {
      final data = jsonDecode(json) as Map<String, dynamic>;
      if (data['configurationId'] != snapshot!.configurationId) return;
      final packet = NativeFrame(data);
      analysisNotice = null;
      lastFrame = data;
      if (_modeDefaultsApplied &&
          focusSource == ShootingSettingSource.modeDefault &&
          (nativeShootingModeResult == null ||
              nativeShootingModeResult!.fallbackReason?.startsWith(
                    'Waiting for a detected subject',
                  ) ==
                  true)) {
        unawaited(_applyNativeShootingMode());
      }
      if (effectiveDepth > 0 && _depthFocusIsAutomatic) {
        _setAutomaticDepthFocus();
      }
      unawaited(updateDepthPreview());
      aspectRatio = packet.aspectRatio;
      var signals = packet.situationSignals;
      signals = signals.withSubjectMotion(
        subjectMotionTracker.update(signals, packet.frame.timestamp),
      );
      if (guidedShot case final session?) {
        final issues = engine
            .issues(packet.measurements, includePosture: false)
            .where(
              (issue) =>
                  !(issue.type == 'face_missing' &&
                      data['faceStatus'] == 'unavailable'),
            )
            .toList();
        _updateCompactCoach(packet, session.prioritize(issues));
        notifyListeners();
        return;
      }
      if (shootingMode == PhotographicSituation.auto &&
          !busy &&
          !sequenceActive &&
          !guidance.isActive) {
        final previous = activeSituation;
        situationClassifier.update(signals);
        if (previous != activeSituation) {
          cancelSequence();
          guidance = CatalogSession(null, catalog);
          engine.reset();
          landscapeInstruments.reset();
          landscapeCreativeCoach.reset();
          _refreshAppliedModeDefaults();
        }
      }
      if (!isCoachingActive) {
        _resetCompactCoach();
        notifyListeners();
        return;
      }
      guidanceDetail = '';
      if (activeSituation == PhotographicSituation.landscape) {
        landscapeInstruments.update(
          signals,
          backgroundLuminance: packet.frame.luminance.value?.background,
        );
        if (guidance.entry?.kind == 'landscape') {
          contextualGuidance = null;
          advice = guidance.advice!;
          guidanceDetail = guidance.complete
              ? 'The composition sequence is complete.'
              : 'Composition step ${guidance.index + 1} of ${guidance.cues.length}.';
        } else {
          contextualGuidance = landscapeCreativeCoach.update(signals);
          guidanceDetail = contextualGuidance!.detail;
          advice = contextualGuidance!.advice;
        }
      } else {
        contextualGuidance = activeSituation.supportsPoseGuidance
            ? null
            : situationGuidance(activeSituation, signals);
      }
      if (activeSituation != PhotographicSituation.landscape &&
          !activeSituation.showsPersonOverlay) {
        guidanceDetail = contextualGuidance!.detail;
        advice = contextualGuidance!.advice;
      } else if (activeSituation != PhotographicSituation.landscape &&
          data['peopleStatus'] == 'unavailable') {
        advice = const Advice(
          type: 'detector_unavailable',
          recipient: 'Camera',
          instruction: 'Detection unavailable. You can still take a photo.',
          tone: AdviceTone.waiting,
        );
      } else if (activeSituation != PhotographicSituation.landscape) {
        final measures = packet.measurements;
        final issues = engine
            .issues(measures, includePosture: false)
            .where(
              (issue) =>
                  !(issue.type == 'face_missing' &&
                      data['faceStatus'] == 'unavailable'),
            )
            .toList();
        final prioritizedIssues = guidance.prioritize(issues);
        _updateCompactCoach(packet, prioritizedIssues);
        advice = engine.selectAdvice(
          prioritizedIssues,
          fallback: guidance.advice,
          minimumAdviceSeconds:
              activeSituation == PhotographicSituation.portrait ? 3.0 : 1.5,
        );
      }
      if (activeSituation.supportsPoseGuidance) {
        guidanceDetail = advice.recipient == 'Photographer'
            ? 'Adjust the camera position or framing.'
            : advice.recipient == 'Subject'
            ? 'Ask the subject to make this adjustment.'
            : 'Dali is analyzing the live camera view.';
      }
      if (log.isEmpty || log.last['instruction'] != advice.instruction) {
        log.add({
          'time': DateTime.now().toIso8601String(),
          'instruction': advice.instruction,
          'type': advice.type,
        });
        if (log.length > 200) log.removeAt(0);
      }
      notifyListeners();
    } catch (e) {
      _resetCompactCoach();
      debugPrint('Live analysis failed: $e');
      analysisNotice = 'Live coaching is temporarily unavailable.';
      notifyListeners();
    }
  }

  @override
  void state(CameraSnapshot value) {
    if (!reviewing &&
        foreground &&
        !starting &&
        snapshot?.configurationId == value.configurationId) {
      snapshot = value;
      aspectRatio = value.aspectRatio;
      notifyListeners();
    }
  }

  @override
  void error(String code, String value) {
    debugPrint('Camera event $code: $value');
    if (code == 'analysis') {
      _resetCompactCoach();
      analysisNotice = 'Live coaching is temporarily unavailable.';
    } else if (code == 'speech') {
      if (!voicePreferred) return;
      voice = false;
      voiceNotice =
          'Voice shutter is unavailable. You can still use the shutter button.';
    } else if (code == 'recovery') {
      message =
          'Photo recovery needs attention. Save this photo before closing Dali Cam.';
    } else {
      message = 'A camera feature is temporarily unavailable.';
    }
    notifyListeners();
  }

  @override
  void voiceShutter() {
    if (voicePreferred && canCapture) requestShutter();
  }

  @override
  void voiceState(bool listening, String status) {
    voice = listening && voicePreferred && foreground && !reviewing;
    if (!voicePreferred) {
      voiceStatus = 'Off';
      return;
    }
    voiceStatus = status;
    if (voice) {
      voiceNotice = null;
    } else if (foreground &&
        !reviewing &&
        status.startsWith('Voice shutter unavailable')) {
      voiceNotice =
          'Voice shutter is unavailable. You can still use the shutter button.';
    }
    notifyListeners();
  }

  Future<void> updateDepthPreview() async {
    final current = snapshot;
    if (_depthUpdating ||
        current == null ||
        reviewing ||
        lastFrame?['configurationId'] != current.configurationId) {
      return;
    }
    _depthUpdating = true;
    try {
      Map? subject;
      final people = lastFrame?['people'] as List? ?? [];
      final faces = lastFrame?['faces'] as List? ?? [];
      final candidates = [
        ...people.whereType<Map>(),
        if (lastFrame?['salientObject'] is Map)
          lastFrame!['salientObject'] as Map,
        ...faces.whereType<Map>(),
      ];
      if (focusX != null && focusY != null) {
        subject = candidates
            .where(
              (r) =>
                  focusX! >= (r['x'] as num) - .04 &&
                  focusX! <= (r['x'] as num) + (r['width'] as num) + .04 &&
                  focusY! >= (r['y'] as num) - .04 &&
                  focusY! <= (r['y'] as num) + (r['height'] as num) + .04,
            )
            .firstOrNull;
      }
      final focused = subject != null;
      subject ??= people.whereType<Map>().firstOrNull;
      final faceOnly = subject == null && faces.isNotEmpty;
      subject ??= faces.whereType<Map>().firstOrNull;
      Map<String, double>? rect;
      if (subject != null) {
        final x = (subject['x'] as num).toDouble();
        final y = (subject['y'] as num).toDouble();
        final w = (subject['width'] as num).toDouble();
        final h = (subject['height'] as num).toDouble();
        final dx = focused
            ? .22
            : faceOnly
            ? 1.1
            : .16;
        final dy = focused
            ? .18
            : faceOnly
            ? .45
            : .10;
        final left = (x - w * dx).clamp(0.0, 1.0);
        final top = (y - h * dy).clamp(0.0, 1.0);
        final right = (x + w * (faceOnly ? 2.1 : 1 + dx)).clamp(left, 1.0);
        final bottom = (y + h * (faceOnly ? 4.25 : 1 + dy)).clamp(top, 1.0);
        rect = {
          'x': left,
          'y': top,
          'width': right - left,
          'height': bottom - top,
        };
      } else if (focusX != null && focusY != null) {
        final left = (focusX! - .18).clamp(0.0, 1.0);
        final top = (focusY! - .24).clamp(0.0, 1.0);
        rect = {
          'x': left,
          'y': top,
          'width': .36.clamp(0.0, 1 - left),
          'height': .48.clamp(0.0, 1 - top),
        };
      }
      if (rect != null) {
        rect['focusX'] = focusX ?? .5;
        rect['focusY'] = focusY ?? .5;
      }
      await host.setDepthPreview(
        current.configurationId,
        effectiveDepth,
        rect == null ? null : jsonEncode(rect),
      );
    } catch (_) {
      // Saved-photo processing remains available when a preview backend fails.
    } finally {
      _depthUpdating = false;
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _resetCompactCoach();
    _voiceRequest++;
    cancelSequence();
    _capturePreviewTimer?.cancel();
    _reviewUpdate?.cancel();
    _focusIndicator?.cancel();
    watermarkEntitlement.removeListener(_watermarkEntitlementChanged);
    if (_ownsWatermarkEntitlement) watermarkEntitlement.dispose();
    _disposed = true;
    ++_reviewLoad;
    unawaited(
      _releaseVariant()
          .then((_) => _releaseStandaloneOriginal())
          .then((_) => _clearImportedPhotos())
          .then((_) => _clearLibraryPhotos()),
    );
    CameraEvents.setUp(null);
    super.dispose();
  }
}
