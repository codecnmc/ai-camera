import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/framing_guide.dart';

void main() {
  const rear = FramingGuide(selfie: false);
  const front = FramingGuide(selfie: true);

  Rect face(FramingGuide guide, {double dx = 0, double dy = 0, double? width}) {
    return Rect.fromCenter(
      center: guide.targetCenter.translate(dx, dy),
      width: width ?? guide.targetWidth,
      height: 0.25,
    );
  }

  test('后摄提示以拍摄者的左右为准', () {
    expect(rear.evaluate(face(rear, dx: -0.2)), Cue.left);
    expect(rear.evaluate(face(rear, dx: 0.2)), Cue.right);
    expect(rear.evaluate(face(rear, dy: -0.2)), Cue.up);
    expect(rear.evaluate(face(rear)), Cue.ready);
  });

  test('镜像自拍的左右提示反转，且不自动放大', () {
    expect(front.evaluate(face(front, dx: -0.2)), Cue.right);
    expect(front.evaluate(face(front, dx: 0.2)), Cue.left);
    expect(front.automaticZoom(face(front, width: 0.15), 1, 4), isNull);
  });

  test('自动放大仅用于居中偏小的人脸，且有倍率上限', () {
    expect(rear.evaluate(null), Cue.waiting);
    expect(rear.automaticZoom(face(rear, dx: 0.25, width: 0.12), 1, 4), isNull);
    expect(rear.automaticZoom(face(rear, width: 0.12), 1, 1.2), 1.2);
    expect(rear.automaticZoom(face(rear, width: 0.12), 1, 4), 1.35);
  });

  test('取景预览裁切后仍可正确定位原图中心', () {
    final bounds = coverInPreview(
      const Rect.fromLTWH(250, 500, 100, 200),
      const Size(600, 1200),
      const Size(300, 500),
    );
    expect(bounds.center, const Offset(0.5, 0.5));
    expect(bounds.height, closeTo(0.2, 0.0001));
  });
}
