import 'situations.dart';

enum ShootingFocusStrategy { standard, face, group, subject, near, distant }

enum ShootingCapturePriority { standard, portrait, detail, motion }

enum ShootingSettingSource { modeDefault, userOverride, unsupportedFallback }

class ShootingModeRecipe {
  const ShootingModeRecipe({
    required this.situation,
    required this.coachingSummary,
    required this.filterPreset,
    required this.beautifierTreatment,
    required this.beautifierPreset,
    required this.blurLevel,
    required this.focusStrategy,
    required this.capturePriority,
    this.recommendsBurst = false,
  });

  final PhotographicSituation situation;
  final String coachingSummary;
  final String filterPreset;
  final String? beautifierTreatment;
  final String? beautifierPreset;
  final int blurLevel;
  final ShootingFocusStrategy focusStrategy;
  final ShootingCapturePriority capturePriority;
  final bool recommendsBurst;

  String get filterTitle => switch (filterPreset) {
    'fresh' => 'Fresh',
    'vivid' => 'Vivid',
    'bright' => 'Bright',
    _ => 'Natural',
  };

  String get recommendationSummary {
    final parts = <String>[
      coachingSummary,
      '$filterTitle filter',
      if (beautifierPreset != null) '$beautifierPreset beauty',
      if (blurLevel > 0) 'Blur $blurLevel',
      if (recommendsBurst) 'Hold for burst',
    ];
    return parts.join(' · ');
  }
}

extension ShootingFocusStrategySummary on ShootingFocusStrategy {
  String get summary => switch (this) {
    ShootingFocusStrategy.standard => 'Standard focus',
    ShootingFocusStrategy.face => 'Face focus',
    ShootingFocusStrategy.group => 'Group focus',
    ShootingFocusStrategy.subject => 'Subject focus',
    ShootingFocusStrategy.near => 'Close focus',
    ShootingFocusStrategy.distant => 'Distant focus',
  };
}

const shootingModeRecipes = <PhotographicSituation, ShootingModeRecipe>{
  PhotographicSituation.auto: ShootingModeRecipe(
    situation: PhotographicSituation.auto,
    coachingSummary: 'Automatic coaching',
    filterPreset: 'natural',
    beautifierTreatment: null,
    beautifierPreset: null,
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.standard,
    capturePriority: ShootingCapturePriority.standard,
  ),
  PhotographicSituation.portrait: ShootingModeRecipe(
    situation: PhotographicSituation.portrait,
    coachingSummary: 'Pose coaching',
    filterPreset: 'natural',
    beautifierTreatment: 'portrait',
    beautifierPreset: 'Polished',
    blurLevel: 2,
    focusStrategy: ShootingFocusStrategy.face,
    capturePriority: ShootingCapturePriority.portrait,
  ),
  PhotographicSituation.group: ShootingModeRecipe(
    situation: PhotographicSituation.group,
    coachingSummary: 'Group coaching',
    filterPreset: 'natural',
    beautifierTreatment: 'portrait',
    beautifierPreset: 'Natural',
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.group,
    capturePriority: ShootingCapturePriority.portrait,
  ),
  PhotographicSituation.personScene: ShootingModeRecipe(
    situation: PhotographicSituation.personScene,
    coachingSummary: 'Person + scene coaching',
    filterPreset: 'natural',
    beautifierTreatment: 'portrait',
    beautifierPreset: 'Natural',
    blurLevel: 1,
    focusStrategy: ShootingFocusStrategy.face,
    capturePriority: ShootingCapturePriority.portrait,
  ),
  PhotographicSituation.landscape: ShootingModeRecipe(
    situation: PhotographicSituation.landscape,
    coachingSummary: 'Landscape coaching',
    filterPreset: 'natural',
    beautifierTreatment: 'landscape',
    beautifierPreset: 'Vivid',
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.distant,
    capturePriority: ShootingCapturePriority.detail,
  ),
  PhotographicSituation.action: ShootingModeRecipe(
    situation: PhotographicSituation.action,
    coachingSummary: 'Action coaching',
    filterPreset: 'vivid',
    beautifierTreatment: null,
    beautifierPreset: null,
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.subject,
    capturePriority: ShootingCapturePriority.motion,
    recommendsBurst: true,
  ),
  PhotographicSituation.closeUp: ShootingModeRecipe(
    situation: PhotographicSituation.closeUp,
    coachingSummary: 'Close-up coaching',
    filterPreset: 'bright',
    beautifierTreatment: null,
    beautifierPreset: null,
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.near,
    capturePriority: ShootingCapturePriority.detail,
  ),
  PhotographicSituation.food: ShootingModeRecipe(
    situation: PhotographicSituation.food,
    coachingSummary: 'Food coaching',
    filterPreset: 'fresh',
    beautifierTreatment: null,
    beautifierPreset: null,
    blurLevel: 0,
    focusStrategy: ShootingFocusStrategy.near,
    capturePriority: ShootingCapturePriority.detail,
  ),
};

ShootingModeRecipe shootingModeRecipe(PhotographicSituation situation) =>
    shootingModeRecipes[situation]!;

ShootingModeRecipe shootingModeRecipeForName(String name) => shootingModeRecipe(
  PhotographicSituation.values.firstWhere(
    (value) => value.name == name,
    orElse: () => PhotographicSituation.personScene,
  ),
);
