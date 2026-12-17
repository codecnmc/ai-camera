import 'dart:typed_data';

typedef YuvPlane = ({Uint8List bytes, int rowStride, int pixelStride});

Uint8List packNv21(int width, int height, List<YuvPlane> planes) {
  if (width < 2 ||
      height < 2 ||
      width.isOdd ||
      height.isOdd ||
      planes.length != 3) {
    throw const FormatException('Invalid YUV420 frame dimensions or planes');
  }
  final [y, u, v] = planes;
  final ySize = width * height;
  final output = Uint8List(ySize + ySize ~/ 2);

  void validate(YuvPlane plane, int columns, int rows) {
    final rowLength = (columns - 1) * plane.pixelStride + 1;
    if (plane.pixelStride <= 0 ||
        plane.rowStride < rowLength ||
        plane.bytes.length < (rows - 1) * plane.rowStride + rowLength) {
      throw const FormatException('Truncated camera plane or invalid stride');
    }
  }

  final chromaWidth = width ~/ 2;
  final chromaHeight = height ~/ 2;
  validate(y, width, height);
  validate(u, chromaWidth, chromaHeight);
  validate(v, chromaWidth, chromaHeight);
  if (y.pixelStride == 1) {
    for (var row = 0; row < height; row++) {
      output.setRange(
        row * width,
        (row + 1) * width,
        y.bytes,
        row * y.rowStride,
      );
    }
  } else {
    for (var row = 0; row < height; row++) {
      for (var column = 0; column < width; column++) {
        output[row * width + column] =
            y.bytes[row * y.rowStride + column * y.pixelStride];
      }
    }
  }

  // CameraX 返回 Y、U、V 三平面，ML Kit 的 NV21 要求交错排列 V、U。
  var offset = ySize;
  for (var row = 0; row < chromaHeight; row++) {
    for (var column = 0; column < chromaWidth; column++) {
      output[offset++] = v.bytes[row * v.rowStride + column * v.pixelStride];
      output[offset++] = u.bytes[row * u.rowStride + column * u.pixelStride];
    }
  }
  return output;
}
