import 'dart:convert';
import 'dart:ui';
import 'dart:io';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:smart_photo_camera/scene_coach.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/camera_assistant.dart';
import 'package:smart_photo_camera/voice_camera_command.dart';
import 'package:smart_photo_camera/framing_guide.dart';

void main() {
  const state = <String, dynamic>{
    'zoom': 1.0,
    'zoomMin': 1,
    'zoomMax': 4,
    'ev': 0,
    'evStep': .1,
    'evMin': -2,
    'evMax': 2,
    'lens': 'back',
    'capabilities': {
      'manual': true,
      'flash': true,
      'isoMin': 50,
      'isoMax': 1600,
      'timeMin': 100000,
      'timeMax': 250000000,
      'focusMax': 8,
      'wbModes': [1, 5, 6],
    },
  };
  test('机位指令与画面提示方向一致，排除人物动作和否定句', () {
    for (final cue in [
      Cue.left,
      Cue.right,
      Cue.up,
      Cue.down,
      Cue.closer,
      Cue.farther,
      Cue.showFeet,
    ]) {
      expect(movementFromNote(cue.label), cue);
    }
    expect(movementFromNote('向右移动手机'), Cue.right);
    expect(movementFromNote('人物向左看'), isNull);
    expect(movementFromNote('不要把手机向左移'), isNull);
    expect(
      const FramingGuide(selfie: false).evaluateBody(
        const BodyFraming(centerX: .5, top: .3, bottom: .65),
        needsLegs: false,
      ),
      Cue.closer,
    );
  });
  test('按场景组合参数并遵守当前镜头能力', () {
    final scene = {
      ...state,
      'subject': 'landscape',
      'flash': 'off',
      'iso': 400,
      'exposureTimeNs': 8000000,
    };
    final stars = localAdvice(scene, Cue.ready, intent: '三脚架夜景星空').controls!;
    expect(stars.iso, 200);
    expect(stars.exposureTimeNs, 16000000);
    expect(stars.focusDiopters, 0);
    expect(
      localAdvice(
        {...scene, 'capabilities': {}},
        Cue.ready,
        intent: '三脚架夜景星空',
      ).controls,
      isNull,
    );
    final portrait = localAdvice(state, Cue.right, intent: '逆光半身人像');
    expect(portrait.controls!.zoom, 1.5);
    expect(portrait.controls!.ev, closeTo(.7, .001));
    expect(portrait.note, Cue.right.label);
    expect(
      localAdvice(state, Cue.ready, intent: '阴天森林').controls!.whiteBalance,
      6,
    );
  });
  CameraAdvice decode(Map<String, dynamic> params) => CameraAdvice.decode(
    jsonEncode({
      'note': '手机往右一点',
      'pose': 'profile',
      'cameraSuggestions': params,
    }),
    state,
  );
  test('联动曝光与滤镜，校验强度和设备限制', () {
    CameraAdvice look(String name, int strength) => CameraAdvice.decode(
      jsonEncode({
        'note': '降低曝光保留晚霞',
        'filter': {'name': name, 'strength': strength},
        'cameraSuggestions': {'ev': -.3},
      }),
      state,
    );
    expect(look('落日', 40).summary, contains('落日滤镜 40%'));
    expect(() => look('落日', 101), throwsFormatException);
    expect(() => look('未知', 50), throwsFormatException);
    final shot = localAdvice(
      {...state, 'iso': 200, 'exposureTimeNs': 16000000, 'flash': 'off'},
      Cue.ready,
      intent: '抓拍电影感',
    );
    expect(shot.controls?.iso, 400);
    expect(shot.controls?.exposureTimeNs, 8000000);
    expect(shot.filter?.style.label, '青橙');
    expect(
      localAdvice(
        {...state, 'lens': 'front', 'zoom': 2},
        Cue.ready,
        intent: '自拍',
      ).controls?.zoom,
      1,
    );
    expect(
      localAdvice(
        {...state, 'filter': '自定义 LUT'},
        Cue.ready,
        intent: '落日',
      ).filter,
      isNull,
    );
  });
  test('风景模式过滤人像姿势，暗光提示仅建议曝光', () {
    final scene = {...state, 'subject': 'landscape'};
    final advice = localAdvice(scene, Cue.waiting, intent: '画面太暗');
    expect(advice.note, contains('曝光'));
    expect(advice.controls!.ev, greaterThan(0));
    expect(
      () => CameraAdvice.decode('{"note":"侧身","pose":"profile"}', scene),
      throwsFormatException,
    );
  });
  test('场景模型只能提出受支持的建议', () {
    final advice = decode({
      'zoom': 1.5,
      'iso': 400,
      'exposureTimeNs': 8000000,
      'whiteBalance': 5,
    });
    expect(advice.summary, contains('ISO 400'));
    expect(advice.pose?.id, 'profile');
    for (final bad in <Map<String, dynamic>>[
      {'zoom': 4.1},
      {'iso': 100},
      {'iso': 50, 'exposureTimeNs': 1},
      {'iso': 200, 'exposureTimeNs': 300000000},
      {'iso': 200, 'exposureTimeNs': 8000000, 'flash': 'always'},
      {'ev': -3},
      {'whiteBalance': 3},
      {'focusDiopters': 9},
      {'save': true},
      {'capture': true},
      {'ev': .3, 'upload': true},
    ]) {
      expect(() => decode(bad), throwsFormatException);
    }
    expect(
      () => CameraAdvice.decode(
        '{"note":"开灯","cameraSuggestions":{"flash":"torch"}}',
        {...state, 'lens': 'front'},
      ),
      throwsFormatException,
    );
    expect(
      () => CameraAdvice.decode('{"note":"你好","capture":true}', state),
      throwsFormatException,
    );
    expect(CameraAdvice.decode('{"note":"向右移动手机"}', state).actionable, isFalse);
  });
  test('中文语音参数和确认必须整句匹配', () {
    VoiceCameraCommand? parse(String text) =>
        parseVoiceCameraCommand(text, zoom: 1, ev: 0);
    expect(parse('帮我调到两倍')!.request!.zoom, 2);
    expect(parse('掉到两倍')!.request!.zoom, 2);
    expect(parse('不要掉到两倍'), isNull);
    expect(parse('镜头对吗？')!.action, VoiceCameraAction.scene);
    expect(parse('帮我调参数')!.action, VoiceCameraAction.scene);
    expect(parse('本地分析')!.action, VoiceCameraAction.local);
    expect(parse('把白平衡调成日光')!.request!.whiteBalance, 5);
    expect(parse('感光度四百')!.request!.iso, 400);
    expect(parse('曝光负零点三')!.request!.ev, -.3);
    expect(parse('快门一百二十五分之一秒')!.request!.exposureTimeNs, 8000000);
    expect(parse('对焦到半米')!.request!.focusDiopters, 2);
    expect(parse('应用建议。')!.action, VoiceCameraAction.apply);
    expect(parse('切到前置')!.action, VoiceCameraAction.front);
    for (final v in [
      '别拍照',
      '不要应用建议',
      '为什么要应用建议',
      '你觉得应该拍照吗',
      '先不拍照',
      '打开闪光灯然后拍照',
    ]) {
      expect(parse(v), isNull);
    }
  });
  test('离线建议尊重曝光模式、镜头上下限和取景方向', () {
    expect(
      localAdvice(state, Cue.tooDark, intent: '', light: 23).controls!.ev,
      .5,
    );
    expect(
      localAdvice(
        {...state, 'iso': 100},
        Cue.tooDark,
        intent: '',
        light: 23,
      ).controls,
      isNull,
    );
    expect(
      localAdvice({...state, 'zoom': 4}, Cue.closer, intent: '').controls,
      isNull,
    );
    expect(
      localAdvice(
        {...state, 'zoom': 2},
        Cue.showFeet,
        intent: '',
      ).controls!.zoom,
      1.6,
    );
    const guide = FramingGuide(selfie: true, mirrored: false);
    expect(guide.evaluate(const Rect.fromLTWH(.08, .28, .34, .34)), Cue.left);
    expect(
      guide.evaluate(const Rect.fromLTWH(.35, -.05, .3, .4)),
      Cue.showHead,
    );
    final body = BodyFraming.fromLandmarks(
      shoulders: [const Offset(.5, .31)],
      hips: [const Offset(.5, .6)],
      ankles: [const Offset(.5, .85)],
    )!;
    expect(guide.evaluateBody(body, needsLegs: true), Cue.showFeet);
  });
  test('动作提示优先级低于构图，缺少可靠关键点时不猜测', () {
    const guide = FramingGuide(selfie: false);
    const body = BodyFraming(
      centerX: .5,
      top: .12,
      squareShoulders: true,
      handNearChin: false,
    );
    expect(guide.poseCue(Cue.up, pose: 'shoulder', body: body), Cue.up);
    expect(guide.poseCue(Cue.ready, pose: 'shoulder', body: body), Cue.side);
    expect(guide.poseCue(Cue.ready, pose: 'seated', body: body), Cue.chin);
    expect(guide.poseCue(Cue.ready, pose: 'seated'), Cue.ready);
    expect(
      guide.poseCue(Cue.ready, pose: 'profile', yaw: 3, pitch: 8),
      Cue.turn,
    );
    expect(
      guide.poseCue(Cue.ready, pose: 'profile', yaw: 36, pitch: 1),
      Cue.lift,
    );
    expect(
      guide.poseCue(Cue.ready, pose: 'profile', yaw: 36, pitch: 9),
      Cue.ready,
    );
  });
  test('本机模拟视觉服务接收一张可见区域缩略图、追问和设备能力', () async {
    final bytes = Uint8List(100 * 80 * 4);
    for (var i = 0; i < 100 * 80; i++) {
      bytes[i * 4 + 2] = i % 100 < 50 ? 255 : 0;
    }
    final jpeg = encodeScenePreview((
      frame: (
        bytes: bytes,
        width: 100,
        height: 80,
        stride: 400,
        rotation: 0,
        bgra: true,
      ),
      ratio: .75,
      mirror: true,
    ));
    final photo = img.decodeJpg(jpeg)!;
    expect(photo.width, 60);
    expect(photo.height, 80);
    expect(photo.getPixel(0, 0).r, lessThan(10));
    expect(photo.getPixel(59, 0).r, greaterThan(240));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final received = server.first.then((request) async {
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'note': '向右移动手机',
                  'cameraSuggestions': {'zoom': 1.5},
                }),
              },
            },
          ],
        }),
      );
      await request.response.close();
      return payload;
    });
    final config = (
      endpoint: Uri.parse(
        'http://127.0.0.1:${server.port}/v1/chat/completions',
      ),
      token: '',
      model: 'demo',
    );
    final advice = await requestSceneAdvice(
      config,
      jpeg,
      state: state,
      question: '还要怎么构图？',
      previous: '先退一步',
    );
    final content = (await received)['messages'][1]['content'] as List;
    expect(content.length, 2);
    expect(
      content[1]['image_url']['url'],
      'data:image/jpeg;base64,${base64Encode(jpeg)}',
    );
    final info = jsonDecode(content[0]['text']);
    expect(info['上一轮建议'], '先退一步');
    expect(info['问题'], '还要怎么构图？');
    expect(info['相机']['zoomMax'], 4);
    expect(advice.controls!.zoom, 1.5);
  });
}
