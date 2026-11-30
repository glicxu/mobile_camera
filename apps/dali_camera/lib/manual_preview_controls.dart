import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'camera_controller.dart';
import 'camera_header.dart';

enum ManualTool { focus, depth, exposure }

/// Native preview workspace: a tool rail, with only the selected editor open.
class ManualPreviewControls extends StatefulWidget {
  const ManualPreviewControls({super.key, required this.camera});
  final CameraController camera;
  @override
  State<ManualPreviewControls> createState() => _ManualPreviewControlsState();
}

class _ManualPreviewControlsState extends State<ManualPreviewControls> {
  ManualTool? selected;
  CameraController get camera => widget.camera;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => Stack(
      key: const Key('manualPreviewControls'),
      children: [
        if (selected != null)
          Positioned(
            left: math.max(10, bounds.maxWidth - 418),
            right: 78,
            bottom: 10,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(0, bounds.maxHeight - 20),
              ),
              child: Container(
                key: Key('manualEditor_${selected!.name}'),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .78),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .28),
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap:
                        () {}, // Editor taps must not meter the camera behind it.
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(11),
                      child: editor(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          right: 8,
          top: 8,
          bottom: 8,
          width: 58,
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: .82),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'M',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  for (final tool in ManualTool.values) ...[
                    const SizedBox(height: 7),
                    toolButton(tool),
                  ],
                  const SizedBox(height: 7),
                  railButton(
                    'Reset Auto',
                    Icons.auto_mode,
                    const Key('returnToAutoFromPreview'),
                    false,
                    camera.controlBusy
                        ? null
                        : () async {
                            await camera.returnAuto();
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget toolButton(ManualTool tool) {
    final title = switch (tool) {
      ManualTool.focus => 'Focus',
      ManualTool.depth => 'Blur',
      ManualTool.exposure => 'Exposure',
    };
    final icon = switch (tool) {
      ManualTool.focus => Icons.center_focus_strong,
      ManualTool.depth => Icons.camera,
      ManualTool.exposure => Icons.exposure,
    };
    return railButton(
      title,
      icon,
      Key('manualTool$title'),
      selected == tool,
      () => setState(() => selected = selected == tool ? null : tool),
    );
  }

  Widget railButton(
    String title,
    IconData icon,
    Key key,
    bool active,
    VoidCallback? onTap,
  ) => Semantics(
    button: true,
    label: title,
    value: active ? 'Open' : 'Closed',
    onTap: onTap,
    excludeSemantics: true,
    child: Tooltip(
      message: title,
      child: Material(
        key: key,
        color: active
            ? cameraTeal.withValues(alpha: .90)
            : Colors.black.withValues(alpha: .72),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: Colors.white.withValues(alpha: active ? .75 : .25),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 58,
            height: 50,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 19),
                Text(
                  title,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget editor() {
    if (selected == ManualTool.focus) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Focus point',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            camera.snapshot?.supportsTap != true
                ? 'Focus point unavailable on this lens.'
                : camera.focusX == null
                ? 'Tap a point in the preview to focus there.'
                : 'Focus point selected. Tap elsewhere to move it.',
            key: const Key('manualFocusPrompt'),
            style: TextStyle(
              color: camera.focusX == null ? Colors.yellow : Colors.green,
            ),
          ),
        ],
      );
    }
    if (selected == ManualTool.depth) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Background blur · ${camera.depthLevel == 0 ? "Off" : camera.depthLevel}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Slider(
            key: const Key('digitalDepthOfFocus'),
            value: camera.depthLevel.toDouble(),
            min: 0,
            max: 5,
            divisions: 5,
            semanticFormatterCallback: (value) =>
                'Background blur ${value.round()}',
            onChanged: camera.busy
                ? null
                : (value) => camera.setDepth(value.round()),
          ),
          const Text('Tap the subject first for the best separation.'),
        ],
      );
    }
    final state = camera.snapshot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Exposure', style: TextStyle(fontWeight: FontWeight.bold)),
        if (state != null && state.maximumEV > state.minimumEV) ...[
          const SizedBox(height: 8),
          const Text('Shutter speed and ISO stay Auto.'),
          const SizedBox(height: 8),
          Text(
            'Exposure compensation · ${state.currentEV.toStringAsFixed(1)} EV',
          ),
          Slider(
            key: const Key('proExposureAdjustment'),
            min: math.max(-2, state.minimumEV),
            max: math.min(2, state.maximumEV),
            value: state.currentEV.clamp(
              math.max(-2, state.minimumEV),
              math.min(2, state.maximumEV),
            ),
            divisions: 40,
            label: '${state.currentEV.toStringAsFixed(1)} EV',
            semanticFormatterCallback: (value) =>
                '${value.toStringAsFixed(1)} EV',
            onChanged: camera.controlBusy
                ? null
                : (value) => camera.controls(value, false),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Under'),
              TextButton(
                key: const Key('resetExposureAdjustment'),
                onPressed: camera.controlBusy || state.currentEV.abs() < .01
                    ? null
                    : () => camera.controls(0, false),
                child: const Text('Reset to 0'),
              ),
              const Text('Over'),
            ],
          ),
          const Text(
            'The camera preview changes live while you drag. No Apply step is needed.',
          ),
        ] else
          const Text('Exposure compensation is unavailable on this lens.'),
      ],
    );
  }
}
