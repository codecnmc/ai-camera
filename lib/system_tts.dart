import 'package:flutter/services.dart';

class SystemTts {
  static const _channel = MethodChannel('app.smartphoto/tts');

  Future<void> test() => speak('请放松肩膀，身体微微侧向镜头。');

  Future<void> speak(String text) async {
    try {
      await _channel
          .invokeMethod<void>('speak', text)
          .timeout(const Duration(seconds: 22));
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> stop() => _channel.invokeMethod<void>('stop');
}
