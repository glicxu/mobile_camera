import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutSettingsContent extends StatefulWidget {
  const AboutSettingsContent({
    super.key,
    required this.onRemoveWatermark,
    required this.watermarkRemoved,
  });

  final Future<void> Function() onRemoveWatermark;
  final bool watermarkRemoved;

  @override
  State<AboutSettingsContent> createState() => _AboutSettingsContentState();
}

class _AboutSettingsContentState extends State<AboutSettingsContent> {
  int _versionTaps = 0;
  bool _removing = false;

  Future<void> _tapVersion() async {
    if (widget.watermarkRemoved || _removing) return;
    if (++_versionTaps < 5) return;
    _removing = true;
    try {
      await widget.onRemoveWatermark();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Watermark permanently removed')),
      );
    } catch (_) {
      _versionTaps = 0;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save watermark setting. Try again.'),
        ),
      );
    } finally {
      _removing = false;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ListTile(title: Text('App'), subtitle: Text('Dali Camera')),
      FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (_, result) => ListTile(
          key: const Key('appVersionButton'),
          onTap: _tapVersion,
          title: const Text('Version'),
          subtitle: Text(
            result.hasData
                ? '${result.data!.version} (${result.data!.buildNumber})'
                : result.hasError
                ? 'Unavailable'
                : 'Checking…',
          ),
        ),
      ),
      if (widget.watermarkRemoved)
        const ListTile(title: Text('Watermark permanently removed')),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'Live photography guidance, camera controls, capture effects, and photo enhancement.',
        ),
      ),
      ListTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Privacy policy'),
        subtitle: const Text('dalifin.com/privacy/dali-cam'),
        onTap: () async {
          final opened = await launchUrl(
            Uri.parse('https://dalifin.com/privacy/dali-cam'),
            mode: LaunchMode.externalApplication,
          );
          if (!opened && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Unable to open the privacy policy.')),
            );
          }
        },
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          'Photos, camera analysis, voice commands, and optional photo location '
          'are processed on your device. On Android, Google ML Kit collects '
          'technical diagnostics, feature usage, and device or installation '
          'identifiers. See the privacy policy for details.',
        ),
      ),
    ],
  );
}

class HelpSettingsContent extends StatelessWidget {
  const HelpSettingsContent({
    super.key,
    required this.onTutorial,
    required this.onHelp,
  });

  final VoidCallback onTutorial;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        leading: const Icon(Icons.play_circle_outline),
        title: const Text('Quick camera tutorial'),
        onTap: onTutorial,
      ),
      ListTile(
        leading: const Icon(Icons.help_outline),
        title: const Text('Camera help'),
        onTap: onHelp,
      ),
    ],
  );
}
