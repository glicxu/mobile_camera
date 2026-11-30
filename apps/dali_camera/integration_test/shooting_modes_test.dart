import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Every shooting mode reaches an honest native result', (
    tester,
  ) async {
    final camera = CameraController();
    await tester.pumpWidget(DaliApp(controller: camera, onboarding: false));

    for (
      var attempt = 0;
      attempt < 80 && camera.snapshot?.ready != true;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(camera.snapshot?.ready, isTrue, reason: camera.cameraError);

    for (var attempt = 0; attempt < 40 && camera.lastFrame == null; attempt++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(camera.lastFrame, isNotNull, reason: camera.message);

    for (final mode in PhotographicSituation.values.where(
      (value) => value != PhotographicSituation.auto,
    )) {
      camera.setSituation(mode);
      await camera.useModeDefaults();
      await tester.pump();
      final recipe = shootingModeRecipe(mode);
      for (
        var attempt = 0;
        attempt < 40 &&
            (camera.nativeShootingModeResult?.requestedFocusStrategy !=
                    recipe.focusStrategy.name ||
                camera.nativeShootingModeResult?.requestedCapturePriority !=
                    recipe.capturePriority.name);
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 250));
      }

      final result = camera.nativeShootingModeResult;
      expect(
        result,
        isNotNull,
        reason: '${mode.title}: ${camera.nativeShootingModeError}',
      );
      expect(result!.requestedFocusStrategy, recipe.focusStrategy.name);
      expect(result.requestedCapturePriority, recipe.capturePriority.name);
      expect(
        result.appliedFocusStrategy,
        anyOf(recipe.focusStrategy.name, 'standard'),
      );
      expect(
        result.appliedCapturePriority,
        anyOf(recipe.capturePriority.name, 'standard'),
      );
      if (result.appliedFocusStrategy == 'standard' &&
          recipe.focusStrategy != ShootingFocusStrategy.standard) {
        expect(result.fallbackReason, isNotNull);
      }
      if (result.appliedCapturePriority == 'standard' &&
          recipe.capturePriority != ShootingCapturePriority.standard) {
        expect(result.fallbackReason, isNotNull);
      }
      debugPrint(
        'MODE_RESULT: ${mode.name} '
        'focus=${result.requestedFocusStrategy}->${result.appliedFocusStrategy} '
        'capture=${result.requestedCapturePriority}->${result.appliedCapturePriority} '
        'fallback=${result.fallbackReason ?? "none"}',
      );
    }

    await camera.meter(.7, .6);
    expect(camera.focusSource, ShootingSettingSource.userOverride);
    camera.setSituation(PhotographicSituation.portrait);
    await tester.pump(const Duration(milliseconds: 500));
    expect(camera.focusSource, ShootingSettingSource.userOverride);
    expect(camera.effectiveFocusSummary, 'Focus override');

    await camera.pause();
    camera.dispose();
  });
}
