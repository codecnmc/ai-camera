import 'dart:io';
import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';

class ProfessionalCamera {
  static const _channel = MethodChannel('app.smartphoto/camera-controls');
  String? _cameraName;
  Map<String, dynamic> _session() {
    final platform = CameraPlatform.instance;
    if (!Platform.isAndroid ||
        platform is! AndroidCameraCameraX ||
        _cameraName == null) {
      throw UnsupportedError('当前平台未提供专业相机控制');
    }
    final control = platform.cameraControl;
    return {
      'cameraName': _cameraName,
      'control': control.pigeon_instanceManager.getIdentifier(control),
    };
  }

  Future<Map<String, dynamic>> capabilities(String cameraName) async {
    _cameraName = cameraName;
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
            'capabilities',
            _session(),
          ) ??
          {};
    } catch (_) {
      return {};
    }
  }

  Future<void> apply(Map<String, dynamic> values) =>
      _channel.invokeMethod<void>('apply', {...values, ..._session()});

  // CameraX 0.6.30 的 setExposureOffset 实际返回档位索引，其他平台返回 EV。
  static double exposureEv(double returned, double step) =>
      CameraPlatform.instance is AndroidCameraCameraX
      ? returned * step
      : returned;
}
