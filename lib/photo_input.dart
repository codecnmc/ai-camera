import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

typedef PickedPhoto = ({Uint8List bytes, double ratio});

Future<PickedPhoto?> pickPhoto(
  BuildContext context, {
  bool thumbnail = false,
}) async {
  try {
    final limit = thumbnail ? 1024.0 : 4096.0;
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: limit,
      maxHeight: limit,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      try {
        final image = frame.image;
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return (
          bytes: data!.buffer.asUint8List(),
          ratio: image.width / image.height,
        );
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法读取照片，请重新选择')));
    }
    return null;
  }
}
