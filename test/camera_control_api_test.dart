import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/camera_control_api.dart';
import 'package:smart_photo_camera/voice_camera_command.dart';

void main() {
  test('AI 控制拒绝未知操作、非有限数值和互斥参数', () {
    for (final json in <Map<String, dynamic>>[
      {'capture': true},
      {'zoom': double.nan},
      {'ev': double.infinity},
      {'iso': 100.5},
      {'iso': 100, 'autoExposure': true},
      {'exposureTimeNs': 8000000, 'ev': 1},
      {'flash': 'invalid'},
      {'autoFocus': true, 'focusDiopters': 1},
    ]) {
      expect(() => CameraControlRequest.fromJson(json), throwsFormatException);
    }
    final value = CameraControlRequest.fromJson({
      'iso': 400,
      'exposureTimeNs': 8000000,
    });
    expect(value.iso, 400);
  });
  test('接口仅在相机绑定期间可调用，错误传回调用方', () async {
    final api = CameraControlApi();
    expect(api.snapshot()['available'], false);
    expect(
      () => api.apply(const CameraControlRequest(zoom: 2)),
      throwsStateError,
    );
    api.attach(
      (_) => Future.error(ArgumentError('超出范围')),
      () => {'available': true},
    );
    await expectLater(
      api.apply(const CameraControlRequest(zoom: 1000)),
      throwsArgumentError,
    );
    api.detach();
    expect(api.snapshot()['available'], false);
  });
  test('语音只执行白名单命令，否定和任意话语不能触发拍照', () {
    VoiceCameraCommand? parse(String text) =>
        parseVoiceCameraCommand(text, zoom: 1, ev: 0);
    expect(parse('请帮我拍一张照片')!.action, VoiceCameraAction.capture);
    expect(parse('不要拍照'), isNull);
    expect(parse('今天天气怎么样'), isNull);
    expect(parse('帮我看看这个场景')!.action, VoiceCameraAction.scene);
    expect(parse('放大一点')!.request!.zoom, closeTo(1.2, .001));
    expect(parse('ISO 400')!.request!.iso, 400);
    expect(parse('曝光归零')!.request!.autoExposure, true);
    expect(parse('强制闪光')!.request!.flash, 'always');
  });
}
