import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:smart_photo_camera/photo_beauty.dart';
import 'package:smart_photo_camera/photo_filter.dart';

void main() {
  test('零强度保持原像素，肤色提亮红润不修改蓝色背景', () {
    final photo = image.Image(width: 12, height: 12);
    image.fill(photo, color: image.ColorRgb8(190, 130, 100));
    photo.setPixelRgb(0, 0, 0, 40, 220);
    const PhotoBeauty().apply(photo);
    expect(photo.getPixel(4, 4).r, 190);
    const PhotoBeauty(brighten: 1, rosy: 1).apply(photo);
    expect(photo.getPixel(4, 4).r, greaterThan(190));
    expect(photo.getPixel(4, 4).g, greaterThan(130));
    expect(photo.getPixel(0, 0).b, 220);
    expect(photo.getPixel(0, 0).r, 0);
  });
  test('磨皮减少肤色细小噪点，导出文件保留美肤效果', () async {
    final photo = image.Image(width: 12, height: 12);
    image.fill(photo, color: image.ColorRgb8(190, 130, 100));
    photo.setPixelRgb(5, 5, 210, 150, 120);
    const PhotoBeauty(smooth: 1).apply(photo);
    expect(photo.getPixel(5, 5).r, lessThan(210));
    final dir = await Directory.systemTemp.createTemp('beauty-export-');
    addTearDown(() => dir.delete(recursive: true));
    final input = File('${dir.path}/input.jpg');
    final output = File('${dir.path}/output.jpg');
    await input.writeAsBytes(image.encodeJpg(photo));
    exportFilteredPhoto((
      filter: PhotoFilter.original,
      input: input.path,
      output: output.path,
      strength: 0,
      aspect: PhotoAspect.square,
      beauty: const PhotoBeauty(brighten: 1),
    ));
    final saved = image.decodeJpg(await output.readAsBytes())!;
    expect(saved.getPixel(2, 2).r, greaterThan(photo.getPixel(2, 2).r));
  });
}
