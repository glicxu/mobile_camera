import 'dart:convert';

import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/compact_coach.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera/coaching_overlay.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

const left = Advice(
  type: 'limb_cropped',
  recipient: 'Photographer',
  instruction: 'Move the camera slightly left',
  tone: AdviceTone.warning,
);
const right = Advice(
  type: 'limb_cropped',
  recipient: 'Photographer',
  instruction: 'Move the camera slightly right',
  tone: AdviceTone.warning,
);
const ready = Advice(
  type: 'ready',
  recipient: 'Camera',
  instruction: 'Framing looks good',
  tone: AdviceTone.ready,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Fresh installs use compact Coach and upgrades retain the classic layout',
    () async {
      for (final (stored, compact, active) in [
        (<String, Object>{}, true, true),
        (<String, Object>{'welcomeSeen': true}, false, true),
        (<String, Object>{'compactCoachEnabled': false}, false, true),
        (
          <String, Object>{
            'compactCoachEnabled': true,
            'compactCoachActive': false,
          },
          true,
          false,
        ),
      ]) {
        SharedPreferences.setMockInitialValues(stored);
        for (var launch = 0; launch < 2; launch++) {
          final camera = CameraController(host: FakeHost());
          await camera.initialize();
          expect(camera.compactCoachEnabled, compact);
          expect(camera.compactCoachActive, active);
          camera.dispose();
        }
      }
    },
  );

  testWidgets(
    'First launch reaches shutter and suppresses the hint during a live cue',
    (tester) async {
      final camera = CameraController(host: FakeHost());
      await tester.pumpWidget(DaliApp(controller: camera));
      await tester.pumpAndSettle();
      final dismiss = find.byTooltip('Dismiss camera tip');
      expect(camera.canCapture, isTrue);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
      expect(dismiss.hitTestable(), findsOneWidget);
      final now = DateTime.now();
      camera.compactCoach.update(
        left,
        'test',
        now.subtract(const Duration(seconds: 1)),
      );
      camera.compactCoach.update(left, 'test', now);
      camera.notifyListeners();
      await tester.pump();
      expect(find.byKey(const Key('compactCoachCue')), findsOneWidget);
      expect(dismiss, findsNothing);
      camera.compactCoach.reset();
      camera.notifyListeners();
      await tester.pump();
      await tester.tap(dismiss);
      await tester.pumpAndSettle();
      expect(dismiss, findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getBool('captureHintDismissed'),
        true,
      );
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    },
  );

  testWidgets(
    'Returning users can switch layouts from the tip and keep Coach off',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'welcomeSeen': true,
        'compactCoachActive': false,
      });
      final camera = CameraController(host: FakeHost());
      await tester.pumpWidget(DaliApp(controller: camera));
      await tester.pumpAndSettle();
      expect(camera.compactCoachEnabled, false);
      await tester.tap(
        find.text('Try the compact layout with Coach, Ideas and Style.'),
      );
      await tester.pumpAndSettle();
      expect(camera.compactCoachEnabled, true);
      expect(camera.compactCoachActive, false);
      expect(camera.canCapture, true);
      expect(find.byTooltip('Dismiss camera tip'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    },
  );

  test('Alternating movements cannot show an obsolete arrow', () {
    final coach = CompactCoach();
    final start = DateTime(2026);
    void feed(Advice? cue, int ms, {String context = 'rear portrait'}) =>
        coach.update(cue, context, start.add(Duration(milliseconds: ms)));
    feed(left, 0);
    feed(right, 300);
    feed(left, 600);
    expect(coach.visible, isNull);
    feed(left, 1000);
    expect(coach.visible, left);
    feed(right, 1001);
    expect(coach.visible, isNull);
    feed(right, 1401);
    expect(coach.visible, right);
    feed(right, 1402, context: 'rear landscape');
    expect(coach.visible, isNull);
    feed(right, 1802, context: 'rear landscape');
    expect(coach.visible, right);
    feed(null, 1803);
    expect(coach.visible, isNull);
  });

  test(
    'Ready acknowledgment is brief and cannot reappear on unchanged frames',
    () {
      final coach = CompactCoach();
      final start = DateTime(2026);
      void feed(int ms) =>
          coach.update(ready, 'scene', start.add(Duration(milliseconds: ms)));
      feed(0);
      feed(699);
      expect(coach.visible, isNull);
      feed(700);
      expect(coach.visible, ready);
      feed(2700);
      expect(coach.visible, isNull);
      feed(5000);
      expect(coach.visible, isNull);
    },
  );

  test(
    'Real controller selects a matching cue and clears it on lost subject, rotation and stale frame',
    () async {
      final host = FakeHost();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      camera.setSituation(PhotographicSituation.portrait);
      await camera.setCompactCoachEnabled(true);
      var frameId = 0;
      void frame({
        double x = .01,
        bool detected = true,
        int rotation = 0,
        bool mirrored = false,
        bool stale = false,
        bool faceAvailable = true,
      }) {
        camera.analysis(
          jsonEncode({
            'schemaVersion': 1,
            'configurationId': 'test',
            'frameId': 'frame-${frameId++}',
            'timestamp': DateTime.now()
                .subtract(stale ? const Duration(seconds: 5) : Duration.zero)
                .millisecondsSinceEpoch,
            'imageWidth': 480,
            'imageHeight': 640,
            'displayRotationDegrees': rotation,
            'front': mirrored,
            'peopleStatus': 'valid',
            'people': [
              if (detected)
                {
                  'x': x,
                  'y': .1,
                  'width': .36,
                  'height': .55,
                  'confidence': .9,
                  'label': 'person',
                },
            ],
            'peopleScope': 'multiple',
            'faceStatus': faceAvailable ? 'valid' : 'unavailable',
            'faces': [
              if (detected && faceAvailable)
                {
                  'x': x + .03,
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
      }

      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 430));
      frame();
      await settle();
      frame();
      expect(camera.compactCue, left);
      expect(camera.compactCue!.direction, 'left');
      frame(rotation: 90);
      expect(camera.compactCue, isNull);
      await settle();
      frame(rotation: 90);
      expect(camera.compactCue, left);
      frame(detected: false);
      expect(camera.compactCue, isNull);
      frame(x: .63);
      await settle();
      frame(x: .63);
      expect(camera.compactCue, right);
      frame(stale: true);
      expect(camera.compactCue, isNull);
      frame(mirrored: true);
      await settle();
      frame(mirrored: true);
      expect(
        camera.compactCue!.instruction,
        'Recenter the person in the frame',
      );
      expect(camera.compactCue!.direction, isNull);
      frame(x: .3, faceAvailable: false);
      await Future<void>.delayed(const Duration(milliseconds: 730));
      frame(x: .3, faceAvailable: false);
      expect(camera.compactCue, isNull);
      frame(x: .3);
      await Future<void>.delayed(const Duration(milliseconds: 730));
      frame(x: .3);
      expect(camera.compactCue, ready);
      await camera.setSaveCaptureDebug(true);
      await camera.capturePhoto(review: false);
      final metadata = jsonDecode(host.capturedDebug!) as Map;
      expect(metadata['instructionShown'], ready.instruction);
      expect(metadata['instructionType'], ready.type);
      await camera.toggleCompactCoach();
      expect(camera.compactCue, isNull);
      expect(camera.canCapture, isTrue);
      camera.dispose();
    },
  );

  test('Compact preference and explicit Coach off survive relaunch', () async {
    final camera = CameraController(host: FakeHost());
    await camera.initialize();
    await camera.setCompactCoachEnabled(true);
    await camera.toggleCompactCoach();
    expect(camera.compactCoachActive, isFalse);
    await camera.pause();
    camera.dispose();
    final restored = CameraController(host: FakeHost());
    await restored.initialize();
    expect(restored.compactCoachEnabled, isTrue);
    expect(restored.compactCoachActive, isFalse);
    expect(restored.canCapture, isTrue);
    await restored.pause();
    restored.dispose();
  });

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'Compact cue, details, Ideas and shutter are reachable at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final camera = CameraController(host: FakeHost(), register: false)
          ..shootingMode = PhotographicSituation.portrait;
        await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settingsButton')));
        await tester.pumpAndSettle();
        final coachSettings = find.byKey(const Key('coachSettingsGroup'));
        await tester.ensureVisible(coachSettings);
        await tester.tap(coachSettings);
        await tester.pumpAndSettle();
        final switcher = find.byKey(const Key('compactCoachSetting'));
        await tester.ensureVisible(switcher);
        await tester.tap(switcher);
        await tester.pumpAndSettle();
        expect(camera.compactCoachEnabled, isTrue);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        final now = DateTime.now();
        camera.compactCoach.update(
          left,
          'test',
          now.subtract(const Duration(milliseconds: 450)),
        );
        camera.compactCoach.update(left, 'test', now);
        camera.notifyListeners();
        await tester.pump();
        final cue = find.byKey(const Key('compactCoachCue'));
        expect(cue.hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: cue,
            matching: find.byIcon(coachingDirectionIcon('left')),
          ),
          findsOneWidget,
        );
        expect(find.text(left.instruction), findsOneWidget);
        expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
        await tester.tap(cue);
        await tester.pumpAndSettle();
        expect(find.text(left.instruction), findsOneWidget);
        expect(camera.compactCoachActive, isTrue);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('coachingToggle')));
        await tester.pumpAndSettle();
        expect(camera.compactCoachActive, isFalse);
        expect(cue, findsNothing);
        expect(camera.canCapture, isTrue);
        await tester.tap(find.byKey(const Key('compactIdeasButton')));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Close example photos'), findsOneWidget);
        await tester.tap(find.byTooltip('Close example photos'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        camera.dispose();
      },
    );
  }
}
