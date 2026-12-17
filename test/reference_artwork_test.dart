import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/decorative_ui.dart';
import 'package:smart_photo_camera/reference_artwork.dart';

void main() {
  test('生成素材已注册且格式正确', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final name in [
      'headings-atlas',
      'nav-shell',
      'nav-icons-atlas',
      'card-paper',
      'pose-shoulder',
      'pose-walking',
      'pose-seated',
    ]) {
      final webp = name.endsWith('atlas') || name == 'nav-shell';
      final bytes = await rootBundle.load(
        'assets/images/reference-v2/$name.${webp ? 'webp' : 'jpg'}',
      );
      if (webp) {
        expect(bytes.getUint32(8), 0x57454250, reason: name);
      } else {
        expect(bytes.getUint16(0), 0xffd8, reason: name);
      }
    }
  });
  testWidgets('底栏仅当前页面选中，中央拍照独立，图集区域在图片内', (tester) async {
    var selected = 0, shots = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            bottomNavigationBar: PhotoBottomTabs(
              selected: selected,
              onSelected: (value) => setState(() => selected = value),
              onCamera: () => shots++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Semantics selectedNode() => tester
        .widgetList<Semantics>(find.byType(Semantics))
        .singleWhere((widget) => widget.properties.selected == true);
    expect(selectedNode().properties.label, '拍照');
    await tester.tap(find.text('创作'));
    await tester.pumpAndSettle();
    expect(selectedNode().properties.label, '创作');
    await tester.tap(find.bySemanticsLabel('快捷拍照'));
    await tester.pump();
    expect(shots, 1);
    expect(selectedNode().properties.label, '创作');
    for (final region in NavigationArtwork.regions) {
      expect(region.left, greaterThanOrEqualTo(0));
      expect(region.top, greaterThanOrEqualTo(0));
      expect(region.right, lessThanOrEqualTo(1254));
      expect(region.bottom, lessThanOrEqualTo(1254));
    }
    expect(tester.takeException(), isNull);
  });
}
