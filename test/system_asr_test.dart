import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/voice_settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.smartphoto/asr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const ttsChannel = MethodChannel('app.smartphoto/tts');
  setUp(() {
    messenger.setMockMethodCallHandler(ttsChannel, (_) async => null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(ttsChannel, null);
  });

  testWidgets('有系统识别但无端侧能力时不允许离线测试，联网识别仅点击后启动', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'capabilities') {
        return {'available': true, 'offline': false};
      }
      if (call.method == 'listen') return '帮我拍一张照片';
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: VoiceSettingsPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('系统识别测试'));
    await tester.tap(find.text('系统识别测试'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'listen'), isEmpty);
    final offline = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '测试系统离线识别'),
    );
    expect(offline.onPressed, isNull);
    final online = find.text('测试系统识别（可能联网）');
    await tester.scrollUntilVisible(online, 200);
    await tester.ensureVisible(online);
    await tester.pumpAndSettle();
    await tester.tap(online);
    await tester.pumpAndSettle();
    expect(
      calls.where((call) => call.method == 'listen').single.arguments,
      false,
    );
    expect(find.text('识别结果：帮我拍一张照片'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(calls.last.method, 'stop');
  });

  testWidgets('离线系统识别权限拒绝后允许重试', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    var tries = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capabilities') {
        return {'available': true, 'offline': true};
      }
      if (call.method == 'listen') {
        expect(call.arguments, true);
        if (++tries == 1) {
          throw PlatformException(
            code: 'asr_error',
            message: '麦克风权限被拒绝，请允许后重试',
          );
        }
        return '拍照';
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: VoiceSettingsPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('系统识别测试'));
    await tester.tap(find.text('系统识别测试'));
    await tester.pumpAndSettle();
    final button = find.text('测试系统离线识别');
    await tester.scrollUntilVisible(button, 200);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('麦克风权限被拒绝，请允许后重试'), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('识别结果：拍照'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('内置识别展示实时文字，点击说完了提交音频并保留最终结果', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final pending = Completer<String>();
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'capabilities') {
        return {'available': false, 'offline': false};
      }
      if (call.method == 'listenLocal') {
        expect(call.arguments, 'preview');
        return pending.future;
      }
      if (call.method == 'endSpeech') pending.complete('切换到风景模式');
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: VoiceSettingsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始测试'));
    await tester.pumpAndSettle();
    expect(find.text('正在准备…'), findsOneWidget);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('ready')),
      (_) {},
    );
    await tester.pump();
    expect(find.text('可以说话了'), findsOneWidget);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('partial', '切换到')),
      (_) {},
    );
    await tester.pump();
    expect(find.text('切换到'), findsOneWidget);
    await tester.tap(find.text('说完了'));
    await tester.pumpAndSettle();
    expect(methods, contains('endSpeech'));
    expect(methods, isNot(contains('stop')));
    expect(find.text('切换到风景模式'), findsOneWidget);
    expect(find.text('再试一次'), findsOneWidget);
  });
}
