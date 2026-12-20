import 'package:flutter/material.dart';

import 'beautifier_quick_sheet.dart';
import 'camera_controller.dart';
import 'capture_settings.dart';
import 'filter_quick_sheet.dart';
import 'photo_effect_controls.dart';

Future<void> showStyleSheet(BuildContext context, CameraController camera) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => AnimatedBuilder(
        animation: camera,
        builder: (context, _) => StyleSheet(camera: camera),
      ),
    );

class StyleSheet extends StatelessWidget {
  const StyleSheet({super.key, required this.camera});

  final CameraController camera;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Style', style: Theme.of(context).textTheme.titleLarge),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StyleChoice(
                    title: 'Filters',
                    summary: camera.effectiveFilterSummary,
                    enabled: camera.filterEnabled,
                    auto: camera.filterMode == 'auto',
                    busy: camera.busy,
                    keyPrefix: 'styleFilter',
                    onOff: camera.selectFilterOff,
                    onAuto: camera.selectFilterAuto,
                    onPresets: () => showFilterQuickSheet(context, camera),
                  ),
                  const Divider(height: 28),
                  _StyleChoice(
                    title: 'Beautifier',
                    summary: camera.effectiveBeautifierSummary,
                    enabled: camera.beautifierEnabled,
                    auto: camera.beautifierMode == 'auto',
                    busy: camera.busy,
                    keyPrefix: 'styleBeauty',
                    onOff: camera.selectBeautifierOff,
                    onAuto: camera.selectBeautifierAuto,
                    onPresets: () => showBeautifierQuickSheet(context, camera),
                  ),
                  const Divider(height: 28),
                  OutlinedButton.icon(
                    key: const Key('styleResetAuto'),
                    onPressed: camera.busy ? null : camera.resetCaptureStyle,
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Set both to Auto'),
                  ),
                  ExpansionTile(
                    key: const Key('styleAdvanced'),
                    title: const Text('Detailed adjustments'),
                    children: [
                      CaptureStyleControls(
                        camera: camera,
                        initiallyExpanded: true,
                      ),
                      PhotoEffectControls(
                        camera: camera,
                        initiallyExpanded: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          FilledButton(
            key: const Key('styleDone'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _StyleChoice extends StatelessWidget {
  const _StyleChoice({
    required this.title,
    required this.summary,
    required this.enabled,
    required this.auto,
    required this.busy,
    required this.keyPrefix,
    required this.onOff,
    required this.onAuto,
    required this.onPresets,
  });

  final String title;
  final String summary;
  final bool enabled;
  final bool auto;
  final bool busy;
  final String keyPrefix;
  final VoidCallback onOff;
  final VoidCallback onAuto;
  final VoidCallback onPresets;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      Text(
        summary,
        key: Key('${keyPrefix}Summary'),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          ChoiceChip(
            key: Key('${keyPrefix}Off'),
            label: const Text('Off'),
            selected: !enabled,
            onSelected: busy ? null : (_) => onOff(),
          ),
          ChoiceChip(
            key: Key('${keyPrefix}Auto'),
            label: const Text('Auto'),
            selected: enabled && auto,
            onSelected: busy ? null : (_) => onAuto(),
          ),
          ChoiceChip(
            key: Key('${keyPrefix}Presets'),
            label: const Text('Presets'),
            selected: enabled && !auto,
            onSelected: busy ? null : (_) => onPresets(),
          ),
        ],
      ),
    ],
  );
}
