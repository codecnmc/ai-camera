import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_photo_camera/update_package.dart';

void main() {
  test('补丁可重排原包数据，拒绝截断、越界和多余数据', () {
    final dir = Directory.systemTemp.createTempSync('yingka_delta');
    addTearDown(() => dir.deleteSync(recursive: true));
    final base = File('${dir.path}/base')..writeAsStringSync('abcde');
    final patch = File('${dir.path}/patch')..writeAsStringSync('xy');
    final target = File('${dir.path}/result');
    const operations = [
      [3, 2],
      [-1, 1],
      [0, 3],
      [-1, 1],
    ];
    restoreApk(base, patch, target, operations, 7);
    expect(target.readAsStringSync(), 'dexabcy');
    for (final size in [6, 8]) {
      expect(
        () => restoreApk(base, patch, target, operations, size),
        throwsFormatException,
      );
    }
    patch.writeAsStringSync('x');
    expect(
      () => restoreApk(base, patch, target, operations, 7),
      throwsFormatException,
    );
    patch.writeAsStringSync('xyz');
    expect(
      () => restoreApk(base, patch, target, operations, 7),
      throwsFormatException,
    );
    expect(
      () => restoreApk(base, patch, target, [
        [4, 2],
      ], 2),
      throwsFormatException,
    );
  });
}
