import 'package:dali_camera_platform/dali_camera_platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Real audio startup and rapid toggles preserve manual capture', (
    tester,
  ) async {
    final host = CameraHostApi();
    expect(
      await host.recover(),
      isNull,
      reason: 'Save an existing retained photo before testing.',
    );
    PhotoHandle? photo;
    var successfulStarts = 0;
    try {
      expect((await host.start(false)).ready, isTrue);
      await host.configurePhotoLocation(false, false);
      for (var i = 0; i < 3; i++) {
        final listening = await host
            .setVoiceEnabled(true)
            .timeout(const Duration(seconds: 15));
        if (listening) successfulStarts++;
        expect(await host.setVoiceEnabled(false), isFalse);
      }
      // Overlapping enable/disable exercises cancellation of pending audio startup.
      final enabling = host.setVoiceEnabled(true);
      final disabling = host.setVoiceEnabled(false);
      await enabling.timeout(const Duration(seconds: 15));
      expect(await disabling.timeout(const Duration(seconds: 15)), isFalse);
      await host.stop();
      expect((await host.start(false)).ready, isTrue);
      final resumed = await host
          .setVoiceEnabled(true)
          .timeout(const Duration(seconds: 15));
      if (resumed) successfulStarts++;
      expect(await host.setVoiceEnabled(false), isFalse);
      photo = await host.capture(false, null);
      expect(photo.unsaved, isTrue);
      expect((await host.recover())?.id, photo.id);
      debugPrint(
        'DEVICE_VOICE_STARTS=$successfulStarts/4; manual capture passed',
      );
      expect(
        successfulStarts,
        4,
        reason: 'On-device speech or microphone access unavailable',
      );
    } finally {
      if (photo != null) await host.discard(photo);
      try {
        await host.setVoiceEnabled(false);
      } finally {
        await host.stop();
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
