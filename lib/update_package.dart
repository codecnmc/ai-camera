import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

const _releases = 'https://github.com/codecnmc/ai-camera/releases';
const _limit = 512 * 1024 * 1024;

Future<Map<String, dynamic>?> latestRelease() async {
  final response = await http
      .get(Uri.parse('$_releases/latest/download/yingka.json'))
      .timeout(const Duration(seconds: 20));
  if (response.statusCode == 404) return null;
  if (response.statusCode != 200) throw const HttpException('GitHub');
  final data =
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(data['version']) ||
      data['code'] is! int ||
      data['size'] is! int ||
      data['size'] <= 0 ||
      data['size'] > _limit) {
    throw const FormatException();
  }
  return data;
}

Future<String> fileHash(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

// 指令 [起点, 长度] 复制旧 APK 的压缩数据，起点 -1 表示顺序读取差分文件。
void restoreApk(
  File base,
  File patch,
  File output,
  List operations,
  int expected,
) {
  final old = base.openSync();
  try {
    final changes = patch.openSync();
    try {
      final result = output.openSync(mode: FileMode.write);
      try {
        var written = 0;
        for (final step in operations) {
          final offset = step[0] as int;
          var remaining = step[1] as int;
          if (offset < -1 || remaining <= 0 || remaining > expected - written) {
            throw const FormatException();
          }
          final source = offset == -1 ? changes : old;
          if (offset >= 0) old.setPositionSync(offset);
          while (remaining > 0) {
            final block = source.readSync(min(remaining, 256 * 1024));
            if (block.isEmpty) throw const FormatException();
            result.writeFromSync(block);
            written += block.length;
            remaining -= block.length;
          }
        }
        if (written != expected ||
            changes.positionSync() != changes.lengthSync()) {
          throw const FormatException();
        }
      } finally {
        result.closeSync();
      }
    } finally {
      changes.closeSync();
    }
  } finally {
    old.closeSync();
  }
}

Future<void> prepareUpdate(
  Map<String, dynamic> info,
  Map<String, dynamic> release,
  bool delta,
) async {
  final folder = await Directory(
    '${info['cache']}/updates',
  ).create(recursive: true);
  final output = File('${folder.path}/yingka.apk');
  if (await output.exists()) {
    if (await fileHash(output) == release['sha256']) return;
    await output.delete();
  }
  final temp = File('${folder.path}/download.tmp');
  final version = release['version'];
  final uri = Uri.parse(
    '$_releases/download/v$version/Yingka-$version-arm64.${delta ? 'delta' : 'apk'}',
  );
  final expected = (delta ? release['patchSize'] : release['size']) as int;
  if (expected <= 0 || expected > _limit) throw const FormatException();
  final client = http.Client();
  try {
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) throw const HttpException('GitHub');
    var received = 0;
    await response.stream
        .timeout(const Duration(seconds: 30))
        .map((chunk) {
          received += chunk.length;
          if (received > expected) throw const FormatException();
          return chunk;
        })
        .pipe(temp.openWrite());
    if (received != expected) throw const FormatException();
    if (delta) {
      restoreApk(
        File(info['source']),
        temp,
        output,
        release['operations'],
        release['size'],
      );
    } else {
      await temp.rename(output.path);
    }
    if (await fileHash(output) != release['sha256']) {
      throw const FormatException();
    }
  } catch (_) {
    if (await output.exists()) await output.delete();
    rethrow;
  } finally {
    client.close();
    if (await temp.exists()) await temp.delete();
  }
}
