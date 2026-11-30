import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateCheck {
  const UpdateCheck({
    required this.title,
    required this.message,
    this.actionLabel,
    this.url,
    this.fallbackUrl,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final Uri? url;
  final Uri? fallbackUrl;
}

class AppUpdateService {
  AppUpdateService({
    TargetPlatform? platform,
    Future<String?> Function()? iosDistribution,
    Future<Map<String, dynamic>> Function(Uri)? lookup,
    Future<bool> Function(Uri)? openUrl,
  }) : platform = platform ?? defaultTargetPlatform,
       iosDistribution = iosDistribution ?? _iosDistribution,
       lookup = lookup ?? _lookup,
       openUrl = openUrl ?? _openUrl;

  static const appId = '6822162016';
  static const bundleId = 'com.dalifin.camera';
  static final appStoreUrl = Uri.parse('https://apps.apple.com/app/id$appId');
  static final betaMetadataUrl = Uri.parse(
    'https://raw.githubusercontent.com/glicxu/mobile_camera/main/releases/ios-beta.json',
  );
  static final testFlightUrl = Uri.parse(
    'https://testflight.apple.com/v1/app/$appId',
  );
  static final installTestFlightUrl = Uri.parse(
    'https://apps.apple.com/app/testflight/id899247664',
  );
  static final playStoreUrl = Uri.https(
    'play.google.com',
    '/store/apps/details',
    {'id': bundleId},
  );

  final TargetPlatform platform;
  final Future<String?> Function() iosDistribution;
  final Future<Map<String, dynamic>> Function(Uri) lookup;
  final Future<bool> Function(Uri) openUrl;

  static Future<String?> _iosDistribution() async {
    return const MethodChannel(
      'dali/app-updates',
    ).invokeMethod<String>('distribution');
  }

  static Future<bool> _openUrl(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  static Future<Map<String, dynamic>> _lookup(Uri url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      return await (() async {
        final request = await client.getUrl(url);
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('Update lookup failed', uri: url);
        }
        return jsonDecode(await response.transform(utf8.decoder).join())
            as Map<String, dynamic>;
      })().timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }

  Future<UpdateCheck> check(PackageInfo installed) async {
    final version = '${installed.version} (${installed.buildNumber})';
    if (platform == TargetPlatform.android) {
      return UpdateCheck(
        title: 'Check Google Play for updates',
        message:
            'Installed version: $version.\n\nOpen Dali Cam in Google Play to see available updates.',
        actionLabel: 'Open Google Play',
        url: playStoreUrl,
      );
    }
    if (platform != TargetPlatform.iOS) {
      return UpdateCheck(
        title: 'Check for updates',
        message:
            'Installed version: $version.\n\nUpdates are managed by your device’s app store.',
      );
    }
    final distribution = await iosDistribution();
    if (distribution == 'testflight') {
      return _checkBeta(installed);
    }
    // A side-loaded build does not establish TestFlight enrollment.
    if (distribution != 'appstore' && distribution != 'development') {
      throw StateError('Unknown update source');
    }
    // Public lookup documented by Apple's iTunes Search API. No account or
    // developer credentials are sent from the app.
    final data = await lookup(
      Uri.https('itunes.apple.com', '/lookup', {'id': appId, 'country': 'us'}),
    );
    final results = data['results'];
    if (results is! List) throw const FormatException('Invalid store response');
    final app = results
        .whereType<Map>()
        .where((item) => item['bundleId'] == bundleId)
        .firstOrNull;
    final latest = app?['version'];
    if (latest is! String) {
      throw const FormatException('App unavailable in store');
    }
    final comparison = compareVersions(latest, installed.version);
    if (comparison > 0) {
      return UpdateCheck(
        title: 'Update available',
        message: 'Dali Cam $latest is available.\nInstalled version: $version.',
        actionLabel: 'Open App Store',
        url: appStoreUrl,
      );
    }
    return UpdateCheck(
      title: 'You’re up to date',
      message:
          'Installed version: $version.\nLatest App Store version: $latest.',
    );
  }

  Future<UpdateCheck> _checkBeta(PackageInfo installed) async {
    final data = await lookup(betaMetadataUrl);
    if (data['schemaVersion'] != 1 ||
        data['bundleId'] != bundleId ||
        data['releases'] is! List ||
        data['checkedAt'] is! String ||
        DateTime.tryParse(data['checkedAt'] as String) == null) {
      throw const FormatException('Invalid beta release metadata');
    }
    final releases = <({String version, String build, String audience})>[];
    for (final entry in data['releases'] as List) {
      if (entry is! Map ||
          entry['version'] is! String ||
          entry['build'] is! String ||
          entry['expiresAt'] is! String ||
          !['internal', 'external'].contains(entry['audience'])) {
        throw const FormatException('Invalid beta release');
      }
      final version = entry['version'] as String;
      final build = entry['build'] as String;
      compareVersions(version, installed.version);
      compareVersions(build, installed.buildNumber);
      final expires = DateTime.tryParse(entry['expiresAt'] as String);
      if (expires == null) {
        throw const FormatException('Invalid beta expiration');
      }
      if (expires.isAfter(DateTime.now())) {
        releases.add((
          version: version,
          build: build,
          audience: entry['audience'] as String,
        ));
      }
    }
    releases.sort((a, b) {
      final version = compareVersions(b.version, a.version);
      return version == 0 ? compareVersions(b.build, a.build) : version;
    });
    bool newer(({String version, String build, String audience}) release) {
      final version = compareVersions(release.version, installed.version);
      return version > 0 ||
          (version == 0 &&
              compareVersions(release.build, installed.buildNumber) > 0);
    }

    // Prefer an externally available update. A device receipt cannot identify
    // the tester's groups, so label internal-only builds explicitly.
    final available = releases.where(newer).toList();
    final update =
        available
            .where((release) => release.audience == 'external')
            .firstOrNull ??
        available.firstOrNull;
    final installedText =
        'Installed version: ${installed.version} (${installed.buildNumber}).';
    if (update != null) {
      final access = update.audience == 'internal'
          ? '\n\nThis build is available to internal testers. TestFlight confirms your access.'
          : '\n\nTestFlight confirms availability for your tester account.';
      return UpdateCheck(
        title: 'Update available',
        message:
            'Dali Cam ${update.version} (${update.build}) is available in TestFlight.\n$installedText$access',
        actionLabel: 'Open TestFlight',
        url: testFlightUrl,
        fallbackUrl: installTestFlightUrl,
      );
    }
    final latest = releases.firstOrNull;
    return UpdateCheck(
      title: latest == null ? 'No active beta releases' : 'You’re up to date',
      message: latest == null
          ? '$installedText\n\nNo unexpired beta builds are currently published.'
          : '$installedText\nLatest published beta: ${latest.version} (${latest.build}).\n\nNo newer beta build is currently published.',
    );
  }

  static int compareVersions(String a, String b) {
    List<int> parse(String value) {
      if (!RegExp(r'^\d+(\.\d+){0,2}$').hasMatch(value)) {
        throw const FormatException('Invalid version');
      }
      return value.split('.').map(int.parse).toList();
    }

    final left = parse(a), right = parse(b);
    for (var index = 0; index < 3; index++) {
      final result = (index < left.length ? left[index] : 0).compareTo(
        index < right.length ? right[index] : 0,
      );
      if (result != 0) return result;
    }
    return 0;
  }

  Future<bool> open(UpdateCheck result) async {
    if (result.url == null) return false;
    try {
      if (await openUrl(result.url!)) return true;
    } catch (_) {
      // Fall back to TestFlight's App Store page when it cannot be opened.
    }
    if (result.fallbackUrl == null) return false;
    try {
      return await openUrl(result.fallbackUrl!);
    } catch (_) {
      return false;
    }
  }
}

class CheckForUpdatesTile extends StatefulWidget {
  const CheckForUpdatesTile({super.key, this.service});
  final AppUpdateService? service;

  @override
  State<CheckForUpdatesTile> createState() => _CheckForUpdatesTileState();
}

class _CheckForUpdatesTileState extends State<CheckForUpdatesTile> {
  late final _service = widget.service ?? AppUpdateService();
  late final _package = PackageInfo.fromPlatform();
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final result = await _service.check(await _package);
      if (!mounted) return;
      setState(() => _checking = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(result.title),
          content: Text(result.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            if (result.url != null)
              FilledButton(
                onPressed: () async {
                  Navigator.pop(dialogContext);
                  final opened = await _service.open(result);
                  if (!opened && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not open the update page. Open TestFlight or your app store to check for updates.',
                        ),
                      ),
                    );
                  }
                },
                child: Text(result.actionLabel!),
              ),
          ],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _checking = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Could not check for updates'),
          content: const Text('Check your internet connection and try again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted && _checking) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
    future: _package,
    builder: (_, info) => ListTile(
      key: const Key('checkForUpdates'),
      leading: const Icon(Icons.system_update_alt),
      title: const Text('Check for updates'),
      subtitle: Text(
        _checking
            ? 'Checking…'
            : info.hasData
            ? 'Installed ${info.data!.version} (${info.data!.buildNumber})'
            : 'Find the latest version',
      ),
      trailing: _checking
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _checking ? null : _check,
    ),
  );
}
