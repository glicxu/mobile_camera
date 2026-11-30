import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/photo_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show FakeHost;

class CleanupTrackingHost extends FakeHost {
  int cleanupCalls = 0;

  @override
  Future<void> reconcilePrivatePhotos(List<String> paths) async {
    cleanupCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Restores captured and imported photos under the current iOS container', () {
    const old =
        '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/Dali';
    const current =
        '/var/mobile/Containers/Data/Application/NEW/Library/Application Support/Dali';
    for (final filename in [
      'photo-original.jpg',
      'photo-styled.jpg',
      'import-picked.heic',
    ]) {
      expect(
        restorePrivatePhotoPath('$old/$filename', current),
        '$current/$filename',
      );
    }
  });

  test('Leaves other platform paths and unrelated files alone', () {
    const android = '/data/user/0/com.dalifin.camera/files/photo-one.jpg';
    expect(restorePrivatePhotoPath(android, null), android);
    expect(
      restorePrivatePhotoPath('/tmp/photo-one.jpg', '/current'),
      '/tmp/photo-one.jpg',
    );
    const nested =
        '/old/Library/Application Support/Dali/photo-folder/other.jpg';
    expect(restorePrivatePhotoPath(nested, '/current'), nested);
  });

  test(
    'Never cleans up photos when persisted history cannot be restored',
    () async {
      SharedPreferences.setMockInitialValues({'history': 'invalid JSON'});
      final host = CleanupTrackingHost();
      final camera = CameraController(host: host);
      await camera.initialize();
      expect(host.cleanupCalls, 0);
      expect(camera.canCapture, isTrue);
      await camera.pause();
      camera.dispose();
    },
  );
}
