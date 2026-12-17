import 'dart:async';
import 'package:smart_photo_camera/pose_library.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/home_page.dart';
import 'package:smart_photo_camera/decorative_ui.dart';

void main() {
  testWidgets('底栏保留四页与中央拍照，姿势移除收藏和多层分类，小屏不溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('快捷拍照'), findsOneWidget);
    expect(find.byType(PhotoBottomTabs), findsOneWidget);
    final nav = find.byType(PhotoBottomTabs);
    await tester.tap(find.descendant(of: nav, matching: find.text('姿势')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('姿势灵感，找到适合你的姿态'), findsOneWidget);
    expect(find.byType(PoseCategoryChip), findsNothing);
    expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
    expect(find.text('侧颜仰视'), findsOneWidget);
    await tester.tap(find.text('风景'));
    await tester.pumpAndSettle();
    expect(find.text('樱映雪山'), findsOneWidget);
    expect(find.text('自然行走'), findsNothing);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑自然行走'));
    await tester.pumpAndSettle();
    expect(find.text('更换参考图'), findsOneWidget);
    expect(find.text('自然行走'), findsOneWidget);
    expect(find.text('分类词条'), findsOneWidget);
    expect(find.text('全身姿态 · 行走 / 动态'), findsOneWidget);
    await tester.tap(find.text('风景'));
    await tester.pumpAndSettle();
    expect(find.text('构图提示'), findsOneWidget);
    expect(find.text('半身'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('回眸肩视'));
    await tester.pumpAndSettle();
    final folder = await tester.runAsync(
      () => Directory.systemTemp.createTemp('pose_sort_'),
    );
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder!.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await folder!.delete(recursive: true);
    });
    final handle = find.byIcon(Icons.drag_handle_rounded).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('自然行走')));
    await tester.pump();
    await tester.runAsync(() async {
      final reordered = Completer<void>();
      void onChanged() => reordered.complete();
      PosePreset.custom.addListener(onChanged);
      try {
        await gesture.up();
        await reordered.future.timeout(const Duration(seconds: 10));
      } finally {
        PosePreset.custom.removeListener(onChanged);
      }
    });
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('自然行走')).dx,
      lessThan(tester.getCenter(find.text('回眸肩视')).dx),
    );
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 5 项'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除 5 个姿势？'), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索姿势'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pose-search')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('pose-search')), '坐姿');
    await tester.pumpAndSettle();
    expect(find.text('优雅坐姿'), findsOneWidget);
    expect(find.text('自然行走'), findsNothing);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
