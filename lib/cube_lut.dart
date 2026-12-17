import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

/// .cube 按红、绿、蓝从快到慢排列。按蓝色切片平铺，65 阶也可用于小纹理设备。
class CubeLut {
  CubeLut._(this.size, this.pixels, this.minimum, this.maximum);
  final int size;
  final Uint8List pixels;
  final List<double> minimum, maximum;
  late final int tiles = math.sqrt(size).ceil();
  int get width => tiles * size;
  static const maxBytes = 24 * 1024 * 1024;

  // 内置色彩曲线离线生成 17³ 节点，和导入文件走相同的插值与导出路径。
  factory CubeLut.generate(
    (double, double, double) Function(double, double, double) grade,
  ) {
    const n = 17;
    final lut = CubeLut._(n, Uint8List(85 * 85 * 4), [0, 0, 0], [1, 1, 1]);
    for (var b = 0; b < n; b++) {
      for (var g = 0; g < n; g++) {
        for (var r = 0; r < n; r++) {
          final (red, green, blue) = grade(
            r / (n - 1),
            g / (n - 1),
            b / (n - 1),
          );
          final i = lut._index(r, g, b);
          lut.pixels[i] = (red.clamp(0, 1) * 255).round();
          lut.pixels[i + 1] = (green.clamp(0, 1) * 255).round();
          lut.pixels[i + 2] = (blue.clamp(0, 1) * 255).round();
          lut.pixels[i + 3] = 255;
        }
      }
    }
    return lut;
  }

  static CubeLut parse(Uint8List data) {
    if (data.length > maxBytes) throw const FormatException('LUT 文件不能超过 24 MB');
    const invalid = FormatException('请选择完整的 2–65 阶 3D .cube 文件');
    var size = 0, count = 0;
    var min = [0.0, 0.0, 0.0], max = [1.0, 1.0, 1.0];
    late CubeLut lut;
    final space = RegExp(r'\s+');
    for (final raw in const LineSplitter().convert(utf8.decode(data))) {
      final line = raw.split('#').first.trim();
      if (line.isEmpty) continue;
      final parts = line.split(space);
      final key = parts.first;
      if (key == 'TITLE') continue;
      if (key == 'LUT_3D_SIZE') {
        if (size != 0 || parts.length != 2) throw invalid;
        size = int.tryParse(parts[1]) ?? 0;
        if (size < 2 || size > 65) throw invalid;
        final width = math.sqrt(size).ceil() * size;
        lut = CubeLut._(size, Uint8List(width * width * 4), min, max);
        continue;
      }
      final domain = key == 'DOMAIN_MIN' || key == 'DOMAIN_MAX';
      if (parts.length != (domain ? 4 : 3)) throw invalid;
      final values = parts.skip(domain ? 1 : 0).map(double.tryParse).toList();
      if (values.any((v) => v == null || !v.isFinite)) throw invalid;
      if (domain) {
        if (count != 0) throw invalid;
        (key == 'DOMAIN_MIN' ? min : max).setAll(0, values.cast<double>());
        continue;
      }
      if (count >= size * size * size) throw invalid;
      final offset = lut._index(
        count % size,
        count ~/ size % size,
        count ~/ (size * size),
      );
      for (var c = 0; c < 3; c++) {
        lut.pixels[offset + c] = (values[c]!.clamp(0, 1) * 255).round();
      }
      lut.pixels[offset + 3] = 255;
      count++;
    }
    if (size == 0 || count != size * size * size) throw invalid;
    for (var i = 0; i < 3; i++) {
      if (max[i] - min[i] < 1e-6 ||
          max[i].abs() > 65535 ||
          min[i].abs() > 65535) {
        throw invalid;
      }
    }
    return lut;
  }

  int _index(int r, int g, int b) =>
      4 * ((b ~/ tiles * size + g) * width + b % tiles * size + r);

  // 和预览着色器一致：每层双线性采样，再沿蓝色轴混合。
  void apply(img.Image image, double strength) {
    final amount = strength.clamp(0.0, 1.0);
    if (amount == 0) return;
    final last = size - 1;
    final stride = width * 4;
    double axis(num v, int c) =>
        ((v / 255 - minimum[c]) / (maximum[c] - minimum[c])).clamp(0.0, 1.0) *
        last;
    double mix(num a, num b, double t) => a + (b - a) * t;
    for (final pixel in image) {
      final x = axis(pixel.r, 0), y = axis(pixel.g, 1), z = axis(pixel.b, 2);
      final r = math.min(x.floor(), last - 1),
          g = math.min(y.floor(), last - 1),
          b = math.min(z.floor(), last - 1);
      final lo = _index(r, g, b), hi = _index(r, g, b + 1);
      double layer(int i) => mix(
        mix(pixels[i], pixels[i + 4], x - r),
        mix(pixels[i + stride], pixels[i + stride + 4], x - r),
        y - g,
      );
      int channel(num input, int c) =>
          mix(input, mix(layer(lo + c), layer(hi + c), z - b), amount).round();
      pixel.setRgb(
        channel(pixel.r, 0),
        channel(pixel.g, 1),
        channel(pixel.b, 2),
      );
    }
  }
}
