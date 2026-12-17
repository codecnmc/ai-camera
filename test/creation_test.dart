import 'dart:async';
import 'package:flutter/services.dart';
import 'package:smart_photo_camera/creation_result.dart';
import 'dart:io';
import 'package:smart_photo_camera/creation_history.dart';
import 'package:smart_photo_camera/settings_page.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_photo_camera/ai_creation_page.dart';
import 'package:smart_photo_camera/creation_service.dart';

void main() {
  testWidgets('生成图提示词可折叠，全屏支持缩放，保存使用原始图片', (tester) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    const channel = MethodChannel('app.smartphoto/gallery');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var saved = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      final file = File(call.arguments as String);
      expect(file.path, endsWith('.png'));
      expect(file.readAsBytesSync(), bytes);
      saved = true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SingleChildScrollView(
              child: CreationResult(bytes: bytes, prompt: '海边日落'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('海边日落'), findsNothing);
    await tester.runAsync(
      () => precacheImage(
        ResizeImage.resizeIfNeeded(1080, null, MemoryImage(bytes)),
        tester.element(find.byType(CreationResult)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('提示词'));
    await tester.pumpAndSettle();
    expect(find.text('海边日落'), findsOneWidget);
    await tester.ensureVisible(find.byIcon(Icons.open_in_full_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.open_in_full_rounded));
    await tester.pumpAndSettle();
    expect(
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).maxScale,
      8,
    );
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('保存到相册'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    await tester.runAsync(() async {
      await (button.onPressed! as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    expect(saved, isTrue);
  });
  test('历史会话按顺序保存编辑、参考图与生成结果', () async {
    final dir = await Directory.systemTemp.createTemp('yingka_history');
    addTearDown(() => dir.delete(recursive: true));
    final history = CreationHistory(directory: dir);
    final turn = CreationTurn('森林', null, '好的', '晨雾')
      ..preview = base64Decode('AQID');
    final first = history.save('123', [turn]);
    turn.prompt = '傍晚';
    turn.image = base64Decode('BAUG');
    await history.save('123', [turn]);
    await first;
    final restored = CreationHistory(directory: dir);
    expect((await restored.list()).single.title, '森林');
    final saved = (await restored.load('123')).single;
    expect(saved.prompt, '傍晚');
    expect(saved.preview, [1, 2, 3]);
    expect(saved.image, [4, 5, 6]);
    await history.save('1234', [turn]);
    final pending = history.save('125', [turn]);
    await history.delete({'123', '125'});
    await pending;
    expect((await history.list()).single.id, '1234');
    expect(await dir.list().length, 3);
    expect((await history.load('1234')).single.image, [4, 5, 6]);
  });
  testWidgets('测试生图使用当前表单且不写入密钥', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final service = CreationService(
      clientFactory: () => MockClient((request) async {
        expect(request.url.host, 'image.example');
        expect(request.headers['Authorization'], 'Bearer token');
        expect(jsonDecode(request.body)['model'], 'flower');
        return http.Response('', 429);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: ServiceConfigPage(voice: false, service: service)),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(
      fields.at(0),
      'https://image.example/v1/images/generations',
    );
    await tester.enterText(fields.at(1), 'flower');
    await tester.enterText(fields.at(2), 'token');
    await tester.ensureVisible(find.text('测试生图 API'));
    await tester.tap(find.text('测试生图 API'));
    await tester.pumpAndSettle();
    expect(find.textContaining('额度不足'), findsOneWidget);
    expect(
      await const FlutterSecureStorage().read(key: imageSettingsKey),
      isNull,
    );
    await tester.enterText(fields.at(1), 'other');
    await tester.pumpAndSettle();
    expect(find.textContaining('额度不足'), findsNothing);
  });

  testWidgets('发送后立刻上屏，失败后可重发', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'smartphoto.scene-ai.v1':
          '{"endpoint":"https://example.com/responses","model":"demo","token":"key"}',
    });
    final response = Completer<http.Response>();
    final service = CreationService(
      clientFactory: () => MockClient((_) => response.future),
    );
    await tester.pumpWidget(
      MaterialApp(home: AiCreationPage(service: service)),
    );
    await tester.enterText(find.byType(TextField), '给我一张春日写真');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('给我一张春日写真'), findsOneWidget);
    expect(find.text('正在思考…'), findsOneWidget);
    response.complete(http.Response('', 429));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '给我一张春日写真',
    );
  });

  test('域名和 Images 完整地址按参考图切换端点及表单', () async {
    final config = (
      endpoint: Uri.parse('https://vision.example/'),
      model: 'auto',
      token: 'test',
    );
    final service = CreationService(
      clientFactory: () => MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test');
        if (request.url.path.endsWith('/edits')) {
          expect(request.url.path, '/v1/images/edits');
          expect(
            request.headers['content-type'],
            contains('multipart/form-data'),
          );
          final body = latin1.decode(request.bodyBytes);
          expect(body, contains('name="image[]"'));
          expect(body, contains('image/jpeg'));
          expect(body, contains('name="model"'));
        } else {
          expect(request.url.path, '/v1/images/generations');
          expect(jsonDecode(request.body)['quality'], 'high');
        }
        return http.Response('{"b64_json":"AQID"}', 200);
      }),
    );
    expect(await service.generate(config, '花'), [1, 2, 3]);
    expect(
      await service.generate(config, '花', reference: base64Decode('AQID')),
      [1, 2, 3],
    );
    expect(
      imageEndpoint(
        Uri.parse('https://vision.example/v1/images/generations/'),
        edit: true,
      ).path,
      '/v1/images/edits',
    );
  });
  test('生图失败显示端点、状态码和脱敏原因', () async {
    final service = CreationService(
      clientFactory: () => MockClient(
        (_) async => http.Response(
          '{"error":{"message":"bad model private-token"}}',
          400,
        ),
      ),
    );
    try {
      await service.generate((
        endpoint: Uri.parse('https://example.com/v1'),
        model: 'auto',
        token: 'private-token',
      ), '花');
      fail('应报告失败');
    } on AiFailure catch (error) {
      expect(error.message, contains('/v1/images/generations'));
      expect(error.message, contains('HTTP 400'));
      expect(error.message, contains('bad model'));
      expect(error.message, isNot(contains('private-token')));
    }
  });
  test('Responses 创作使用原地址读图、获取草稿并按确认后的提示生成', () async {
    final uri = Uri.parse('https://example.com/private/responses');
    final config = (endpoint: uri, token: 'demo', model: 'test');
    final reference = base64Decode('AQID');
    final service = CreationService(
      clientFactory: () => MockClient((request) async {
        expect(request.url, uri);
        final body = jsonDecode(utf8.decode(request.bodyBytes));
        expect(
          body['input'].last['content'].last['image_url'],
          'data:image/jpeg;base64,AQID',
        );
        final output = body['tools'] == null
            ? {
                'type': 'message',
                'content': [
                  {
                    'type': 'output_text',
                    'text': jsonEncode({'reply': '好', 'prompt': '海边'}),
                  },
                ],
              }
            : {'type': 'image_generation_call', 'result': 'BAUG'};
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'output': [output],
            }),
          ),
          200,
        );
      }),
    );
    final draft = await service.discuss(config, [], '换背景', null, reference);
    expect(draft.prompt, '海边');
    expect(await service.generate(config, draft.prompt, reference: reference), [
      4,
      5,
      6,
    ]);
  });

  testWidgets('追问、编辑和确认分步执行，重复点击只请求一次', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'smartphoto.scene-ai.v1': jsonEncode({
        'endpoint': 'https://chat.example/v1/chat/completions',
        'model': 'chat',
        'token': 'test-chat',
      }),
      imageSettingsKey: jsonEncode({
        'endpoint': 'https://image.example/v1/',
        'model': 'image',
        'token': 'test-image',
      }),
    });
    final requests = <http.Request>[];
    final pending = Completer<http.Response>();
    final service = CreationService(
      clientFactory: () => MockClient((req) async {
        requests.add(req);
        if (req.url.host == 'image.example') return pending.future;
        final reply = requests.length == 1
            ? {'reply': '想在哪拍？', 'prompt': null}
            : {'reply': '试试夕阳侧光', 'prompt': '海边人像'};
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': jsonEncode(reply)},
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: AiCreationPage(service: service)),
    );
    Future<void> send(String text) async {
      await tester.enterText(find.byType(TextField).last, text);
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
    }

    await send('拍一张');
    expect(find.text('想在哪拍？'), findsOneWidget);
    final confirm = find.text('确认提示词并生成');
    expect(confirm, findsNothing);
    await send('海边');
    expect(requests, hasLength(2));
    expect(requests.last.body, contains('想在哪拍？'));
    expect(requests.last.headers['Authorization'], 'Bearer test-chat');
    await tester.enterText(find.byType(TextFormField), '');
    await tester.pump();
    await tester.enterText(find.byType(TextFormField), '傍晚海边，人物回头');
    await tester.pumpAndSettle();
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    expect(requests.last.url.path, '/v1/images/generations');
    expect(requests.last.headers['Authorization'], 'Bearer test-image');
    expect(jsonDecode(requests.last.body)['prompt'], '傍晚海边，人物回头');
    pending.complete(http.Response('', 429));
    await tester.pumpAndSettle();
    expect(find.textContaining('额度不足'), findsOneWidget);
    expect(confirm, findsOneWidget);
  });

  test('支持 Base64 和独立 HTTPS 图片地址，下载不附带模型凭据', () async {
    final config = (
      endpoint: Uri.parse('https://image.example/v1/images/generations'),
      model: 'image',
      token: 'test',
    );
    for (final inline in [true, false]) {
      final service = CreationService(
        clientFactory: () => MockClient((req) async {
          if (req.method == 'GET') {
            expect(req.headers.containsKey('Authorization'), isFalse);
            return http.Response.bytes([1, 2, 3], 200);
          }
          return http.Response(
            jsonEncode({
              'data': [
                inline
                    ? {'b64_json': 'AQID'}
                    : {'url': 'https://cdn.example/photo.png'},
              ],
            }),
            200,
          );
        }),
      );
      expect(await service.generate(config, '花'), [1, 2, 3]);
    }
  });
}
