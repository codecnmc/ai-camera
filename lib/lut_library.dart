import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'cube_lut.dart';

enum LutPreset {
  petal('樱花奶霜', '柔粉肤色 · 日光人像'),
  sea('海盐清晨', '青蓝暗部 · 海边与天空'),
  honey('蜜桃暖光', '琥珀高光 · 夕阳街景'),
  jade('雨后青苔', '低饱和绿 · 雨天与树林'),
  velvet('丝绒夜色', '冷影暖灯 · 夜景街拍');

  const LutPreset(this.title, this.description);
  final String title, description;

  (double, double, double) grade(double r, double g, double b) {
    final y = .2126 * r + .7152 * g + .0722 * b;
    final mid = 4 * y * (1 - y), shadow = (1 - y) * (1 - y), highlight = y * y;
    final foliage = (g - (r + b) * .5).clamp(0.0, 1.0);
    return switch (this) {
      petal => (
        .90 * r + .08 + .064 * mid,
        .88 * g + .067 + .012 * mid,
        .90 * b + .075 + .036 * mid,
      ),
      sea => (
        .90 * r + .04 * highlight + .02,
        .93 * g + .045 + .044 * mid,
        .9 * b + .096 * shadow + .07 * mid + .05,
      ),
      honey => (
        .97 * r + .053 + .09 * mid,
        .93 * g + .038 + .032 * mid,
        .85 * b + .065 * shadow + .018,
      ),
      jade => (
        .72 * r + .17 * y + .05 - .12 * foliage,
        .8 * g + .12 * y + .05 + .032 * mid,
        .78 * b + .13 * y + .056 + .075 * foliage,
      ),
      velvet => (
        r + .1 * highlight - .075 * mid,
        g - .074 * mid + .014,
        b + .116 * shadow - .075 * highlight,
      ),
    };
  }
}

CubeLut _generate(LutPreset style) => CubeLut.generate(style.grade);

class LutEntry {
  LutEntry(this.name, {this.preset, this.file, this.memory});
  final String name;
  final LutPreset? preset;
  final File? file;
  final CubeLut? memory;
  bool get builtIn => preset != null;

  Future<CubeLut> load() async {
    if (preset case final style?) return compute(_generate, style);
    if (memory case final cube?) return cube;
    return compute(CubeLut.parse, await file!.readAsBytes());
  }
}

class LutLibrary {
  static final builtIns = [
    for (final style in LutPreset.values) LutEntry(style.title, preset: style),
  ];
  static final _web = <LutEntry>[];
  static Future<Directory> _folder() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/luts',
  ).create(recursive: true);

  static Future<List<LutEntry>> entries() async {
    if (kIsWeb) return [...builtIns, ..._web];
    final folder = await _folder();
    final entries = <LutEntry>[];
    // 旧版本只有 custom.cube，直接引用，改名时再移入新目录。
    final old = File('${folder.parent.path}/custom.cube');
    if (await old.exists()) entries.add(LutEntry('原有 LUT', file: old));
    await for (final file in folder.list(followLinks: false)) {
      if (file is File && file.path.endsWith('.cube')) {
        final name = file.uri.pathSegments.last;
        entries.add(LutEntry(name.substring(0, name.length - 5), file: file));
      }
    }
    entries.sort((a, b) => a.name.compareTo(b.name));
    return [...builtIns, ...entries];
  }

  static String cleanName(String raw) {
    final name = raw.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), ' ').trim();
    return String.fromCharCodes(name.runes.take(40)).trim();
  }

  static Future<void> _validate(String name) async {
    if (cleanName(name) != name ||
        name.isEmpty ||
        name == '.' ||
        name == '..') {
      throw const FormatException('请输入有效的 LUT 名称');
    }
    if ((await entries()).any(
      (entry) => entry.name.toLowerCase() == name.toLowerCase(),
    )) {
      throw const FormatException('已存在同名 LUT，请换个名称');
    }
  }

  static Future<LutEntry> add(
    String name,
    Uint8List bytes,
    CubeLut cube,
  ) async {
    await _validate(name);
    if (kIsWeb) {
      final entry = LutEntry(name, memory: cube);
      _web.add(entry);
      return entry;
    }
    final file = File('${(await _folder()).path}/$name.cube');
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
    return LutEntry(name, file: file);
  }

  static Future<LutEntry> rename(LutEntry entry, String name) async {
    if (entry.builtIn) throw StateError('内置 LUT 不可改名');
    if (name == entry.name) return entry;
    await _validate(name);
    if (kIsWeb) {
      final updated = LutEntry(name, memory: entry.memory);
      _web[_web.indexOf(entry)] = updated;
      return updated;
    }
    final file = await entry.file!.rename(
      '${(await _folder()).path}/$name.cube',
    );
    return LutEntry(name, file: file);
  }

  static Future<void> remove(LutEntry entry) async {
    if (entry.builtIn) throw StateError('内置 LUT 不可删除');
    if (kIsWeb) {
      _web.remove(entry);
    } else {
      await entry.file!.delete();
    }
  }
}
