import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/professional_camera.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('CameraX 返回的索引按步长换算 EV，归零不漂移', () {
    final previous = CameraPlatform.instance;
    addTearDown(() => CameraPlatform.instance = previous);
    CameraPlatform.instance = AndroidCameraCameraX();
    expect(ProfessionalCamera.exposureEv(-24, 1 / 3), closeTo(-8, .001));
    expect(ProfessionalCamera.exposureEv(3, 1 / 3), closeTo(1, .001));
    expect(ProfessionalCamera.exposureEv(0, 1 / 3), 0);
  });
}
