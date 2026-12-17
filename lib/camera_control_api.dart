import 'dart:async';

/// UI 与后续 AI 共用的白名单。仅调节参数，不允许远程触发拍照或保存。
class CameraControlRequest {
  const CameraControlRequest({
    this.zoom,
    this.ev,
    this.flash,
    this.iso,
    this.exposureTimeNs,
    this.whiteBalance,
    this.focusDiopters,
    this.autoExposure = false,
    this.autoFocus = false,
  });
  final double? zoom, ev, focusDiopters;
  final String? flash;
  final int? iso, exposureTimeNs, whiteBalance;
  final bool autoExposure, autoFocus;

  factory CameraControlRequest.fromJson(Map<String, dynamic> json) {
    const keys = {
      'zoom',
      'ev',
      'flash',
      'iso',
      'exposureTimeNs',
      'whiteBalance',
      'focusDiopters',
      'autoExposure',
      'autoFocus',
    };
    if (json.keys.any((key) => !keys.contains(key))) {
      throw const FormatException('未知相机控制参数');
    }
    double? number(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! num || !value.isFinite) {
        throw FormatException('$key 必须是有限数值');
      }
      return value.toDouble();
    }

    int? integer(String key) {
      final value = number(key);
      if (value != null && value != value.roundToDouble()) {
        throw FormatException('$key 必须是整数');
      }
      return value?.toInt();
    }

    for (final key in ['autoExposure', 'autoFocus']) {
      if (json.containsKey(key) && json[key] is! bool) {
        throw FormatException('$key 必须为布尔值');
      }
    }
    final flash = json['flash'];
    if (flash != null && !['off', 'auto', 'always', 'torch'].contains(flash)) {
      throw const FormatException('无效闪光模式');
    }
    final request = CameraControlRequest(
      zoom: number('zoom'),
      ev: number('ev'),
      flash: flash as String?,
      iso: integer('iso'),
      exposureTimeNs: integer('exposureTimeNs'),
      whiteBalance: integer('whiteBalance'),
      focusDiopters: number('focusDiopters'),
      autoExposure: json['autoExposure'] == true,
      autoFocus: json['autoFocus'] == true,
    );
    if (request.autoExposure &&
        (request.iso != null || request.exposureTimeNs != null)) {
      throw const FormatException('自动曝光不能与手动 ISO/快门同时设置');
    }
    if (request.ev != null &&
        (request.iso != null || request.exposureTimeNs != null)) {
      throw const FormatException('手动曝光不能同时设置 EV 补偿');
    }
    if (request.autoFocus && request.focusDiopters != null) {
      throw const FormatException('自动和手动对焦不能同时设置');
    }
    return request;
  }
}

class CameraControlApi {
  Future<void> Function(CameraControlRequest)? _apply;
  Map<String, dynamic> Function()? _state;
  void attach(
    Future<void> Function(CameraControlRequest) apply,
    Map<String, dynamic> Function() state,
  ) {
    _apply = apply;
    _state = state;
  }

  void detach() {
    _apply = null;
    _state = null;
  }

  Map<String, dynamic> snapshot() => _state?.call() ?? {'available': false};
  Future<void> apply(CameraControlRequest request) {
    final handler = _apply;
    if (handler == null) throw StateError('拍照页未打开');
    return handler(request);
  }
}
