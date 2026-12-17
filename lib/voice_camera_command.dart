import 'camera_control_api.dart';

enum VoiceCameraAction {
  capture,
  switchLens,
  beauty,
  filters,
  scene,
  pose,
  control,
  apply,
  decline,
  guidance,
  silence,
  local,
  front,
  rear,
  status,
  lock,
  timer3,
  timer10,
  timerOff,
}

typedef VoiceCameraCommand = ({
  VoiceCameraAction action,
  CameraControlRequest? request,
});

VoiceCameraCommand? parseVoiceCameraCommand(
  String text, {
  required double zoom,
  required double ev,
}) {
  final value = text
      .replaceAll(RegExp(r'[\s，。！？、,!?]'), '')
      .toLowerCase()
      .replaceFirst(RegExp(r'^(?:请)?(?:帮我)?(?:把)?'), '')
      .replaceAll('负', '-')
      .replaceAll('正', '+')
      .replaceAll('一百二十五分之一', '125分之一')
      .replaceAll('二百五十分之一', '250分之一')
      .replaceAll('六十分之一', '60分之一')
      .replaceAll('一百分之一', '100分之一')
      .replaceAll('四百', '400')
      .replaceAll('八百', '800')
      .replaceAll('两百', '200')
      .replaceAll('二百', '200')
      .replaceAll('一百', '100')
      .replaceAll('两米', '2米')
      .replaceAll('一米', '1米')
      .replaceAll('半米', '0.5米')
      .replaceAll('一点五倍', '1.5倍')
      .replaceAll('两倍', '2倍')
      .replaceAll('二倍', '2倍')
      .replaceAll('一倍', '1倍')
      .replaceAll('三倍', '3倍')
      .replaceAll('四倍', '4倍')
      .replaceAll('五倍', '5倍')
      .replaceAll('零点三', '0.3')
      .replaceAll('零点五', '0.5')
      .replaceAll('零点七', '0.7');
  if (value.isEmpty || RegExp('不要|别|不用|不想|先不|能否|可以吗|怎么拍照').hasMatch(value)) {
    return null;
  }
  if (RegExp(r'^(请)?(帮我)?(拍照|拍一张|拍一张照片)$').hasMatch(value)) {
    return (action: VoiceCameraAction.capture, request: null);
  }
  final action = switch (value) {
    '应用建议' ||
    '应用这些建议' ||
    '确认应用' ||
    '采用建议' ||
    '按建议调整' => VoiceCameraAction.apply,
    '取消建议' || '放弃建议' || '忽略建议' => VoiceCameraAction.decline,
    '开启语音引导' || '打开语音引导' || '开始指导' => VoiceCameraAction.guidance,
    '关闭语音引导' || '停止播报' => VoiceCameraAction.silence,
    '画面太暗' ||
    '画面太亮' ||
    '人太远' ||
    '人太近' ||
    '人拍不全' ||
    '人物太小' ||
    '太暗了' ||
    '太亮了' ||
    '本地分析' => VoiceCameraAction.local,
    '构图怎么样' || '镜头怎么调' || '镜头对吗' || '怎么构图' || '调参数' => VoiceCameraAction.scene,
    '当前参数' || '现在几倍' || '现在的参数' => VoiceCameraAction.status,
    '锁定对焦' || '锁焦' => VoiceCameraAction.lock,
    '切到前置' ||
    '切换到前置摄像头' ||
    '打开前置摄像头' ||
    '自拍' ||
    '前置镜头' => VoiceCameraAction.front,
    '切到后置' || '切换到后置摄像头' || '打开后置摄像头' || '后置镜头' => VoiceCameraAction.rear,
    '三秒倒计时' || '倒计时三秒' || '3秒倒计时' || '倒计时3秒' => VoiceCameraAction.timer3,
    '十秒倒计时' || '倒计时十秒' || '10秒倒计时' || '倒计时10秒' => VoiceCameraAction.timer10,
    '关闭倒计时' || '取消倒计时' => VoiceCameraAction.timerOff,
    '切换摄像头' || '切换镜头' || '切换前后摄' => VoiceCameraAction.switchLens,
    '打开美颜' || '美颜' => VoiceCameraAction.beauty,
    '打开滤镜' || '滤镜' => VoiceCameraAction.filters,
    '分析场景' || '看看这个场景' || '帮我看看这个场景' => VoiceCameraAction.scene,
    '选择姿势' || '打开姿势库' => VoiceCameraAction.pose,
    _ => null,
  };
  if (action != null) return (action: action, request: null);
  CameraControlRequest? request = switch (value) {
    '放大一点' => CameraControlRequest(zoom: zoom * 1.2),
    '缩小一点' => CameraControlRequest(zoom: zoom / 1.2),
    '恢复一倍' || '恢复1倍' => const CameraControlRequest(zoom: 1),
    '亮一点' => CameraControlRequest(ev: ev + .3),
    '暗一点' => CameraControlRequest(ev: ev - .3),
    '曝光归零' => const CameraControlRequest(autoExposure: true, ev: 0),
    '自动对焦' || '取消锁焦' => const CameraControlRequest(autoFocus: true),
    '自动闪光' => const CameraControlRequest(flash: 'auto'),
    '打开补光灯' || '常亮补光' => const CameraControlRequest(flash: 'torch'),
    '关闭补光灯' => const CameraControlRequest(flash: 'off'),
    '自动曝光' => const CameraControlRequest(autoExposure: true),
    '强制闪光' || '打开闪光灯' => const CameraControlRequest(flash: 'always'),
    '关闭闪光灯' => const CameraControlRequest(flash: 'off'),
    _ => null,
  };
  final z = RegExp(
    r'^(?:变焦|焦距|倍率|镜头|放大|缩小)?(?:到|调到|掉到|设为|设置为|调成|切到|拉到)?(\d+(?:\.\d+)?)倍$',
  ).firstMatch(value);
  if (z != null) request = CameraControlRequest(zoom: double.parse(z[1]!));
  final wb = RegExp(r'^白平衡(?:调到|设为|调成)?(自动|日光|阴天|白炽灯|荧光灯)$').firstMatch(value);
  if (wb != null) {
    request = CameraControlRequest(
      whiteBalance: const {
        '自动': 1,
        '日光': 5,
        '阴天': 6,
        '白炽灯': 2,
        '荧光灯': 3,
      }[wb[1]],
    );
  }
  final time = RegExp(r'^快门(?:速度)?(?:调到|设为)?(\d+)(毫秒|分之一秒)$').firstMatch(value);
  final ms = time == null ? null : int.tryParse(time[1]!);
  if (ms != null && ms > 0 && ms < 1000000) {
    request = CameraControlRequest(
      exposureTimeNs: time![2] == '毫秒' ? ms * 1000000 : (1e9 / ms).round(),
    );
  }
  final fraction = RegExp(r'^快门(?:速度)?(?:调到|设为)?1/(\d+)秒?$').firstMatch(value);
  if (fraction != null && (int.tryParse(fraction[1]!) ?? 0) > 0) {
    request = CameraControlRequest(
      exposureTimeNs: (1e9 / int.parse(fraction[1]!)).round(),
    );
  }
  final focus = RegExp(r'^对焦(?:到|距离)?(\d+(?:\.\d+)?)米$').firstMatch(value);
  if (focus != null && double.parse(focus[1]!) > 0) {
    request = CameraControlRequest(focusDiopters: 1 / double.parse(focus[1]!));
  }
  final iso = RegExp(r'^(?:iso|感光度)(?:调到|设为|设置为)?(\d+)$').firstMatch(value);
  if (iso != null) {
    final parsed = int.tryParse(iso[1]!);
    if (parsed != null) request = CameraControlRequest(iso: parsed);
  }
  final exposure = RegExp(
    r'^(?:曝光|ev)(?:调到|设为)?([+-]?\d+(?:\.\d+)?)$',
  ).firstMatch(value);
  if (exposure != null) {
    request = CameraControlRequest(ev: double.parse(exposure.group(1)!));
  }
  return request == null
      ? null
      : (action: VoiceCameraAction.control, request: request);
}
