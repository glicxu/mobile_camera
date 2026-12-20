import 'package:dali_camera_core/dali_camera_core.dart';

/// Presents one stable instruction and clears it immediately when the
/// underlying scene or evidence changes.
class CompactCoach {
  static const correctionDelay = Duration(milliseconds: 400);
  static const readyDelay = Duration(milliseconds: 700);
  static const readyDisplay = Duration(seconds: 2);
  static const frameTimeout = Duration(milliseconds: 1500);

  String? _context;
  Advice? _candidate;
  DateTime? _candidateSince;
  DateTime? _shownAt;
  Advice? visible;

  void reset() {
    _context = null;
    _candidate = null;
    _candidateSince = null;
    _shownAt = null;
    visible = null;
  }

  void update(Advice? candidate, String context, DateTime now) {
    if (candidate == null || _context != context) {
      reset();
      _context = context;
    }
    if (candidate == null) return;
    if (_candidate != candidate) {
      _candidate = candidate;
      _candidateSince = now;
      _shownAt = null;
      visible = null;
    }
    final ready = candidate.tone == AdviceTone.ready;
    if (_shownAt == null &&
        now.difference(_candidateSince!) >=
            (ready ? readyDelay : correctionDelay)) {
      visible = candidate;
      _shownAt = now;
    }
    if (ready &&
        _shownAt != null &&
        now.difference(_shownAt!) >= readyDisplay) {
      visible = null;
    }
  }

  /// The engine's edge corrections describe the direction the subject needs
  /// to move in the preview. A photographer reframes toward the clipped edge.
  static Advice fromIssue(PhotoIssue issue, {required bool mirrored}) {
    var instruction = issue.instruction;
    if (issue.recipient == 'Photographer') {
      instruction = switch (issue.type) {
        'limb_cropped' =>
          mirrored
              ? 'Recenter the person in the frame'
              : issue.reasonData.containsKey('left_edge')
              ? 'Move the camera slightly left'
              : 'Move the camera slightly right',
        'subject_too_close' => 'Step back slightly',
        'subject_too_far' => 'Step closer',
        'headroom_too_large' => 'Lower the camera',
        'headroom_too_small' => 'Raise the camera',
        'feet_cropped' => 'Step back to fit the feet',
        'subject_missing' => 'Frame the person',
        _ => instruction,
      };
    } else if (issue.recipient == 'Subject' && instruction.isNotEmpty) {
      instruction =
          'Ask the subject to ${instruction[0].toLowerCase()}${instruction.substring(1)}';
    }
    return Advice(
      type: issue.type,
      recipient: issue.recipient,
      instruction: instruction,
      tone: issue.tone,
    );
  }
}
