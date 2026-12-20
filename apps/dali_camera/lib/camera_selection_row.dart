import 'package:dali_camera_core/dali_camera_core.dart';
import 'package:flutter/material.dart';

import 'camera_controller.dart';
import 'capture_layout.dart';

/// The compact situation selector used in the always-visible camera header.
class SituationMenuButton extends StatelessWidget {
  const SituationMenuButton({super.key, required this.camera});

  final CameraController camera;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final modeItemHeight = (68 * textScale).clamp(68, 112).toDouble();
    final defaultsItemHeight = (60 * textScale).clamp(60, 100).toDouble();
    return PopupMenuButton<Object>(
      key: const Key('situationMenu'),
      tooltip:
          'Situation: ${camera.shootingModeLabel}. ${camera.effectiveShootingModeSummary}',
      padding: EdgeInsets.zero,
      enabled: !camera.busy && !camera.controlBusy,
      onSelected: (selection) async {
        if (selection case final PhotographicSituation mode) {
          camera.setSituation(mode);
        } else if (selection == 'modeDefaults') {
          await camera.useModeDefaults();
        }
        if (!context.mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.clearSnackBars();
        messenger?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(
              '${camera.shootingModeLabel}\n${camera.effectiveShootingModeSummary}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      },
      itemBuilder: (_) => <PopupMenuEntry<Object>>[
        for (final mode in PhotographicSituation.values)
          PopupMenuItem<Object>(
            key: Key('situationOption_${mode.name}'),
            value: mode,
            height: modeItemHeight,
            child: Semantics(
              label: camera.shootingMode == mode
                  ? '${mode.title}. ${camera.effectiveShootingModeSummary}'
                  : '${mode.title}. Recommended: ${shootingModeRecipe(mode).recommendationSummary}',
              selected: camera.shootingMode == mode,
              excludeSemantics: true,
              child: SizedBox(
                width: 290,
                child: Row(
                  children: [
                    _SituationIcon(
                      icon: _situationIcon(mode),
                      selected: camera.shootingMode == mode,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mode.title,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            camera.shootingMode == mode
                                ? camera.effectiveShootingModeSummary
                                : mode == PhotographicSituation.auto
                                ? 'Detects the scene and selects its recipe'
                                : 'Recommends ${shootingModeRecipe(mode).recommendationSummary}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<Object>(
          key: const Key('useModeDefaults'),
          value: 'modeDefaults',
          height: defaultsItemHeight,
          child: const Row(
            children: [
              Icon(Icons.restart_alt),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Use mode defaults',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Clear overrides and apply this shooting recipe',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      child: UprightCaptureControl(
        child: _SituationIcon(
          icon: _situationIcon(camera.shootingMode),
          selected: false,
          neutral: true,
          disabled: camera.busy,
          dropdown: true,
        ),
      ),
    );
  }
}

/// Effect shortcuts, or a single Style entry in the compact Coach pilot.
class CameraSelectionRow extends StatelessWidget {
  const CameraSelectionRow({
    super.key,
    required this.camera,
    required this.onFilterLongPress,
    required this.onBeautifierLongPress,
    required this.onStyle,
    this.showGuides = true,
  });

  final CameraController camera;
  final VoidCallback onFilterLongPress;
  final VoidCallback onBeautifierLongPress;
  final VoidCallback onStyle;
  final bool showGuides;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (camera.compactCoachEnabled)
          Tooltip(
            message:
                'Style. ${camera.effectiveFilterSummary}. ${camera.effectiveBeautifierSummary}',
            child: InkWell(
              key: const Key('styleButton'),
              borderRadius: BorderRadius.circular(24),
              onTap: camera.busy ? null : onStyle,
              child: UprightCaptureControl(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: camera.filterEnabled || camera.beautifierEnabled
                          ? Colors.greenAccent.shade400
                          : Colors.grey.shade500,
                      width: 2,
                    ),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.tune, size: 20),
                      SizedBox(
                        height: 14,
                        child: Center(
                          child: Text(
                            'Style',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else ...[
          _EffectToggle(
            key: const Key('filterToggle'),
            title: 'Filters',
            icon: Icons.filter_alt_outlined,
            enabled: camera.filterEnabled,
            busy: camera.busy,
            onTap: camera.toggleFilter,
            onLongPress: onFilterLongPress,
          ),
          _EffectToggle(
            key: const Key('beautifierToggle'),
            title: 'Beautifier',
            icon: Icons.auto_awesome,
            enabled: camera.beautifierEnabled,
            busy: camera.busy,
            onTap: camera.toggleBeautifier,
            onLongPress: onBeautifierLongPress,
          ),
        ],
        if (showGuides)
          _EffectToggle(
            key: const Key('guidesToggle'),
            title: 'Guides',
            icon: Icons.collections_bookmark_outlined,
            enabled: camera.guidesEnabled,
            busy: camera.busy,
            onTap: camera.toggleGuides,
          ),
      ],
    );
  }
}

IconData _situationIcon(PhotographicSituation situation) => switch (situation) {
  PhotographicSituation.auto => Icons.auto_mode,
  PhotographicSituation.portrait => Icons.person_outline,
  PhotographicSituation.group => Icons.groups_outlined,
  PhotographicSituation.personScene => Icons.person_pin_circle_outlined,
  PhotographicSituation.landscape => Icons.landscape_outlined,
  PhotographicSituation.action => Icons.directions_run,
  PhotographicSituation.closeUp => Icons.center_focus_strong,
  PhotographicSituation.food => Icons.restaurant_outlined,
};

class _SituationIcon extends StatelessWidget {
  const _SituationIcon({
    required this.icon,
    required this.selected,
    this.neutral = false,
    this.disabled = false,
    this.dropdown = false,
  });

  final IconData icon;
  final bool selected;
  final bool neutral;
  final bool disabled;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final color = disabled
        ? Colors.grey.shade700
        : neutral
        ? Colors.white
        : selected
        ? Colors.greenAccent.shade400
        : Colors.grey.shade500;
    return SizedBox(
      width: 36,
      height: 36,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(icon, size: 22, color: color),
          if (dropdown)
            Positioned(
              right: 0,
              bottom: 0,
              child: Icon(Icons.arrow_drop_down, size: 13, color: color),
            ),
        ],
      ),
    );
  }
}

class _EffectToggle extends StatelessWidget {
  const _EffectToggle({
    super.key,
    required this.title,
    required this.icon,
    required this.enabled,
    required this.busy,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final IconData icon;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$title: ${enabled ? 'On' : 'Off'}',
    child: Semantics(
      button: true,
      toggled: enabled,
      label:
          '$title ${enabled ? 'on' : 'off'}${onLongPress == null ? '' : '. Long press for choices'}',
      onLongPress: busy ? null : onLongPress,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: busy ? null : onTap,
        onLongPress: busy ? null : onLongPress,
        child: UprightCaptureControl(
          child: _StateIcon(icon: icon, enabled: enabled, disabled: busy),
        ),
      ),
    ),
  );
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({
    required this.icon,
    required this.enabled,
    this.disabled = false,
  });

  final IconData icon;
  final bool enabled;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final color = disabled
        ? Colors.grey.shade700
        : enabled
        ? Colors.greenAccent.shade400
        : Colors.grey.shade500;
    return Container(
      width: 48,
      height: 48,
      margin: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: enabled ? .18 : .10),
        border: Border.all(color: color, width: 2),
      ),
      child: Icon(icon, size: 23, color: color),
    );
  }
}
