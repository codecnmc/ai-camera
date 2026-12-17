import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/lut_library.dart';
import 'package:smart_photo_camera/cube_lut.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('五个内置 LUT 生成独立的非线性颜色表', () async {
    final colors = <String>{};
    for (final entry in LutLibrary.builtIns) {
      final cube = await entry.load();
      expect(cube.size, 17);
      colors.add(base64Encode(cube.pixels));
    }
    expect(colors.length, 5);
  });
  test('保留旧 LUT，多份导入可重载、改名、删除并拒绝重名', () async {
    final folder = await Directory.systemTemp.createTemp('lut_library_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await folder.delete(recursive: true);
    });
    final bytes = utf8.encode(
      'LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1',
    );
    await File('${folder.path}/custom.cube').writeAsBytes(bytes);
    final legacy = (await LutLibrary.entries()).last;
    expect(legacy.name, '原有 LUT');
    final cube = CubeLut.parse(bytes);
    final added = await LutLibrary.add('试色', bytes, cube);
    await expectLater(LutLibrary.add('试色', bytes, cube), throwsFormatException);
    await expectLater(
      LutLibrary.rename(added, '../test'),
      throwsFormatException,
    );
    await LutLibrary.rename(legacy, '奶油');
    final saved = await LutLibrary.entries();
    expect(saved.where((e) => !e.builtIn).length, 2);
    expect(
      (await saved.firstWhere((e) => e.name == '奶油').load()).pixels,
      cube.pixels,
    );
    await LutLibrary.remove(added);
    expect((await LutLibrary.entries()).last.name, '奶油');
  });
}
