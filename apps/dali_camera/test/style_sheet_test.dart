import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Restoring automatic Style keeps detailed choices and other capture settings',
    () async {
      final camera = CameraController(host: FakeHost());
      await camera.initialize();
      await camera.selectFilterCustom();
      camera.customStyle['warmth'] = 3;
      await camera.selectBeautifierPreset('portrait', 'Glam');
      camera.timerSeconds = 5;
      camera.shutterSound = false;

      await camera.selectFilterOff();
      await camera.selectBeautifierOff();
      expect(camera.filterEnabled, isFalse);
      expect(camera.beautifierEnabled, isFalse);
      await camera.resetCaptureStyle();
      expect(camera.filter, 'auto');
      expect(camera.beautifier, 'auto');
      expect(camera.customFilter, 'custom');
      expect(camera.customStyle['warmth'], 3);
      expect(camera.captureTreatments['portrait']!['preset'], 'Glam');
      expect(camera.timerSeconds, 5);
      expect(camera.shutterSound, isFalse);
      await camera.pause();
      camera.dispose();

      final restored = CameraController(host: FakeHost());
      await restored.initialize();
      expect(restored.filter, 'auto');
      expect(restored.beautifier, 'auto');
      expect(restored.customFilter, 'custom');
      expect(restored.customStyle['warmth'], 3);
      expect(restored.captureTreatments['portrait']!['preset'], 'Glam');
      expect(restored.timerSeconds, 5);
      expect(restored.shutterSound, isFalse);
      await restored.pause();
      restored.dispose();
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('Style choices work without blocking capture at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final camera = CameraController(host: FakeHost(), register: false);
      await camera.selectFilterPreset('vivid');
      await camera.selectBeautifierPreset('portrait', 'Glam');
      await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Opening the camera');
      final style = find.byKey(const Key('styleButton'));
      expect(style.hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('filterToggle')), findsNothing);
      expect(find.byKey(const Key('beautifierToggle')), findsNothing);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);

      Future<void> tap(String key) async {
        final target = find.byKey(Key(key));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'After tapping $key');
      }

      await tester.tap(style);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Opening Style');
      expect(camera.filter, 'vivid');
      expect(camera.captureTreatments['portrait']!['preset'], 'Glam');
      expect(camera.canCapture, isFalse);
      expect(find.byKey(const Key('styleFilterSummary')), findsOneWidget);
      expect(find.byKey(const Key('styleBeautySummary')), findsOneWidget);
      await tap('styleFilterOff');
      await tap('styleBeautyOff');
      expect(camera.filterEnabled, isFalse);
      expect(camera.beautifierEnabled, isFalse);
      expect(camera.customFilter, 'vivid');
      expect(camera.captureTreatments['portrait']!['preset'], 'Glam');

      await tap('styleResetAuto');
      expect(camera.filterMode, 'auto');
      expect(camera.beautifierMode, 'auto');
      await tap('styleFilterPresets');
      await tap('filterQuick_vivid');
      expect(camera.filter, 'vivid');
      expect(find.byKey(const Key('styleFilterSummary')), findsOneWidget);
      await tap('styleBeautyPresets');
      await tap('beautifierQuickportrait_Glam');
      expect(camera.beautifierMode, 'custom');
      expect(camera.captureTreatments['portrait']!['preset'], 'Glam');
      await tap('styleBeautyPresets');
      await tap('beautifierQuickportrait_Max');
      expect(camera.captureTreatments['portrait']!['strength'], 4);
      expect(camera.captureTreatments['portrait']!['flags'], {
        'eyeEnlargement': true,
        'lipPlumping': true,
      });
      await tap('styleBeautyPresets');
      await tap('beautifierQuicklandscape_Dramatic');
      expect(camera.customBeautifier, 'landscape');
      expect(camera.captureTreatments['landscape']!['preset'], 'Dramatic');
      expect(camera.captureTreatments['landscape']!['strength'], 4);
      await tap('styleAdvanced');
      expect(find.byKey(const Key('filterControlsGroup')), findsOneWidget);
      await tester.tap(find.byKey(const Key('styleDone')));
      await tester.pumpAndSettle();
      expect(camera.canCapture, isTrue);
      expect(find.byKey(const Key('shutter')).hitTestable(), findsOneWidget);
      expect(style, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      camera.dispose();
    });
  }
}
