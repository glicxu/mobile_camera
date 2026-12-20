import 'dart:async';

import 'package:dali_camera/camera_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

class VoiceHost extends FakeHost {
  Object? startupError;
  bool failPause = false;
  Completer<bool>? startupReply;

  @override
  Future<bool> setVoiceEnabled(bool enabled) async {
    if (!enabled) {
      if (failPause) throw StateError('Audio teardown failed');
      return false;
    }
    if (startupError != null) throw startupError!;
    return startupReply?.future ?? true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Audio startup failure stays readable and manual capture remains usable',
    () async {
      final host = VoiceHost()
        ..startupError = PlatformException(
          code: 'voice_audio_unavailable',
          message: 'Session activation failed',
          details: 'Stacktrace: Runner + 19312',
        );
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      await camera.setVoice(true);
      expect(camera.voice, isFalse);
      expect(camera.voicePreferred, isTrue);
      expect(
        camera.voiceNotice,
        contains('You can still use the shutter button'),
      );
      expect(camera.viewfinderMessage, isNot(contains('PlatformException')));
      expect(camera.viewfinderMessage, isNot(contains('Stacktrace')));
      expect(camera.canCapture, isTrue);

      host.startupError = null;
      await camera.setVoice(true);
      expect(camera.voice, isTrue);
      expect(camera.voiceNotice, isNull);
      expect(camera.message, isNull);
      camera.dispose();
    },
  );

  test(
    'Inactive permission completion pauses quietly and accepts native resume',
    () async {
      final host = VoiceHost()
        ..startupError = PlatformException(code: 'voice_paused');
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final message = camera.message;
      await camera.setVoice(true);
      expect(camera.voice, isFalse);
      expect(camera.voiceStatus, 'Paused');
      expect(camera.message, message);
      camera.voiceState(true, 'Listening on device');
      expect(camera.voice, isTrue);
      camera.dispose();
    },
  );

  test(
    'Late successful startup cannot re-enable voice after camera pauses',
    () async {
      final host = VoiceHost()..startupReply = Completer<bool>();
      final camera = CameraController(host: host, register: false);
      await camera.initialize();
      final enabling = camera.setVoice(true);
      // Let persistence complete so the native startup request is pending.
      await Future<void>.delayed(Duration.zero);
      camera.foreground = false;
      await camera.pause();
      host.startupReply!.complete(true);
      await enabling;
      expect(camera.voice, isFalse);
      expect(camera.voicePreferred, isTrue);
      camera.dispose();
    },
  );

  test('Camera is ready while voice authorization is pending', () async {
    final host = VoiceHost()..startupReply = Completer<bool>();
    final camera = CameraController(host: host, register: false)
      ..voicePreferred = true;
    await camera.initialize();
    expect(camera.canCapture, isTrue);
    host.startupReply!.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(camera.voice, isTrue);
    camera.dispose();
  });

  test('Optional feature failures preserve an unsaved photo warning', () async {
    final host = VoiceHost()..failSave = true;
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    await camera.setVoice(true);
    await camera.capturePhoto();
    final recoveryMessage = camera.message;
    expect(camera.original!.unsaved, isTrue);
    expect(recoveryMessage, contains('Retry save'));
    camera.error('analysis', 'Stacktrace');
    camera.error('speech', 'Stacktrace');
    expect(camera.message, recoveryMessage);
    expect(camera.voiceNotice, isNotNull);
    host.failSave = false;
    await camera.saveSelected();
    expect(camera.original!.unsaved, isFalse);
    await camera.returnToCamera();
    expect(camera.message, isNull);
    expect(camera.voiceNotice, isNull);
    expect(camera.canCapture, isTrue);
    camera.dispose();
  });

  test('Camera stops even when audio teardown fails', () async {
    final host = VoiceHost()..failPause = true;
    final camera = CameraController(host: host, register: false);
    await camera.initialize();
    await camera.setVoice(true);
    camera.foreground = false;
    await camera.pause();
    expect(host.stops, 1);
    expect(camera.canCapture, isFalse);
    expect(camera.voice, isFalse);
    camera.dispose();
  });
}
