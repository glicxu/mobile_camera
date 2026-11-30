import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:test/test.dart';

void main() {
  test('every photographic situation has one recipe', () {
    expect(
      shootingModeRecipes.keys.toSet(),
      PhotographicSituation.values.toSet(),
    );
    for (final situation in PhotographicSituation.values) {
      expect(shootingModeRecipe(situation).situation, situation);
    }
  });

  test('approved effect and camera recommendations are encoded', () {
    final portrait = shootingModeRecipe(PhotographicSituation.portrait);
    expect(portrait.filterPreset, 'natural');
    expect(portrait.beautifierPreset, 'Polished');
    expect(portrait.blurLevel, 2);
    expect(portrait.focusStrategy, ShootingFocusStrategy.face);

    final group = shootingModeRecipe(PhotographicSituation.group);
    expect(group.beautifierPreset, 'Natural');
    expect(group.blurLevel, 0);
    expect(group.focusStrategy, ShootingFocusStrategy.group);

    final personScene = shootingModeRecipe(PhotographicSituation.personScene);
    expect(personScene.blurLevel, 1);

    final landscape = shootingModeRecipe(PhotographicSituation.landscape);
    expect(landscape.beautifierPreset, 'Vivid');
    expect(landscape.focusStrategy, ShootingFocusStrategy.distant);

    final action = shootingModeRecipe(PhotographicSituation.action);
    expect(action.filterPreset, 'vivid');
    expect(action.capturePriority, ShootingCapturePriority.motion);
    expect(action.recommendsBurst, isTrue);

    expect(
      shootingModeRecipe(PhotographicSituation.closeUp).filterPreset,
      'bright',
    );
    expect(
      shootingModeRecipe(PhotographicSituation.food).filterPreset,
      'fresh',
    );
  });

  test('Auto filter resolution uses the shared recipe table', () {
    final catalog = SharedCatalog();
    for (final situation in PhotographicSituation.values.where(
      (value) => value != PhotographicSituation.auto,
    )) {
      final automatic = PhotoStyle.preset(catalog, 'auto', situation.name);
      final explicit = PhotoStyle.preset(
        catalog,
        shootingModeRecipe(situation).filterPreset,
        situation.name,
      );
      expect(automatic.values, explicit.values, reason: situation.name);
    }
  });
}
