import 'dart:async';
import 'package:flutter/services.dart';

class SystemAsr {
  static const _channel = MethodChannel('app.smartphoto/asr');

  Future<({bool available, bool offline})> capabilities() async {
    final result = await _channel.invokeMapMethod<String, bool>('capabilities');
    return (
      available: result?['available'] == true,
      offline: result?['offline'] == true,
    );
  }

  Future<String> listen({bool offline = true}) => _listen('listen', offline);

  Future<String> listenLocal({
    bool held = false,
    void Function()? onReady,
    void Function(String)? onPartial,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ready') onReady?.call();
      if (call.method == 'partial' && call.arguments is String) {
        onPartial?.call(call.arguments as String);
      }
    });
    try {
      return await _listen('listenLocal', onPartial == null ? held : 'preview');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  Future<String> _listen(String method, Object option) async {
    try {
      return await _channel
              .invokeMethod<String>(method, option)
              .timeout(const Duration(seconds: 25)) ??
          '';
    } on TimeoutException {
      await stop();
      rethrow;
    }
  }

  Future<void> endSpeech() => _channel.invokeMethod<void>('endSpeech');

  Future<void> stop() => _channel.invokeMethod<void>('stop');
}
