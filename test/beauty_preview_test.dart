import 'dart:convert';
import 'package:smart_photo_camera/cube_lut.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/beauty_frames.dart';
import 'package:smart_photo_camera/beauty_preview.dart';
import 'package:smart_photo_camera/photo_beauty.dart';

void main() {
  test('大帧缩小先平均相邻像素，720p 保持原宽', () {
    for (final width in [1280, 1920]) {
      final rgba = Uint8List(width * 8);
      rgba[0] = 100;
      final preview = previewPixels((
        width: width,
        height: 2,
        bgra: true,
        planes: [(bytes: rgba, rowStride: width * 4, pixelStride: 4)],
      ));
      expect(preview.width, width == 1280 ? 1280 : 960);
      expect(preview.rgba[2], width == 1280 ? 100 : 25);
    }
  });

  test('带行填充的三平面 YUV 与 NV21 取景色彩一致', () {
    final planar = previewPixels((
      width: 2,
      height: 2,
      bgra: false,
      planes: [
        (
          bytes: Uint8List.fromList([16, 235, 0, 82, 100]),
          rowStride: 3,
          pixelStride: 1,
        ),
        (bytes: Uint8List.fromList([90]), rowStride: 2, pixelStride: 2),
        (bytes: Uint8List.fromList([240]), rowStride: 2, pixelStride: 2),
      ],
    ));
    final packed = previewPixels((
      width: 2,
      height: 2,
      bgra: false,
      planes: [
        (
          bytes: Uint8List.fromList([16, 235, 82, 100, 240, 90]),
          rowStride: 2,
          pixelStride: 1,
        ),
      ],
    ));
    expect(packed.rgba, planar.rgba);
    expect(planar.rgba.sublist(8, 12), [255, 1, 0, 255]);
  });

  testWidgets('兼容渲染取景帧显示肤色提亮、红润并能恢复原图', (tester) async {
    final key = GlobalKey();
    final frames = BeautyFrames();
    addTearDown(frames.dispose);
    const skin = Color.fromARGB(255, 190, 130, 100);
    CubeLut? lut;
    Future<void> render(PhotoBeauty beauty) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox.square(
              dimension: 32,
              child: RepaintBoundary(
                key: key,
                child: BeautyPreview(
                  beauty: beauty,
                  lut: lut,
                  frames: frames,
                  child: const ColoredBox(color: skin),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<List<int>> rgb({int offset = 0}) async {
      final pixels = await tester.runAsync(() async {
        final snapshot =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await snapshot.toByteData();
        snapshot.dispose();
        return data!.buffer.asUint8List().sublist(offset, offset + 3);
      });
      return pixels!;
    }

    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawColor(skin, BlendMode.src)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 1, 1),
          Paint()..color = const Color.fromARGB(255, 210, 150, 120),
        );
      final picture = recorder.endRecording();
      frames.value = await picture.toImage(32, 32);
      picture.dispose();
      await render(const PhotoBeauty(brighten: 1));
      await ui.FragmentProgram.fromAsset('shaders/beauty.frag');
    });
    await tester.pumpAndSettle();
    expect((await rgb())[1], greaterThan(150));
    await render(const PhotoBeauty(smooth: 1));
    expect((await rgb())[0], inInclusiveRange(190, 207));
    await render(const PhotoBeauty(rosy: 1));
    expect((await rgb())[0], greaterThan(220));
    await render(const PhotoBeauty());
    expect(await rgb(), [190, 130, 100]);
    // 红蓝互换验证切片寻址和非格点插值。
    lut = CubeLut.parse(
      utf8.encode(
        'LUT_3D_SIZE 2\n0 0 0\n0 0 1\n0 1 0\n0 1 1\n1 0 0\n1 0 1\n1 1 0\n1 1 1',
      ),
    );
    await tester.runAsync(() async {
      await render(const PhotoBeauty());
      await ui.FragmentProgram.fromAsset('shaders/lut.frag');
      for (var i = 0; i < 80 && !tester.binding.hasScheduledFrame; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    final mapped = await rgb(offset: 4 * (16 * 32 + 16));
    expect(mapped[0], closeTo(100, 2));
    expect(mapped[1], closeTo(130, 2));
    expect(mapped[2], closeTo(190, 2));
  });
}
