import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'framing_guide.dart';
import 'nv21.dart';

// 只传像素平面，避免把控制器和原生检测器带进工作线程。
Uint8List _packAnalysisFrame(
  ({int width, int height, List<YuvPlane> planes}) frame,
) => packNv21(frame.width, frame.height, frame.planes);

class FaceFraming {
  final _detector = FaceDetector(
    options: FaceDetectorOptions(minFaceSize: 0.07),
  );
  final _pose = PoseDetector(options: PoseDetectorOptions());

  Future<({InputImage input, Size source, bool mirror})> prepareFrame(
    CameraImage image,
    CameraController camera,
  ) async {
    final android = Platform.isAndroid;
    final front = camera.description.lensDirection == CameraLensDirection.front;
    var degrees = camera.description.sensorOrientation;
    if (android) {
      final orientation =
          camera.value.lockedCaptureOrientation ??
          camera.value.deviceOrientation;
      final compensation = switch (orientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };
      degrees = (degrees + (front ? compensation : -compensation) + 360) % 360;
    }
    final rotation = InputImageRotationValue.fromRawValue(degrees);
    if (rotation == null) {
      throw const FormatException('Invalid camera frame rotation');
    }
    final nativeFormat = InputImageFormatValue.fromRawValue(image.format.raw);
    if (android
        ? nativeFormat != InputImageFormat.yuv_420_888 &&
              nativeFormat != InputImageFormat.nv21
        : nativeFormat != InputImageFormat.bgra8888 ||
              image.planes.length != 1) {
      throw const FormatException('Unsupported camera frame format');
    }

    final rawSize = Size(image.width.toDouble(), image.height.toDouble());
    final convert = android && nativeFormat == InputImageFormat.yuv_420_888;
    final bytes = convert
        ? await compute(_packAnalysisFrame, (
            width: image.width,
            height: image.height,
            planes: <YuvPlane>[
              for (final plane in image.planes)
                (
                  bytes: plane.bytes,
                  rowStride: plane.bytesPerRow,
                  pixelStride: plane.bytesPerPixel ?? 1,
                ),
            ],
          ))
        : image.planes.single.bytes;
    final input = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: rawSize,
        rotation: rotation,
        format: android ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
        bytesPerRow: android ? image.width : image.planes.single.bytesPerRow,
      ),
    );
    final source = android && (degrees == 90 || degrees == 270)
        ? rawSize.flipped
        : rawSize;
    return (input: input, source: source, mirror: front && android);
  }

  static double measureLight(CameraImage image) {
    // 在原始中心区域稀疏采样，亮度只用于曝光提示，不额外编码或留存帧。
    final plane = image.planes.first;
    var total = 0.0;
    var count = 0;
    for (var y = 2; y < 14; y++) {
      for (var x = 2; x < 14; x++) {
        final i =
            (image.height * y ~/ 16) * plane.bytesPerRow +
            (image.width * x ~/ 16) * (Platform.isAndroid ? 1 : 4);
        if (i + 2 >= plane.bytes.length) continue;
        total += Platform.isAndroid
            ? plane.bytes[i].toDouble()
            : .114 * plane.bytes[i] +
                  .587 * plane.bytes[i + 1] +
                  .299 * plane.bytes[i + 2];
        count++;
      }
    }
    return count == 0 ? 128.0 : total / count;
  }

  Future<
    ({Rect? face, BodyFraming? body, double light, double? yaw, double? pitch})
  >
  observe(
    CameraImage image,
    CameraController camera,
    Size viewport, {
    required bool preferBody,
    bool mirrorPreview = true,
  }) async {
    final frame = await prepareFrame(image, camera);
    final light = measureLight(image);
    Rect project(Rect bounds) {
      // CameraX 前摄取景是镜像，模型收到的图像未镜像。
      final visible = frame.mirror && mirrorPreview
          ? Rect.fromLTRB(
              frame.source.width - bounds.right,
              bounds.top,
              frame.source.width - bounds.left,
              bounds.bottom,
            )
          : bounds;
      return coverInPreview(visible, frame.source, viewport);
    }

    if (preferBody) {
      final poses = await _pose.processImage(frame.input);
      final points = poses.firstOrNull?.landmarks;
      Offset? landmark(PoseLandmarkType key) {
        final point = points?[key];
        if (point == null ||
            point.likelihood < 0.45 ||
            !point.x.isFinite ||
            !point.y.isFinite) {
          return null;
        }
        return project(Rect.fromLTWH(point.x, point.y, 0, 0)).center;
      }

      final shoulders = [
        landmark(PoseLandmarkType.leftShoulder),
        landmark(PoseLandmarkType.rightShoulder),
      ].nonNulls.toList();
      final hips = [
        landmark(PoseLandmarkType.leftHip),
        landmark(PoseLandmarkType.rightHip),
      ].nonNulls.toList();
      final ankles = [
        landmark(PoseLandmarkType.leftAnkle),
        landmark(PoseLandmarkType.rightAnkle),
      ].nonNulls.toList();
      final body = BodyFraming.fromLandmarks(
        shoulders: shoulders,
        hips: hips,
        ankles: ankles,
        aspect: viewport.aspectRatio,
        wrists: [
          landmark(PoseLandmarkType.leftWrist),
          landmark(PoseLandmarkType.rightWrist),
        ].nonNulls.toList(),
        head:
            landmark(PoseLandmarkType.nose) ??
            landmark(PoseLandmarkType.leftEar) ??
            landmark(PoseLandmarkType.rightEar),
      );
      if (body != null) {
        return (face: null, body: body, light: light, yaw: null, pitch: null);
      }
    }

    final faces = await _detector.processImage(frame.input);
    if (faces.isEmpty) {
      return (face: null, body: null, light: light, yaw: null, pitch: null);
    }
    final primary = faces.reduce((a, b) {
      final x = a.boundingBox;
      final y = b.boundingBox;
      return x.width * x.height >= y.width * y.height ? a : b;
    });
    return (
      face: project(primary.boundingBox),
      body: null,
      light: light,
      yaw: primary.headEulerAngleY,
      pitch: primary.headEulerAngleX,
    );
  }

  Future<void> close() async {
    await _detector.close();
    await _pose.close();
  }
}
