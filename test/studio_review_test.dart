import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/home_page.dart';
import 'package:smart_photo_camera/decorative_ui.dart';
import 'package:smart_photo_camera/photo_editor_page.dart';

void main() {
  testWidgets('小屏最后一行卡片完全高于底栏，设置可展开', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    for (final label in ['拍照', '姿势']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final nav = find.byType(PhotoBottomTabs);
      expect(
        find.image(const AssetImage('assets/images/blossom-paper.jpg')),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: nav, matching: find.byType(BlossomBackdrop)),
        findsOneWidget,
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.transparent,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byType(PhotoBottomTabs)).dy;
      expect(
        tester.getBottomLeft(find.byType(ListView)).dy,
        lessThanOrEqualTo(top),
      );
      for (final card in find.byType(PoseCard).evaluate()) {
        expect(
          tester.getBottomLeft(find.byWidget(card.widget)).dy,
          lessThan(top),
        );
      }
      expect(find.text('侧颜仰视'), findsOneWidget);
    }
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('密钥存在哪里？'), 160);
    await tester.pumpAndSettle();
    await tester.tap(find.text('密钥存在哪里？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('公共设备'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('样片带入编辑，AI 示例填入描述，发送和新建对话', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('创作'));
    await tester.ensureVisible(find.text('春日漫步'));
    await tap(find.text('春日漫步'));
    expect(
      tester.widget<PhotoEditorPage>(find.byType(PhotoEditorPage)).photo,
      contains('walking'),
    );
    await tap(find.text('滤镜'));
    await tap(find.byTooltip('关闭编辑'));
    FlutterSecureStorage.setMockInitialValues({
      'smartphoto.scene-ai.v1': '{"endpoint":"","token":"","model":""}',
    });
    await tap(find.text('AI 创作'));
    await tap(find.text('樱花写真'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      contains('回眸'),
    );
    await tap(find.byTooltip('发送'));
    expect(find.textContaining('请先配置视觉 AI'), findsOneWidget);
    await tap(find.byTooltip('新建对话'));
    expect(find.textContaining('请先配置视觉 AI'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
