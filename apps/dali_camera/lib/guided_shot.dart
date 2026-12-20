import 'package:dali_camera_core/dali_camera_core.dart';

/// A manually advanced reference session. It never changes shooting settings.
class GuidedShotSession {
  GuidedShotSession(this.entry, SharedCatalog catalog)
    : _catalogSession = CatalogSession(entry, catalog);

  static const supportedKeys = {
    'pose:M1',
    'pose:F1',
    'pose:M4',
    'landscape:MT1',
  };

  static bool supports(CatalogEntry entry) => supportedKeys.contains(entry.key);

  final CatalogEntry entry;
  final CatalogSession _catalogSession;
  int index = 0;
  int confirmedSteps = 0;
  int skippedSteps = 0;

  // The four pilot references are vertical photographs. Use the actual
  // composition in each example rather than a generic pose description.
  late final List<GuidedStep> steps = List.unmodifiable(switch (entry.key) {
    'pose:M1' => [
      const GuidedStep(
        'Hold the phone upright at the person’s eye level.',
        GuidedAction.cameraHeight,
      ),
      const GuidedStep(
        'Step back until the head and both shoes fit comfortably.',
        GuidedAction.photographerMove,
      ),
      ...entry.cues.map((cue) => GuidedStep(cue, GuidedAction.subjectPose)),
      const GuidedStep(
        'Center the person with a little room above the head and below the shoes.',
        GuidedAction.photographerMove,
      ),
    ],
    'pose:F1' => [
      const GuidedStep(
        'Hold the phone upright at eye level.',
        GuidedAction.cameraHeight,
      ),
      const GuidedStep(
        'Include the entire person, from hair to shoes.',
        GuidedAction.photographerMove,
      ),
      const GuidedStep(
        'Rest your weight on one leg.',
        GuidedAction.subjectPose,
      ),
      const GuidedStep(
        'Soften the other knee and rest that foot lightly near the supporting leg.',
        GuidedAction.subjectPose,
      ),
      const GuidedStep(
        'Keep the person near the center with a plain background.',
        GuidedAction.photographerMove,
      ),
    ],
    'pose:M4' => [
      const GuidedStep(
        'Hold the phone upright at the seated person’s eye level.',
        GuidedAction.cameraHeight,
      ),
      ...entry.cues.map((cue) => GuidedStep(cue, GuidedAction.subjectPose)),
      const GuidedStep(
        'Include the head, stool and both shoes. Center the seated person.',
        GuidedAction.photographerMove,
      ),
    ],
    'landscape:MT1' => [
      const GuidedStep(
        'Hold the phone upright and find a trail or line leading into the landscape.',
        GuidedAction.photographerMove,
      ),
      const GuidedStep(
        'Lower the camera slightly so the path enters near the bottom center.',
        GuidedAction.cameraHeight,
      ),
      const GuidedStep(
        'Place the peak or main feature in the upper right third.',
        GuidedAction.photographerMove,
      ),
      const GuidedStep(
        'Include foreground detail and some sky without crowding the peak.',
        GuidedAction.photographerMove,
      ),
    ],
    _ => <GuidedStep>[],
  });

  bool get complete => index >= steps.length;

  String get instruction => complete
      ? 'Take the photo whenever you are ready.'
      : steps[index].instruction;

  String get recipient => complete ? 'Camera' : steps[index].recipient;

  /// Approximate, deliberately broad framing targets based on the reference
  /// images. These assess the detected person's bounds, not their pose.
  Advice portraitFraming(NormalizedRect rect, {required bool mirrored}) {
    final (minHeight, maxHeight) = switch (entry.key) {
      'pose:M1' => (.75, .95),
      'pose:F1' => (.78, .97),
      _ => (.70, .93),
    };
    final center = rect.x + rect.width / 2;
    final String instruction;
    if (rect.height > maxHeight) {
      instruction = 'Step back to leave room around the person';
    } else if (rect.height < minHeight) {
      instruction = 'Step closer so the person fills more of the frame';
    } else if (center < .35 || center > .65) {
      instruction = mirrored
          ? 'Recenter the person in the frame'
          : center < .35
          ? 'Move the camera slightly left'
          : 'Move the camera slightly right';
    } else {
      return const Advice(
        type: 'reference_framing_ready',
        recipient: 'Camera',
        instruction: 'Person height and placement are close to the reference',
        tone: AdviceTone.ready,
      );
    }
    return Advice(
      type: 'reference_framing',
      recipient: 'Photographer',
      instruction: instruction,
      tone: AdviceTone.warning,
    );
  }

  void advance({required bool skipped}) {
    if (complete) return;
    if (skipped) {
      skippedSteps++;
    } else {
      confirmedSteps++;
    }
    index++;
  }

  List<PhotoIssue> prioritize(List<PhotoIssue> issues) =>
      _catalogSession.prioritize(issues);

  GuidedShotAttempt attempt(Advice? evidence) => GuidedShotAttempt(
    entry: entry,
    stepIndex: index,
    confirmedSteps: confirmedSteps,
    skippedSteps: skippedSteps,
    framingEvidence: evidence,
  );

  void restoreAttempt(GuidedShotAttempt attempt) {
    if (attempt.entry.key != entry.key) return;
    index = attempt.stepIndex.clamp(0, steps.length);
    confirmedSteps = attempt.confirmedSteps;
    skippedSteps = attempt.skippedSteps;
  }
}

/// Capture-time context lives only in the current camera session.
class GuidedShotAttempt {
  const GuidedShotAttempt({
    required this.entry,
    required this.stepIndex,
    required this.confirmedSteps,
    required this.skippedSteps,
    this.framingEvidence,
  });

  final CatalogEntry entry;
  final int stepIndex;
  final int confirmedSteps;
  final int skippedSteps;
  final Advice? framingEvidence;
}
