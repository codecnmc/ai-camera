import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/voice_settings_page.dart';

void main() {
  testWidgets('旧版共用语音配置迁移为独立值，修改识别不会覆盖回复', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'smartphoto.voice.v1': jsonEncode({
        'speech': '外部服务',
        'reply': '外部服务',
        'endpoint': 'https://example.com/old',
        'model': 'old-model',
        'token': 'test-only-key',
      }),
    });
    await tester.pumpWidget(const MaterialApp(home: VoiceSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('已将旧版共用配置复制'), findsOneWidget);
    final asr = find.byKey(const ValueKey('asr-endpoint'));
    await tester.ensureVisible(asr);
    await tester.enterText(asr, 'https://example.com/asr');
    final button = find.text('保存语音配置');
    await tester.scrollUntilVisible(
      button,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    final raw = await const FlutterSecureStorage().read(
      key: 'smartphoto.voice.v2',
    );
    final data = jsonDecode(raw!) as Map<String, dynamic>;
    expect(data['asr']['endpoint'], 'https://example.com/asr');
    expect(data['tts']['endpoint'], 'https://example.com/old');
    expect(data['asr']['token'], 'test-only-key');
    expect(data['tts']['token'], 'test-only-key');
  });
}
