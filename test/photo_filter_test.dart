import 'dart:convert';
import 'package:smart_photo_camera/cube_lut.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:smart_photo_camera/photo_filter.dart';
import 'package:smart_photo_camera/photo_beauty.dart';

void main() {
  test('自定义 LUT 的域、插值和强度与 JPEG 导出一致', () async {
    const cube =
        'LUT_3D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n0 0 0\n0 0 1\n0 1 0\n0 1 1\n1 0 0\n1 0 1\n1 1 0\n1 1 1';
    for (final bad in [
      'LUT_3D_SIZE 65',
      cube.replaceFirst('1 1 1', '0 0 0'),
      '$cube\n1 0 0',
      cube.replaceFirst('0 0 1', 'NaN 0 1'),
    ]) {
      expect(() => CubeLut.parse(utf8.encode(bad)), throwsFormatException);
    }
    final lut = CubeLut.parse(utf8.encode(cube));
    final sample = image.Image(width: 12, height: 12);
    for (final pixel in sample) {
      pixel.setRgb(190, 130, 100);
    }
    final dir = await Directory.systemTemp.createTemp('cube_');
    addTearDown(() => dir.delete(recursive: true));
    final input = File('${dir.path}/input.jpg'),
        output = File('${dir.path}/output.jpg');
    await input.writeAsBytes(image.encodeJpg(sample, quality: 100));
    PhotoFilter.original.writeJpeg(input.path, output.path, lut: lut);
    final pixel = image.decodeJpg(await output.readAsBytes())!.getPixel(5, 5);
    expect(pixel.r, closeTo(100, 4));
    expect(pixel.g, closeTo(130, 4));
    expect(pixel.b, closeTo(190, 4));
    lut.apply(sample, .5);
    expect(sample.getPixel(1, 1).r, 145);
    expect(sample.getPixel(1, 1).b, 145);
  });
  test('自拍镜像在保存时水平翻转，默认导出保留方向', () async {
    final dir = await Directory.systemTemp.createTemp('smart-photo-mirror-');
    addTearDown(() => dir.delete(recursive: true));
    final input = File('${dir.path}/input.jpg');
    final output = File('${dir.path}/output.jpg');
    final sample = image.Image(width: 32, height: 32);
    for (final pixel in sample) {
      pixel.setRgb(pixel.x < 16 ? 220 : 20, 40, pixel.x < 16 ? 20 : 220);
    }
    await input.writeAsBytes(image.encodeJpg(sample, quality: 100));
    PhotoFilter.original.writeJpeg(input.path, output.path, mirror: true);
    final mirrored = image.decodeJpg(await output.readAsBytes())!;
    expect(mirrored.getPixel(4, 16).b, greaterThan(180));
    expect(mirrored.getPixel(27, 16).r, greaterThan(180));
    PhotoFilter.original.writeJpeg(input.path, output.path);
    final normal = image.decodeJpg(await output.readAsBytes())!;
    expect(normal.getPixel(4, 16).r, greaterThan(180));
  });
  test(
    'black-and-white preview matrix matches grayscale JPEG export',
    () async {
      final dir = await Directory.systemTemp.createTemp('smart-photo-test-');
      final input = File('${dir.path}/input.jpg');
      final output = File('${dir.path}/output.jpg');
      addTearDown(() async {
        if (await input.exists()) await input.delete();
        if (await output.exists()) await output.delete();
        await dir.delete();
      });
      final sample = image.Image(width: 12, height: 8);
      image.fill(sample, color: image.ColorRgb8(190, 60, 20));
      sample.exif.imageIfd.orientation = 6;
      await input.writeAsBytes(image.encodeJpg(sample, quality: 100));

      PhotoFilter.mono.writeJpeg(input.path, output.path);

      final saved = image.decodeJpg(await output.readAsBytes())!;
      final pixel = saved.getPixel(2, 2);
      expect((saved.width, saved.height), (8, 12));
      expect(pixel.r, closeTo(94, 3));
      expect(pixel.r, pixel.g);
      expect(pixel.g, pixel.b);
      expect(PhotoFilter.mono.matrix.length, 20);

      exportFilteredPhoto((
        filter: PhotoFilter.mono,
        input: input.path,
        output: output.path,
        strength: 0,
        aspect: PhotoAspect.square,
        beauty: const PhotoBeauty(),
      ));
      final original = image.decodeJpg(await output.readAsBytes())!;
      expect((original.width, original.height), (8, 8));
      expect(original.getPixel(2, 2).r, closeTo(190, 5));
      expect(PhotoFilter.mono.matrixAt(0), PhotoFilter.original.matrix);
    },
  );
}
