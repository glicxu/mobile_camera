import 'dart:io';

import 'package:dali_camera/camera_controller.dart';
import 'package:dali_camera/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Launch a new profile process per sample. Check both sides of the bridge:
// a visible native preview alone does not guarantee an enabled shutter.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final timer = Stopwatch()..start();
  final camera = CameraController();
  runApp(DaliApp(controller: camera));
  const diagnostics = MethodChannel('dali/preview-diagnostics');
  while (timer.elapsed < const Duration(seconds: 20)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (!camera.canCapture) continue;
    final status = await diagnostics.invokeMapMethod<String, dynamic>('status');
    if (status?['previewReady'] == true && camera.canCapture) {
      await WidgetsBinding.instance.endOfFrame;
      if (!camera.canCapture) continue;
      final report = File('${Directory.systemTemp.path}/camera-ready-$pid.txt');
      await report.writeAsString('${timer.elapsedMilliseconds}', flush: true);
      debugPrint('COLD_PREVIEW_READY main_ms=${timer.elapsedMilliseconds}');
      return;
    }
  }
  debugPrint('COLD_PREVIEW_TIMEOUT');
}
