import 'dart:async';
import 'dart:io';

import 'package:dali_camera/app_updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

final installed = PackageInfo(
  appName: 'Dali Cam',
  packageName: 'com.dalifin.camera',
  version: '1.0.1',
  buildNumber: '13',
);
Map<String, dynamic> storeVersion(
  String version, {
  String bundle = 'com.dalifin.camera',
}) => {
  'results': [
    {'version': version, 'bundleId': bundle},
  ],
};

Map<String, dynamic> betaVersions(List<Map<String, dynamic>> releases) => {
  'schemaVersion': 1,
  'bundleId': AppUpdateService.bundleId,
  'checkedAt': DateTime.now().toUtc().toIso8601String(),
  'releases': releases,
};
Map<String, dynamic> beta(
  String version,
  String build, {
  String audience = 'external',
  bool expired = false,
}) => {
  'version': version,
  'build': build,
  'audience': audience,
  'expiresAt': DateTime.now()
      .add(Duration(days: expired ? -1 : 30))
      .toIso8601String(),
};

AppUpdateService publicStore({
  required Future<Map<String, dynamic>> Function(Uri) lookup,
  Future<bool> Function(Uri)? openUrl,
}) => AppUpdateService(
  platform: TargetPlatform.iOS,
  iosDistribution: () async => 'appstore',
  lookup: lookup,
  openUrl: openUrl,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const distributionChannel = MethodChannel('dali/app-updates');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(distributionChannel, (call) async {
          expect(call.method, 'distribution');
          return 'testflight';
        });
    PackageInfo.setMockInitialValues(
      appName: 'Dali Cam',
      packageName: 'com.dalifin.camera',
      version: '1.0.1',
      buildNumber: '13',
      buildSignature: '',
    );
  });

  test('Compares numeric versions and normalizes missing patch components', () {
    expect(AppUpdateService.compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(
      AppUpdateService.compareVersions('1.10.0', '1.9.99'),
      greaterThan(0),
    );
    expect(AppUpdateService.compareVersions('1.0', '1.0.0'), 0);
    expect(
      () => AppUpdateService.compareVersions('invalid', '1.0.0'),
      throwsFormatException,
    );
  });

  test(
    'Public builds report a newer App Store version with the right destination',
    () async {
      final service = publicStore(
        lookup: (uri) async {
          expect(uri.host, 'itunes.apple.com');
          expect(uri.queryParameters['id'], AppUpdateService.appId);
          return storeVersion('1.0.2');
        },
      );
      final result = await service.check(installed);
      expect(result.title, 'Update available');
      expect(result.message, contains('1.0.2'));
      expect(result.message, contains('1.0.1 (13)'));
      expect(result.url, AppUpdateService.appStoreUrl);
    },
  );

  for (final version in ['1.0.0', '1.0.1']) {
    test('Does not downgrade to App Store version $version', () async {
      final result = await publicStore(
        lookup: (_) async => storeVersion(version),
      ).check(installed);
      expect(result.title, 'You’re up to date');
      expect(result.url, isNull);
    });
  }

  for (final distribution in ['testflight']) {
    test(
      '$distribution fetches beta metadata and compares build numbers',
      () async {
        final result = await AppUpdateService(
          platform: TargetPlatform.iOS,
          iosDistribution: () async => distribution,
          lookup: (uri) async {
            expect(uri, AppUpdateService.betaMetadataUrl);
            return betaVersions([beta('1.0.1', '14')]);
          },
        ).check(installed);
        expect(result.title, 'Update available');
        expect(result.url, AppUpdateService.testFlightUrl);
        expect(result.message, contains('1.0.1 (14)'));
        expect(result.message, contains('1.0.1 (13)'));
      },
    );
  }

  test(
    'Uses the native distribution channel even in non-release Dart builds',
    () async {
      final result = await AppUpdateService(
        platform: TargetPlatform.iOS,
        lookup: (_) async => betaVersions([beta('1.0.1', '13')]),
      ).check(installed);
      expect(result.title, 'You’re up to date');
      expect(result.url, isNull);
    },
  );

  test(
    'Development installs check production without assuming beta enrollment',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            distributionChannel,
            (_) async => 'development',
          );
      final result = await AppUpdateService(
        platform: TargetPlatform.iOS,
        lookup: (uri) async {
          expect(uri.host, 'itunes.apple.com');
          expect(uri, isNot(AppUpdateService.betaMetadataUrl));
          return storeVersion('1.0.2');
        },
      ).check(installed);
      expect(result.url, AppUpdateService.appStoreUrl);
      expect(result.message, isNot(contains('TestFlight')));
    },
  );

  test(
    'Production installs use the native distribution and never request beta metadata',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            distributionChannel,
            (_) async => 'appstore',
          );
      final result = await AppUpdateService(
        platform: TargetPlatform.iOS,
        lookup: (uri) async {
          expect(uri.host, 'itunes.apple.com');
          return storeVersion('1.0.1');
        },
      ).check(installed);
      expect(result.message, contains('Latest App Store version'));
      expect(result.message, isNot(contains('beta')));
    },
  );

  test(
    'Unknown distribution does not guess beta membership or report up to date',
    () async {
      for (final source in [null, 'unknown']) {
        await expectLater(
          AppUpdateService(
            platform: TargetPlatform.iOS,
            iosDistribution: () async => source,
            lookup: (_) async =>
                throw StateError('Must not query an unknown channel'),
          ).check(installed),
          throwsStateError,
        );
      }
    },
  );

  test(
    'Beta checks ignore older versions, lower builds and expired builds',
    () async {
      for (final releases in [
        [beta('1.0.0', '99')],
        [beta('1.0.1', '12')],
        [beta('1.0.1', '13'), beta('2.0.0', '1', expired: true)],
      ]) {
        final result = await AppUpdateService(
          platform: TargetPlatform.iOS,
          iosDistribution: () async => 'testflight',
          lookup: (_) async => betaVersions(releases),
        ).check(installed);
        expect(result.title, 'You’re up to date');
        expect(result.url, isNull);
      }
    },
  );

  test('Beta version takes priority over build number', () async {
    final result = await AppUpdateService(
      platform: TargetPlatform.iOS,
      lookup: (_) async => betaVersions([beta('1.0.2', '1')]),
    ).check(installed);
    expect(result.title, 'Update available');
  });

  test(
    'Internal-only updates explain access; external updates are preferred',
    () async {
      for (final external in [false, true]) {
        final result = await AppUpdateService(
          platform: TargetPlatform.iOS,
          lookup: (_) async => betaVersions([
            beta('1.0.2', '16', audience: 'internal'),
            if (external) beta('1.0.1', '14'),
          ]),
        ).check(installed);
        expect(
          result.message,
          contains(external ? '1.0.1 (14)' : 'internal testers'),
        );
      }
    },
  );

  test('No active beta is distinct from being up to date', () async {
    final result = await AppUpdateService(
      platform: TargetPlatform.iOS,
      lookup: (_) async => betaVersions([beta('2.0.0', '14', expired: true)]),
    ).check(installed);
    expect(result.title, 'No active beta releases');
  });

  test(
    'Beta lookup errors and invalid metadata never claim up to date',
    () async {
      for (final data in [
        <String, dynamic>{},
        {...betaVersions([]), 'bundleId': 'other.app'},
        betaVersions([beta('invalid', '14')]),
        betaVersions([beta('1.0.2', 'invalid')]),
        betaVersions([
          {...beta('1.0.2', '14'), 'expiresAt': 'invalid'},
        ]),
        betaVersions([
          {...beta('1.0.2', '14'), 'audience': 'unknown'},
        ]),
      ]) {
        await expectLater(
          AppUpdateService(
            platform: TargetPlatform.iOS,
            lookup: (_) async => data,
          ).check(installed),
          throwsFormatException,
        );
      }
      await expectLater(
        AppUpdateService(
          platform: TargetPlatform.iOS,
          lookup: (_) async => throw const SocketException('Offline'),
        ).check(installed),
        throwsA(isA<SocketException>()),
      );
    },
  );

  test(
    'Does not trust missing apps, mismatched bundles, or invalid store versions',
    () async {
      for (final data in <Map<String, dynamic>>[
        {'results': []},
        storeVersion('2.0.0', bundle: 'another.app'),
        storeVersion('not-a-version'),
        {},
      ]) {
        await expectLater(
          publicStore(lookup: (_) async => data).check(installed),
          throwsFormatException,
        );
      }
    },
  );

  test('Android delegates update availability to Google Play', () async {
    final result = await AppUpdateService(
      platform: TargetPlatform.android,
      iosDistribution: () async => throw StateError('Not iOS'),
    ).check(installed);
    expect(result.url, AppUpdateService.playStoreUrl);
    expect(result.actionLabel, 'Open Google Play');
  });

  test(
    'Falls back to installing TestFlight if its update page cannot open',
    () async {
      final opened = <Uri>[];
      final service = AppUpdateService(
        platform: TargetPlatform.iOS,
        iosDistribution: () async => 'testflight',
        lookup: (_) async => betaVersions([beta('1.0.1', '14')]),
        openUrl: (uri) async {
          opened.add(uri);
          return opened.length == 2;
        },
      );
      expect(await service.open(await service.check(installed)), isTrue);
      expect(opened, [
        AppUpdateService.testFlightUrl,
        AppUpdateService.installTestFlightUrl,
      ]);
    },
  );

  test(
    'Opening failures return a result instead of escaping into the UI',
    () async {
      final service = AppUpdateService(
        platform: TargetPlatform.iOS,
        iosDistribution: () async => 'testflight',
        lookup: (_) async => betaVersions([beta('1.0.1', '14')]),
        openUrl: (_) async => throw StateError('Unavailable'),
      );
      expect(await service.open(await service.check(installed)), isFalse);
    },
  );

  testWidgets(
    'Shows installed version, checks once while busy, and opens the update page',
    (tester) async {
      final response = Completer<Map<String, dynamic>>();
      var calls = 0;
      Uri? opened;
      final service = publicStore(
        lookup: (_) {
          calls++;
          return response.future;
        },
        openUrl: (uri) async {
          opened = uri;
          return true;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CheckForUpdatesTile(service: service)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Installed 1.0.1 (13)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('checkForUpdates')));
      await tester.pump();
      expect(find.text('Checking…'), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.byKey(const Key('checkForUpdates'))).onTap,
        isNull,
      );
      await tester.tap(find.byKey(const Key('checkForUpdates')));
      await tester.pump();
      expect(calls, 1);
      response.complete(storeVersion('1.0.2'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsOneWidget);
      await tester.tap(find.text('Open App Store'));
      await tester.pumpAndSettle();
      expect(opened, AppUpdateService.appStoreUrl);
      expect(
        tester.widget<ListTile>(find.byKey(const Key('checkForUpdates'))).onTap,
        isNotNull,
      );
    },
  );

  testWidgets(
    'Offline errors explain retry and do not claim the app is up to date',
    (tester) async {
      var offline = true;
      final service = publicStore(
        lookup: (_) async {
          if (offline) throw const SocketException('Offline');
          return storeVersion('1.0.1');
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CheckForUpdatesTile(service: service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkForUpdates')));
      await tester.pumpAndSettle();
      expect(find.text('Could not check for updates'), findsOneWidget);
      expect(find.text('You’re up to date'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      offline = false;
      await tester.tap(find.byKey(const Key('checkForUpdates')));
      await tester.pumpAndSettle();
      expect(find.text('You’re up to date'), findsOneWidget);
      expect(find.text('Open App Store'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Leaving Settings during a check does not update a disposed widget',
    (tester) async {
      final response = Completer<Map<String, dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CheckForUpdatesTile(
              service: publicStore(lookup: (_) => response.future),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('checkForUpdates')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      response.complete(storeVersion('1.0.2'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
