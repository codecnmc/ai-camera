import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import 'nv21.dart';

typedef BeautyPixels = ({int width, int height, Uint8List rgba});

// 直接按平面步幅取样，避免先复制整张 NV21 再缩放。调用方根据预览用途限制长边。
BeautyPixels previewPixels(
  ({int width, int height, List<YuvPlane> planes, bool bgra}) input, {
  int maxEdge = 1280,
}) {
  final (:width, :height, :planes, :bgra) = input;
  final step = ((width > height ? width : height) / maxEdge).ceil().clamp(
    1,
    width < height ? width : height,
  );
  final w = width ~/ step, h = height ~/ step;
  final rgba = Uint8List(w * h * 4);
  final yPlane = planes.first;
  if (bgra) {
    var i = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = (y * yPlane.rowStride + x * 4) * step;
        for (var c = 2; c >= 0; c--) {
          final offset = p + c;
          final bytes = yPlane.bytes;
          rgba[i++] = step != 2
              ? bytes[offset]
              : (bytes[offset] +
                        bytes[offset + 4] +
                        bytes[offset + yPlane.rowStride] +
                        bytes[offset + yPlane.rowStride + 4] +
                        2) >>
                    2;
        }
        rgba[i++] = 255;
      }
    }
  } else {
    final packed = planes.length == 1;
    final u = packed
        ? (bytes: yPlane.bytes, rowStride: width, pixelStride: 2)
        : planes[1];
    final v = packed ? u : planes[2];
    final base = packed ? width * height : 0;
    var i = 0;
    for (var y = 0; y < h; y++) {
      final row = y * step;
      final yyOffset = row * yPlane.rowStride;
      final uOffset = base + (row >> 1) * u.rowStride + (packed ? 1 : 0);
      final vOffset = base + (row >> 1) * v.rowStride;
      for (var x = 0; x < w; x++) {
        final col = x * step;
        final offset = yyOffset + col * yPlane.pixelStride;
        var luma = yPlane.bytes[offset];
        // 高分辨率输入先做 2×2 区域平均，防止跳点采样产生锯齿和摩尔纹。
        if (step == 2) {
          final below = offset + yPlane.rowStride;
          luma =
              (luma +
                  yPlane.bytes[offset + yPlane.pixelStride] +
                  yPlane.bytes[below] +
                  yPlane.bytes[below + yPlane.pixelStride] +
                  2) >>
              2;
        }
        final yy = (luma - 16).clamp(0, 239) * 298;
        final cb = u.bytes[uOffset + (col >> 1) * u.pixelStride] - 128;
        final cr = v.bytes[vOffset + (col >> 1) * v.pixelStride] - 128;
        rgba[i++] = ((yy + 409 * cr + 128) >> 8).clamp(0, 255);
        rgba[i++] = ((yy - 100 * cb - 208 * cr + 128) >> 8).clamp(0, 255);
        rgba[i++] = ((yy + 516 * cb + 128) >> 8).clamp(0, 255);
        rgba[i++] = 255;
      }
    }
  }
  return (width: w, height: h, rgba: rgba);
}

// 兼容渲染只降低实时帧的分辨率，成片仍按原始像素处理。
BeautyPixels _previewFrame(
  ({int width, int height, List<YuvPlane> planes, bool bgra}) input,
) => previewPixels(input, maxEdge: 1280);

class BeautyFrames extends ValueNotifier<ui.Image?> {
  BeautyFrames({this.thumbnail = false}) : super(null);
  final bool thumbnail;
  bool _pending = false;
  int _generation = 0;
  Timer? _expiry;

  // 单帧处理，切镜头、重拍或退出时丢弃上一轮迟到的结果。
  Future<void> submit(CameraImage frame) async {
    if (_pending) return;
    _pending = true;
    final generation = _generation;
    try {
      final input = (
        width: frame.width,
        height: frame.height,
        bgra: frame.format.group == ImageFormatGroup.bgra8888,
        planes: <YuvPlane>[
          for (final plane in frame.planes)
            (
              bytes: plane.bytes,
              rowStride: plane.bytesPerRow,
              pixelStride: plane.bytesPerPixel ?? 1,
            ),
        ],
      );
      // 缩略图仅按步幅读取小图，无需打包 NV21 或往返 JPEG。
      final pixels = thumbnail
          ? previewPixels(input, maxEdge: 144)
          : await compute(_previewFrame, input);
      if (generation != _generation) return;
      final ready = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        pixels.rgba,
        pixels.width,
        pixels.height,
        ui.PixelFormat.rgba8888,
        ready.complete,
      );
      final image = await ready.future;
      if (generation != _generation) {
        image.dispose();
        return;
      }
      _replace(image);
      _expiry?.cancel();
      if (!thumbnail) {
        _expiry = Timer(
          const Duration(milliseconds: 750),
          () => _replace(null),
        );
      }
    } catch (error) {
      debugPrint('美肤取景帧转换失败：$error');
    } finally {
      _pending = false;
    }
  }

  void _replace(ui.Image? image) {
    final previous = value;
    value = image;
    previous?.dispose();
  }

  void clear() {
    _generation++;
    _expiry?.cancel();
    _replace(null);
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }
}
