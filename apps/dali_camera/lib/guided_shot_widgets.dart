import 'dart:io';

import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';

import 'coaching_overlay.dart';
import 'guided_shot.dart';

class GuidedShotPanel extends StatelessWidget {
  const GuidedShotPanel({
    super.key,
    required this.session,
    required this.cue,
    required this.onReference,
    required this.onNext,
    required this.onSkip,
    required this.onExit,
  });

  final GuidedShotSession session;
  final Advice? cue;
  final VoidCallback onReference;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('guidedShotPanel'),
    color: Colors.black.withValues(alpha: .88),
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              InkWell(
                key: const Key('guidedReferenceThumbnail'),
                onTap: onReference,
                borderRadius: BorderRadius.circular(8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    session.entry.asset,
                    width: 54,
                    height: 58,
                    fit: BoxFit.contain,
                    semanticLabel:
                        'Enlarge reference photo of ${session.entry.title}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      session.complete
                          ? 'Steps finished'
                          : 'Step ${session.index + 1} of ${session.steps.length}',
                      key: const Key('guidedShotProgress'),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Exit guided shot',
                onPressed: onExit,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (cue != null) ...[
            Row(
              children: [
                if (cue!.direction != null)
                  Icon(
                    coachingDirectionIcon(cue!.direction!),
                    color: Colors.orangeAccent,
                  ),
                const SizedBox(width: 5),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      cue!.instruction,
                      key: const Key('guidedShotLiveCue'),
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (cue == null && !session.complete)
            Text(
              session.recipient == 'Subject'
                  ? 'For the person'
                  : 'For the photographer',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          if (cue == null)
            Semantics(
              liveRegion: true,
              child: Text(
                session.instruction,
                key: const Key('guidedShotInstruction'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (!session.complete)
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  key: const Key('guidedShotSkip'),
                  onPressed: onSkip,
                  child: const Text('Skip'),
                ),
                FilledButton(
                  key: const Key('guidedShotNext'),
                  onPressed: cue == null ? onNext : null,
                  child: const Text('Next'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}

class GuidedShotComparison extends StatelessWidget {
  const GuidedShotComparison({
    super.key,
    required this.attempt,
    required this.photoPath,
    required this.canLeaveReview,
  });

  final GuidedShotAttempt attempt;
  final String photoPath;
  final bool canLeaveReview;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Compare with reference',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close comparison',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(attempt.entry.title),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            const Text('Reference'),
                            AspectRatio(
                              aspectRatio: .85,
                              child: Image.asset(
                                attempt.entry.asset,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          children: [
                            const Text('Your photo'),
                            AspectRatio(
                              aspectRatio: .85,
                              child: Image.file(
                                File(photoPath),
                                fit: BoxFit.contain,
                                cacheWidth: 1024,
                                errorBuilder: (_, _, _) => const Center(
                                  child: Icon(
                                    Icons.image_not_supported_outlined,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (attempt.framingEvidence case final evidence?) ...[
                    const SizedBox(height: 12),
                    Text(
                      evidence.tone == AdviceTone.ready
                          ? (evidence.type == 'horizon_ready'
                                ? 'The horizon looked level at capture.'
                                : 'The detected person’s height and horizontal placement were close to the reference.')
                          : 'At capture, Coach suggested “${evidence.instruction}”.',
                      key: const Key('guidedCaptureObservation'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      evidence.tone == AdviceTone.ready
                          ? (attempt.entry.kind == 'landscape'
                                ? 'Compare the path and peak placement with the reference.'
                                : 'Compare the pose and lighting with the reference.')
                          : 'Try that adjustment before your next shot.',
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!canLeaveReview)
            const Text(
              'Save or discard your retained photo before returning to the camera.',
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              OutlinedButton(
                key: const Key('guidedTryAgain'),
                onPressed: canLeaveReview
                    ? () => Navigator.pop(context, 'retry')
                    : null,
                child: const Text('Try again'),
              ),
              FilledButton(
                key: const Key('guidedDone'),
                onPressed: canLeaveReview
                    ? () => Navigator.pop(context, 'done')
                    : null,
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
