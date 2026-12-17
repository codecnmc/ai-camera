import 'dart:ui' as ui;
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart' show CameraPreview;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/main.dart';
import 'package:smart_photo_camera/camera_panels.dart';
import 'package:smart_photo_camera/pose_library.dart';
import 'package:smart_photo_camera/camera_focus_feedback.dart';

class _PreviewCamera extends CameraPlatform {
  final frames = StreamController<CameraImageData>.broadcast(sync: true);
  Completer<void>? focusGate;
  Completer<void>? zoomGate;
  final meteringPoints = <Point<double>?>[];
  final focuses = <Point<double>?>[];
  final zooms = <double>[];
  final exposures = <double>[];
  final flashes = <FlashMode>[];
  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    flashes.add(mode);
  }

  @override
  Future<void> setFocusPoint(int cameraId, Point<double>? point) async {
    focuses.add(point);
    await focusGate?.future;
  }

  @override
  Future<void> setExposurePoint(int cameraId, Point<double>? point) async {
    meteringPoints.add(point);
  }

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async {}
  @override
  Future<void> setZoomLevel(int cameraId, double zoom) async {
    zooms.add(zoom);
    await zoomGate?.future;
  }

  @override
  Future<double> getExposureOffsetStepSize(int cameraId) async => .1;
  @override
  Future<double> setExposureOffset(int cameraId, double offset) async {
    exposures.add(offset);
    return offset;
  }

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'rear',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 90,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async => 1;
  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          640,
          480,
          ExposureMode.auto,
          true,
          FocusMode.auto,
          true,
        ),
      );
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      Stream<CameraErrorEvent>.multi((_) {});
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();
  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) => frames.stream;
  @override
  bool supportsImageStreaming() => true;
  @override
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {}
  @override
  Future<double> getMinZoomLevel(int cameraId) async => 1;
  @override
  Future<double> getMaxZoomLevel(int cameraId) async => 4;
  @override
  Future<double> getMinExposureOffset(int cameraId) async => -2;
  @override
  Future<double> getMaxExposureOffset(int cameraId) async => 2;
  @override
  Widget buildPreview(int cameraId) => Image.asset(
    photoCover,
    fit: BoxFit.cover,
    alignment: const Alignment(.65, 0),
  );
  @override
  Future<void> dispose(int cameraId) async {}
}

final _previewDir = Platform.environment['CAMERA_PREVIEW_DIR'] ?? '';
const _boundary = ValueKey('camera-ui-capture');

Future<void> _capture(WidgetTester tester, String name) async {
  if (_previewDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_boundary),
    );
    final preview = await boundary.toImage(pixelRatio: 1.6);
    final bytes = (await preview.toByteData(format: ui.ImageByteFormat.png))!;
    await File(
      '$_previewDir/$name.png',
    ).writeAsBytes(bytes.buffer.asUint8List());
    preview.dispose();
  });
}

