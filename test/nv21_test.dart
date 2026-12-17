import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/nv21.dart';

YuvPlane plane(List<int> bytes, int rowStride, [int pixelStride = 1]) => (
  bytes: Uint8List.fromList(bytes),
  rowStride: rowStride,
  pixelStride: pixelStride,
);

void main() {
  test('NV21 ignores row padding and interleaves shared chroma as VU', () {
    final bytes = packNv21(4, 2, [
      plane([1, 2, 3, 4, 98, 99, 5, 6, 7, 8], 6),
      plane([10, 20, 11], 4, 2),
      plane([21, 10, 22], 4, 2),
    ]);
    expect(bytes, [1, 2, 3, 4, 5, 6, 7, 8, 21, 10, 22, 11]);
  });

  test('truncated plane is detected before passing a frame to ML Kit', () {
    expect(
      () => packNv21(2, 2, [
        plane([1, 2, 3], 2),
        plane([4], 1),
        plane([5], 1),
      ]),
      throwsFormatException,
    );
  });
}
