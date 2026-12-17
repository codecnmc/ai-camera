import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image;
import 'package:smart_photo_camera/creation_service.dart';
import 'package:smart_photo_camera/scene_coach.dart';
import 'package:smart_photo_camera/vision_connection_test.dart';

void main() {
  test('兼容 VoVoAPI 域名、版本前缀、完整地址和自定义网关', () async {
    const target = 'https://vision.example/v1/responses';
    for (final address in [
      'https://vision.example',
      'https://vision.example/',
      'https://vision.example/v1/',
      target,
      '$target/',
    ]) {
      expect(sceneChatEndpoint(address).toString(), address);
    }
    expect(sceneChatEndpoint('https://example.com/api/v3')!.path, '/api/v3');
    expect(sceneChatEndpoint('http://vision.example'), isNull);
    expect(sceneChatEndpoint('https://example.org?x=1'), isNull);
    final service = CreationService(
      clientFactory: () => MockClient((request) async {
        expect(request.url.toString(), 'https://vision.example/v1/models');
        expect(request.headers['Authorization'], 'Bearer test');
        expect(request.followRedirects, isFalse);
        return http.Response(
          '{"data":[{"id":"model-b"},{"id":"model-a"},{"id":"model-b"}]}',
          200,
        );
      }),
    );
    expect(
      await service.listModels(
        Uri.parse('https://vision.example/v1/models'),
        'test',
      ),
      ['model-a', 'model-b'],
    );
  });
  testWidgets('先测文字，再核对实际发送的样图，失败后可重试', (tester) async {
    final endpoint = Uri.parse('https://example.com/custom/responses');
    var requests = 0;
    var correct = false;
    final service = CreationService(
      clientFactory: () => MockClient((request) async {
        requests++;
        expect(request.url, endpoint);
        expect(request.headers['Authorization'], 'Bearer demo');
        final payload = jsonDecode(utf8.decode(request.bodyBytes));
        expect(payload['model'], 'test');
        final content = payload['input'].last['content'];
        if (requests == 1) return http.Response('', 401);
        var reply = '收到';
        if (content is List) {
          expect(content.last['type'], 'input_image');
          final url = content.last['image_url'] as String;
          final picture = image.decodeJpg(base64Decode(url.split(',').last))!;
          final center = picture.getPixel(128, 128);
          final color = center.r > 150
              ? '红'
              : center.g > 150
              ? '绿'
              : '蓝';
          final corner = picture.getPixel(50, 50);
          final shape = corner.r > 230 && corner.g > 230 ? '圆形' : '正方形';
          reply = correct ? '$color色$shape' : '收到';
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'output': [
                {'type': 'reasoning'},
                {
                  'type': 'message',
                  'content': [
                    {'type': 'output_text', 'text': reply},
                  ],
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VisionConnectionTest(
            validate: () => (endpoint: endpoint, model: 'test', token: 'demo'),
            service: service,
            saving: false,
            onTesting: (_) {},
          ),
        ),
      ),
    );
    expect(requests, 0);
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请检查 API Key'), findsOneWidget);
    expect(requests, 1);
    await tester.tap(find.text('重新测试'));
    await tester.pumpAndSettle();
    expect(requests, 3);
    expect(find.text('回复与预期不符'), findsOneWidget);
    correct = true;
    await tester.tap(find.text('重新测试'));
    await tester.pumpAndSettle();
    expect(requests, 5);
    expect(find.textContaining('识别结果'), findsOneWidget);
    expect(find.textContaining('通过 ·'), findsNWidgets(2));
  });

  testWidgets('视觉设置使用表单当前值，修改后撤销旧的测试状态', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSceneSettings(context),
              child: const Text('配置'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    expect(find.text('使用 VoVoAPI'), findsNothing);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
    await tester.enterText(
      find.byType(TextField).at(0),
      'https://example.com/v1/responses',
    );
    await tester.enterText(find.byType(TextField).at(1), 'original');
    await tester.enterText(find.byType(TextField).at(2), 'demo');
    final old = tester.widget<VisionConnectionTest>(
      find.byType(VisionConnectionTest),
    );
    expect(old.validate()!.token, 'demo');
    await tester.enterText(
      find.byType(TextField).at(0),
      'https://vision.example/v1/responses',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField).at(2), 'test');
    await tester.enterText(find.byType(TextField).at(1), 'updated');
    final current = tester.widget<VisionConnectionTest>(
      find.byType(VisionConnectionTest),
    );
    expect(current.key, isNot(old.key));
    expect(current.validate()!.model, 'updated');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect((await readSceneSettings())!.model, 'updated');
    expect(
      (await readSceneSettings())!.endpoint.toString(),
      'https://vision.example/v1/responses',
    );
  });
}
