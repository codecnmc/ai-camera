import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/pose_library.dart';
import 'package:smart_photo_camera/pose_manager.dart';
import 'package:smart_photo_camera/creation_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('个人姿势支持创建、换图、更新和删除，重载后保留修改', () async {
    final folder = await Directory.systemTemp.createTemp('poses_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await folder.delete(recursive: true);
    });
    final first = PosePreset.personal(
      'pose_1',
      '回眸',
      '转身',
      false,
      base64Decode('AQID'),
    );
    await first.persist();
    await PosePreset.load();
    expect(PosePreset.custom.value.single.title, '回眸');
    final edited = PosePreset.personal(
      'pose_1',
      '走路',
      '抬腿',
      true,
      base64Decode('BAUG'),
    );
    await edited.persist();
    await PosePreset.load();
    expect(PosePreset.custom.value.single.jpeg, [4, 5, 6]);
    expect(PosePreset.custom.value.single.needsLegs, isTrue);
    await edited.persist(remove: true);
    await PosePreset.load();
    expect(PosePreset.custom.value, isEmpty);
    final editedTemplate = PosePreset.personal(
      'shoulder',
      '回头',
      '向左',
      true,
      null,
    );
    await editedTemplate.persist();
    await PosePreset.load();
    expect(PosePreset.all.length, 5);
    expect(PosePreset.all.first.title, '回头');
    expect(PosePreset.all.first.jpeg, isNull);
    await editedTemplate.persist(remove: true);
    await PosePreset.walking.persist(remove: true);
    await PosePreset.load();
    expect(PosePreset.all.map((p) => p.id), ['seated', 'profile', 'lake']);
    final scenic = PosePreset.personal(
      'profile',
      '日落',
      '调整地平线',
      false,
      null,
      landscape: true,
      sceneTags: '黄昏 / 海边',
      summary: '余晖',
    );
    await scenic.persist();
    await PosePreset.move(PosePreset.all, 'lake', 'seated');
    await PosePreset.load();
    expect(PosePreset.all.map((p) => p.id), ['lake', 'seated', 'profile']);
    expect(PosePreset.all.last.landscape, isTrue);
    expect(PosePreset.all.last.sceneTags, '黄昏 / 海边');
    expect(PosePreset.all.last.summary, '余晖');
  });
  test('内置姿势可以转为单张 JPEG 参考图随对话发送', () async {
    final data = await rootBundle.load(PosePreset.walking.assetPath);
    final jpeg = compressPosePhoto(Uint8List.sublistView(data));
    expect(jpeg.take(2), [255, 216]);
    final service = CreationService(
      clientFactory: () => MockClient((req) async {
        final content = jsonDecode(req.body)['input'].last['content'];
        expect(content.length, 2);
        expect(
          content[1]['image_url'],
          'data:image/jpeg;base64,${base64Encode(jpeg)}',
        );
        return http.Response('{"output_text":"ok"}', 200);
      }),
    );
    await service.requestReply(
      (
        endpoint: Uri.parse('https://example.com/responses'),
        model: 'demo',
        token: 'demo',
      ),
      'guide',
      null,
      reference: jpeg,
    );
  });
  test('对照引导按取景、参考图的顺序发送两张缩略图', () async {
    final service = CreationService(
      clientFactory: () => MockClient((req) async {
        final content = jsonDecode(req.body)['input'].last['content'];
        expect(content[1]['image_url'], endsWith('AQID'));
        expect(content[2]['image_url'], endsWith('BAUG'));
        return http.Response('{"output_text":"ok"}', 200);
      }),
    );
    await service.requestReply(
      (
        endpoint: Uri.parse('https://example.com/responses'),
        model: 'demo',
        token: 'demo',
      ),
      'guide',
      base64Decode('AQID'),
      reference: base64Decode('BAUG'),
    );
  });
}
