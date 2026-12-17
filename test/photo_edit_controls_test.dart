import 'dart:io';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/photo_editor_page.dart';
import 'package:smart_photo_camera/photo_edit_controls.dart';

void main() {
  testWidgets('导出用户横图时保留比例并写入独立 JPEG', (tester) async {
    final data = img.encodePng(img.Image(width: 60, height: 30));
    const gallery = MethodChannel('app.smartphoto/gallery');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    img.Image? saved;
    messenger.setMockMethodCallHandler(gallery, (call) async {
      saved = img.decodeJpg(File(call.arguments as String).readAsBytesSync());
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(gallery, null));
    await tester.pumpWidget(
      MaterialApp(home: PhotoEditorPage(picked: (bytes: data, ratio: 2.0))),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '导出'),
    );
    await tester.runAsync(() async {
      await (button.onPressed! as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    expect(saved?.width, 60);
    expect(saved?.height, 30);
  });

  testWidgets('刻度调节和裁切框移动缩放应用有效，小屏没有溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: PhotoEditorPage()));
    await tester.pumpAndSettle();
    final ruler = find.byType(AdjustmentRuler);
    await tester.tapAt(tester.getTopLeft(ruler) + const Offset(270, 24));
    await tester.pump();
    expect(tester.widget<AdjustmentRuler>(ruler).value, greaterThan(20));
    await tester.tap(find.text('裁剪'));
    await tester.pumpAndSettle();
    final before = tester
        .widget<PhotoCropOverlay>(find.byType(PhotoCropOverlay))
        .rect;
    await tester.drag(
      find.byKey(const ValueKey('crop-corner-3')),
      const Offset(-25, -30),
    );
    await tester.pump();
    final smaller = tester
        .widget<PhotoCropOverlay>(find.byType(PhotoCropOverlay))
        .rect;
    expect(smaller.width, lessThan(before.width));
    expect(smaller.height, lessThan(before.height));
    await tester.drag(
      find.byKey(const ValueKey('crop-move')),
      const Offset(8, 8),
    );
    await tester.pump();
    final moved = tester
        .widget<PhotoCropOverlay>(find.byType(PhotoCropOverlay))
        .rect;
    expect(moved.left, greaterThan(smaller.left));
    await tester.tap(find.text('应用裁切'));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoCropOverlay), findsNothing);
    expect(find.byType(AdjustmentRuler), findsOneWidget);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.text('裁剪'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
