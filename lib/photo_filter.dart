import 'cube_lut.dart';
import 'dart:io';

import 'package:image/image.dart' as image;
import 'photo_beauty.dart';

void exportFilteredPhoto(
  ({
    PhotoFilter filter,
    String input,
    String output,
    double strength,
    PhotoAspect aspect,
    PhotoBeauty beauty,
  })
  job,
) {
  job.filter.writeJpeg(
    job.input,
    job.output,
    strength: job.strength,
    aspect: job.aspect,
    beauty: job.beauty,
  );
}

// 相机导出额外记录自拍镜像；通用滤镜导出继续保持原有默认值。
void exportCameraPhoto(
  ({
    PhotoFilter filter,
    String input,
    String output,
    double strength,
    PhotoAspect aspect,
    PhotoBeauty beauty,
    bool mirror,
    CubeLut? lut,
  })
  job,
) => job.filter.writeJpeg(
  job.input,
  job.output,
  strength: job.strength,
  aspect: job.aspect,
  beauty: job.beauty,
  mirror: job.mirror,
  lut: job.lut,
);

enum PhotoAspect {
  standard('4:3', 3 / 4),
  wide('16:9', 9 / 16),
  square('1:1', 1);

  const PhotoAspect(this.label, this.portraitRatio);
  final String label;
  final double portraitRatio;
}

enum PhotoFilter {
  original('原图', [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0]),
  soft('清透', [1.06, 0, 0, 0, 6, 0, 1.04, 0, 0, 6, 0, 0, 1.02, 0, 8]),
  warm('暖阳', [1.07, 0, 0, 0, 10, 0, 1.01, 0, 0, 4, 0, 0, 0.93, 0, 1]),
  cool('冷调', [0.96, 0, 0, 0, 1, 0, 1.02, 0, 0, 4, 0, 0, 1.07, 0, 9]),
  film('胶片', [.99, .04, 0, 0, 10, .02, .94, .02, 0, 7, .02, .05, .83, 0, 13]),
  cinema('青橙', [
    1.16,
    .03,
    -.08,
    0,
    -4,
    -.07,
    1.08,
    .05,
    0,
    0,
    -.16,
    .06,
    1.08,
    0,
    9,
  ]),
  sakura('樱粉', [1.06, .02, 0, 0, 8, 0, .97, .02, 0, 4, .03, 0, 1, 0, 8]),
  mist('柔雾', [
    .85,
    .06,
    .02,
    0,
    18,
    .03,
    .88,
    .03,
    0,
    17,
    .03,
    .03,
    .88,
    0,
    20,
  ]),
  lake('湖蓝', [
    .98,
    -.06,
    0,
    0,
    0,
    -.07,
    1.11,
    .02,
    0,
    0,
    -.05,
    .02,
    1.14,
    0,
    -4,
  ]),
  forest('森系', [
    .94,
    .03,
    -.04,
    0,
    2,
    -.04,
    1.13,
    -.05,
    0,
    0,
    .02,
    .08,
    .85,
    0,
    3,
  ]),
  sunset('落日', [
    1.14,
    .06,
    -.03,
    0,
    0,
    .02,
    1.04,
    0,
    0,
    -6,
    .04,
    0,
    .87,
    0,
    -5,
  ]),
  night('夜幕', [1.06, .02, 0, 0, -9, 0, 1.07, .01, 0, -10, .04, 0, 1.09, 0, -4]),
  sepia('复古', [.39, .77, .19, 0, 0, .35, .69, .17, 0, 0, .27, .53, .13, 0, 0]),
  vivid('鲜明', [
    1.21,
    -.13,
    -.03,
    0,
    -5,
    -.06,
    1.15,
    -.04,
    0,
    -5,
    -.06,
    -.13,
    1.24,
    0,
    -5,
  ]),
  mono('黑白', [
    0.299,
    0.587,
    0.114,
    0,
    0,
    0.299,
    0.587,
    0.114,
    0,
    0,
    0.299,
    0.587,
    0.114,
    0,
    0,
  ]);

  const PhotoFilter(this.label, this._rgb);

  final String label;
  final List<double> _rgb;

  List<double> get matrix => matrixAt(1);

  List<double> matrixAt(double strength) {
    final factor = strength.clamp(0.0, 1.0);
    final identity = original._rgb;
    return [
      for (var i = 0; i < _rgb.length; i++)
        identity[i] + (_rgb[i] - identity[i]) * factor,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  // 取景与 JPEG 导出使用同一组矩阵，避免保存时丢失已选效果。
  void writeJpeg(
    String inputPath,
    String outputPath, {
    double strength = 1,
    PhotoAspect? aspect,
    PhotoBeauty beauty = const PhotoBeauty(),
    bool mirror = false,
    CubeLut? lut,
  }) {
    final decoded = image.decodeJpg(File(inputPath).readAsBytesSync());
    if (decoded == null) throw const FormatException('Cannot decode photo');
    var photo = image.bakeOrientation(decoded);
    if (aspect != null) {
      final ratio = aspect.portraitRatio;
      final cropWidth = (photo.height * ratio).round().clamp(1, photo.width);
      final cropHeight = (photo.width / ratio).round().clamp(1, photo.height);
      if (cropWidth != photo.width || cropHeight != photo.height) {
        photo = image.copyCrop(
          photo,
          x: (photo.width - cropWidth) ~/ 2,
          y: (photo.height - cropHeight) ~/ 2,
          width: cropWidth,
          height: cropHeight,
        );
      }
    }
    if (mirror) photo = image.flipHorizontal(photo);
    beauty.apply(photo);
    lut?.apply(photo, strength);
    final colors = matrixAt(strength);
    int channel(int row, num r, num g, num b) =>
        (colors[row] * r +
                colors[row + 1] * g +
                colors[row + 2] * b +
                colors[row + 4])
            .clamp(0, 255)
            .round();
    if (this != original && strength > 0) {
      for (final pixel in photo) {
        final r = pixel.r;
        final g = pixel.g;
        final b = pixel.b;
        pixel.setRgb(
          channel(0, r, g, b),
          channel(5, r, g, b),
          channel(10, r, g, b),
        );
      }
    }
    File(outputPath).writeAsBytesSync(image.encodeJpg(photo, quality: 94));
  }
}