void main() {
  testWidgets('相机手势实际调节硬件，面板保留快门及真实美肤参数', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'smartphoto.scene-ai.v1':
          '{"endpoint":"https://example.com/responses","model":"demo","token":"test"}',
    });
    final previous = CameraPlatform.instance;
    final camera = _PreviewCamera();
    addTearDown(camera.frames.close);
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = previous);
    const sdkPose = MethodChannel('google_mlkit_pose_detector');
    const sdkFace = MethodChannel('google_mlkit_face_detector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [sdkPose, sdkFace]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    }
    var transcript = '亮一点';
    Completer<String>? pendingSpeech;
    var endSpeechCount = 0;
    final spoken = <String>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel('app.smartphoto/asr'),
      (call) async {
        if (call.method == 'capabilities') {
          return {'available': true, 'offline': false};
        }
        if (call.method == 'listenLocal') {
          expect(call.arguments, pendingSpeech != null);
          if (pendingSpeech != null) return pendingSpeech.future;
          return transcript;
        }
        if (call.method == 'endSpeech') {
          endSpeechCount++;
          pendingSpeech!.complete('切换到风景模式');
        }
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('app.smartphoto/tts'),
      (call) async {
        if (call.method == 'speak') spoken.add(call.arguments as String);
        return null;
      },
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (_previewDir.isNotEmpty && Platform.isWindows) {
      await tester.runAsync(() async {
        final chinese = await File('assets/fonts/NotoSansSC.ttf').readAsBytes();
        await (FontLoader(
          'PreviewChinese',
        )..addFont(Future.value(ByteData.sublistView(chinese)))).load();
        final icons = await File(
          'D:/Flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ).readAsBytes();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons)))).load();
        final localFont = File('C:/Windows/Fonts/msyh.ttc');
        if (await localFont.exists()) {
          final bytes = ByteData.sublistView(await localFont.readAsBytes());
          await (FontLoader('Ahem')..addFont(Future.value(bytes))).load();
        }
      });
    }
    await tester.pumpWidget(
      const RepaintBoundary(key: _boundary, child: SmartPhotoApp()),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await _capture(tester, '01-home');
    await tester.tap(find.byKey(const ValueKey('launch-camera')));
    await tester.pump();
    await tester.pumpAndSettle();
    final shutter = find.bySemanticsLabel('拍照');
    expect(shutter, findsOneWidget);
    final shutterPosition = tester.getCenter(shutter);
    await _capture(tester, '02-camera');
    expect(find.text('智能拍照'), findsNothing);
    expect(find.byKey(const ValueKey('camera-parameter-strip')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('camera-mode-pro')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('camera-parameter-strip')),
      findsOneWidget,
    );
    expect(tester.getCenter(shutter), shutterPosition);
    await tester.tap(find.byKey(const ValueKey('parameter-EV')));
    await tester.pumpAndSettle();
    final evSlider = find.byKey(const ValueKey('slider-曝光 EV'));
    tester.widget<Slider>(evSlider).onChanged!(.3);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收起面板'));
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('camera-gestures'))),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('人像')).dy,
      tester.getCenter(find.text('简洁')).dy,
    );
    await tester.tap(find.text('1.0×'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byKey(const ValueKey('zoom-slider'))).onChanged!(
      log(1.3) / log(4),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zoom-slider')), findsNothing);
    expect(find.text('1.3×'), findsOneWidget);
    await _capture(tester, '07-pro-mode');
    await tester.tap(find.byKey(const ValueKey('parameter-EV')));
    await tester.pumpAndSettle();
    tester.widget<Slider>(evSlider).onChanged!(.7);
    await tester.pumpAndSettle();
    expect(camera.exposures.last, closeTo(.7, .01));
    await _capture(tester, '08-pro-exposure');
    await tester.tap(find.byKey(const ValueKey('camera-mode-simple')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('camera-parameter-strip')), findsNothing);
    expect(tester.getCenter(shutter), shutterPosition);
    // 切换模式只改变界面，不偷偷重置曝光；用户可通过可见按钮归零。
    expect(camera.exposures.last, closeTo(.7, .01));
    await tester.tap(find.byKey(const ValueKey('exposure-reset')));
    await tester.pumpAndSettle();

    final gestures = find.byKey(const ValueKey('camera-gestures'));
    final center = tester.getCenter(gestures);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(camera.focuses.last!.x, closeTo(.5, .01));
    expect(camera.focuses.last!.y, closeTo(.5, .01));
    expect(find.byType(CameraFocusFeedback), findsOneWidget);
    await tester.dragFrom(center, const Offset(0, -65));
    await tester.pumpAndSettle();
    expect(camera.exposures.last, greaterThan(0));
    expect(find.byKey(const ValueKey('viewfinder-exposure')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('exposure-reset')));
    await tester.pumpAndSettle();
    expect(camera.exposures.last, 0);
    final left = await tester.createGesture(pointer: 1);
    final right = await tester.createGesture(pointer: 2);
    await left.down(center - const Offset(35, 0));
    await right.down(center + const Offset(35, 0));
    await tester.pump();
    await left.moveTo(center - const Offset(70, 0));
    await right.moveTo(center + const Offset(70, 0));
    await tester.pump();
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(camera.zooms.last, greaterThan(1));
    expect(camera.zooms.last, lessThanOrEqualTo(4));
    await _capture(tester, '02b-focus-exposure');
    final focusGate = camera.focusGate = Completer<void>();
    await tester.tapAt(center);
    await tester.pump();
    final focusCount = camera.focuses.length;
    camera.focusGate = null;
    await tester.tapAt(center + const Offset(24, 0));
    await tester.pumpAndSettle();
    expect(camera.focuses.length, focusCount + 1);
    final meteringCount = camera.meteringPoints.length;
    await tester.tap(find.text('滤镜'));
    await tester.pumpAndSettle();
    expect(find.text('暖阳'), findsOneWidget);
    await tester.tap(find.text('滤镜'));
    await tester.pumpAndSettle();
    final currentZoom = camera.zooms.last;
    await tester.tap(find.text('${currentZoom.toStringAsFixed(1)}×'));
    await tester.pumpAndSettle();
    final zoomGate = camera.zoomGate = Completer<void>();
    final zoomCount = camera.zooms.length;
    final zoomSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('zoom-slider')),
    );
    zoomSlider.onChanged!(.25);
    await tester.pump();
    zoomSlider.onChanged!(.4);
    zoomSlider.onChanged!(.8);
    zoomSlider.onChanged!(.5);
    await tester.pump();
    expect(camera.zooms.length, zoomCount + 1);
    camera.zoomGate = null;
    zoomGate.complete();
    await tester.pumpAndSettle();
    expect(camera.zooms.length, zoomCount + 2);
    expect(camera.zooms.last, closeTo(2, .01));
    focusGate.complete();
    await tester.pumpAndSettle();
    expect(camera.meteringPoints.length, meteringCount);
    await tester.tap(find.text('2×'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('姿势'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回眸肩视').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('姿势'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消姿势引导'));
    await tester.pumpAndSettle();
    expect(find.text('回眸肩视'), findsNothing);

    await tester.tap(find.byTooltip('闪光灯'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('强制闪光'));
    await tester.pumpAndSettle();
    expect(camera.flashes.last, FlashMode.always);

    await tester.tap(find.text('滤镜'));
    await tester.pumpAndSettle();
    final sample = tester
        .widget<CameraFilterPanel>(find.byType(CameraFilterPanel))
        .sample;
    Future<void> pushFrame(int brightness) async {
      final previous = sample.value;
      expect(camera.frames.hasListener, isTrue);
      // 取样间隔由真实 Stopwatch 控制，解码回调则要推进测试事件循环。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      camera.frames.add(
        CameraImageData(
          width: 4,
          height: 4,
          format: const CameraImageFormat(
            ImageFormatGroup.bgra8888,
            raw: 1111970369,
          ),
          planes: [
            CameraImagePlane(
              bytes: Uint8List.fromList(List.filled(64, brightness)),
              bytesPerRow: 16,
              bytesPerPixel: 4,
            ),
          ],
        ),
      );
      for (var i = 0; i < 50 && identical(previous, sample.value); i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump();
      expect(sample.value, isNot(same(previous)));
    }

    await pushFrame(20);
    final firstFrame = sample.value;
    await pushFrame(180);
    expect(sample.value, isNot(same(firstFrame)));
    await tester.tap(find.text('暖阳'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('slider-强度')), findsOneWidget);
    final cameraWidget = tester.widget<CameraPreview>(
      find.byType(CameraPreview),
    );
    tester.widget<Slider>(find.byKey(const ValueKey('slider-强度'))).onChanged!(
      42,
    );
    await tester.pump();
    expect(
      tester.widget<CameraPreview>(find.byType(CameraPreview)),
      same(cameraWidget),
    );
    expect(find.text('42'), findsOneWidget);
    final previewElement = tester.element(find.byType(CameraPreview));
    final comparison = await tester.startGesture(
      tester.getCenter(find.text('按住看原图')),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('原图 · 松开恢复'), findsOneWidget);
    expect(tester.element(find.byType(CameraPreview)), same(previewElement));
    await comparison.up();
    await tester.pumpAndSettle();
    expect(find.text('按住看原图'), findsOneWidget);
    final lutImage = find.image(const AssetImage('assets/icons/lut.webp'));
    expect(lutImage, findsOneWidget);
    if (_previewDir.isNotEmpty) {
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/icons/lut.webp'),
          tester.element(lutImage),
        ),
      );
      await tester.pumpAndSettle();
    }
    await _capture(tester, '03-filters');
    expect(tester.getCenter(shutter), shutterPosition);

    await tester.tap(find.text('美颜'));
    await tester.pumpAndSettle();
    final smooth = find.byKey(const ValueKey('slider-磨皮'));
    final brighten = find.byKey(const ValueKey('slider-提亮'));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Slider &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('slider-'),
      ),
      findsNWidgets(3),
    );
    await tester.tap(find.text('一键自然'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(smooth).value, 55);
    expect(tester.widget<Slider>(brighten).value, 35);
    expect(
      tester.widget<Slider>(find.byKey(const ValueKey('slider-红润'))).value,
      30,
    );
    tester.widget<Slider>(smooth).onChanged!(22);
    tester.widget<Slider>(brighten).onChanged!(12);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(smooth).value, 22);
    expect(tester.widget<Slider>(brighten).value, 12);
    await _capture(tester, '04-beauty');
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(smooth).value, 0);
    expect(tester.widget<Slider>(brighten).value, 0);
    expect(tester.getCenter(shutter), shutterPosition);

    await tester.tap(find.byTooltip('更多设置'));
    await tester.pumpAndSettle();
    expect(find.text('对焦锁定'), findsOneWidget);
    expect(find.text('自拍镜像'), findsOneWidget);
    expect(tester.getCenter(shutter), shutterPosition);
    await _capture(tester, '05-settings');
    await tester.tap(find.byTooltip('展开语音工具'));
    await tester.pumpAndSettle();
    expect(find.text('场景 AI'), findsOneWidget);
    expect(find.text('语音设置'), findsOneWidget);
    expect(find.text('参考图'), findsOneWidget);
    await tester.tap(find.text('场景 AI'));
    await tester.pumpAndSettle();
    expect(find.text('发送画面'), findsOneWidget);
    await tester.tap(find.text('4:3'));
    await tester.pumpAndSettle();
    expect(find.text('发送画面'), findsNothing);
    final mic = find.widgetWithText(TextButton, '语音助手');
    expect(tester.widget<TextButton>(mic).onPressed, isNotNull);
    await tester.tap(find.text('16:9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1:1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地调参'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('逆光人像'));
    await tester.pumpAndSettle();
    expect(find.text('樱咔助手'), findsOneWidget);
    expect(find.textContaining('清透滤镜'), findsOneWidget);
    await _capture(tester, '06-advice');
    await tester.tap(find.byTooltip('忽略'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(shutter), shutterPosition);
    await tester.tap(find.byTooltip('收起语音工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('语音'));
    await tester.pumpAndSettle();
    expect(find.text('亮一点'), findsOneWidget);
    final beforeCancel = camera.exposures.length;
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    transcript = '我想拍一张有电影氛围的逆光人像，请帮我兼顾高光和肤色。' * 10;
    await tester.tap(find.text('语音'));
    await tester.pumpAndSettle();
    final cancel = tester.getCenter(find.text('取消'));
    final words = find.text(transcript);
    expect(tester.widget<Text>(words).maxLines, isNull);
    await tester.dragFrom(
      cancel - const Offset(100, 90),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('取消')), cancel);
    await tester.drag(
      find.byKey(const ValueKey('feedback-grip')),
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('取消')).dy, lessThan(cancel.dy));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    transcript = '亮一点';
    expect(camera.exposures.length, beforeCancel);
    await tester.tap(find.text('语音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('识别：亮一点'), findsOneWidget);
    expect(camera.exposures.last, closeTo(.3, .01));
    Future<void> say(String phrase) async {
      transcript = phrase;
      await tester.ensureVisible(find.text('语音'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语音'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
    }

    pendingSpeech = Completer<String>();
    final hold = await tester.startGesture(tester.getCenter(find.text('语音')));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(find.text('松开识别'), findsOneWidget);
    expect(endSpeechCount, 0);
    await hold.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    pendingSpeech = null;
    expect(endSpeechCount, 1);
    expect(find.text('已切换到风景模式'), findsOneWidget);
    expect(find.textContaining('地平线'), findsWidgets);
    await tester.tap(find.text('人像'));
    await tester.pumpAndSettle();
    await say('切换到风景模');
    expect(find.text('已切换到风景模式'), findsOneWidget);
    await tester.tap(find.text('人像'));
    await tester.pumpAndSettle();
    expect(find.textContaining('地平线'), findsNothing);
    await say('一键自然');
    expect(find.text('已应用自然美颜'), findsOneWidget);
    await say('磨皮调到百分之65');
    expect(find.text('已设置磨皮 65'), findsOneWidget);
    await say('关闭美颜');
    expect(find.text('已关闭美颜'), findsOneWidget);
    final count = camera.exposures.length;
    await say('画面太暗');
    expect(find.text('应用建议'), findsOneWidget);
    await tester.tapAt(tester.getTopLeft(gestures) + const Offset(96, 110));
    await tester.pumpAndSettle();
    expect(find.text('应用建议'), findsOneWidget);
    expect(find.textContaining('取景或参数已变化'), findsNothing);
    expect(camera.exposures.length, count);
    await say('应用建议');
    expect(camera.exposures.last, closeTo(.8, .01));
    expect(find.text('应用建议'), findsNothing);
    await say('画面太暗');
    await say('调到两倍');
    await say('应用建议');
    expect(camera.exposures.length, count + 1);
    expect(camera.zooms.last, 2);
    await say('画面太暗');
    await tester.ensureVisible(find.text('应用建议'));
    await tester.tap(find.text('应用建议'));
    await tester.pumpAndSettle();
    expect(camera.exposures.last, closeTo(1.3, .01));
    await tester.tap(find.byTooltip('展开语音工具'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(spoken, isNotEmpty);
    await tester.pump(const Duration(seconds: 6));
    await _capture(tester, '06-voice');
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    await _capture(tester, '06-small-voice');
    FlutterSecureStorage.setMockInitialValues({});
    await tester.tap(find.text('语音设置'));
    await tester.pumpAndSettle();
    expect(find.text('语音服务配置'), findsOneWidget);
    if (_previewDir.isNotEmpty) {
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/images/reference-v2/studio-voice.webp'),
          tester.element(find.text('语音服务配置')),
        );
      });
      await tester.pumpAndSettle();
      await _capture(tester, '06-voice-config');
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('场景 AI'), findsOneWidget);
    await tester.tap(find.byTooltip('收起语音工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('camera-mode-pro')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('camera-parameter-strip')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await _capture(tester, '09-small-pro');
    tester.view.physicalSize = const Size(390, 844);
    await tester.tap(find.byTooltip('返回首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创作'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('暖调街景'));
    await tester.tap(find.text('暖调街景'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-adjustment')), findsOneWidget);
    await _capture(tester, '10-image-editor');
    await tester.tap(find.byTooltip('关闭编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 创作'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '傍晚街角，自然人像');
    await tester.pumpAndSettle();
    await _capture(tester, '11-image-generation');
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
