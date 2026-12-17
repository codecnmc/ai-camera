import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/voice_settings_page.dart';
import 'package:smart_photo_camera/scene_coach.dart';

void main() {
  const channel = MethodChannel('app.smartphoto/tts');
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('首次启动时视觉服务留空', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect(await readSceneSettings(), isNull);
  });

  for (final fail in [false, true]) {
    testWidgets(fail ? '系统 TTS 失败时显示恢复提示' : '系统 TTS 调用原生朗读并显示完成', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({});
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'speak' && fail) {
              throw PlatformException(code: 'tts_language');
            }
            return null;
          });
      await tester.pumpWidget(const MaterialApp(home: VoiceSettingsPage()));
      await tester.pumpAndSettle();
      final button = find.text('测试系统中文朗读');
      await tester.scrollUntilVisible(button, 250);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        calls.where((call) => call.method == 'speak').single.arguments,
        '请放松肩膀，身体微微侧向镜头。',
      );
      expect(
        find.textContaining(fail ? '系统离线中文朗读不可用' : '系统中文朗读已完成'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(calls.last.method, 'stop');
    });
  }
}
