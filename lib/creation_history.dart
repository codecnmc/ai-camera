import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'creation_service.dart';

typedef CreationRecord = ({String id, String title, DateTime updated});

class CreationHistory {
  CreationHistory({this.directory});
  final Directory? directory;
  static final _web = <String, List<CreationTurn>>{};
  static Future<void> _writes = Future.value();

  Future<Directory> _folder() async =>
      directory ??
      Directory('${(await getApplicationSupportDirectory()).path}/creations');

  // 每轮图片只写一次，提示词修改只替换会话索引。写入按提交顺序执行。
  Future<void> save(String id, List<CreationTurn> turns) {
    final snapshot = [
      for (final t in turns)
        CreationTurn(t.text, t.photo, t.reply, t.prompt, hasDraft: t.hasDraft)
          ..preview = t.preview
          ..image = t.image,
    ];
    final next = _writes.then((_) async {
      if (kIsWeb) {
        _web.remove(id);
        _web[id] = snapshot;
        return;
      }
      final folder = await _folder();
      await folder.create(recursive: true);
      final base = '${folder.path}/$id';
      final rows = <Map<String, dynamic>>[];
      for (final (i, t) in snapshot.indexed) {
        Future<void> store(String kind, Uint8List? bytes) async {
          if (bytes == null) return;
          final file = File('$base-$i-$kind');
          if (await file.exists()) return;
          final temp = File('${file.path}.tmp');
          await temp.writeAsBytes(bytes, flush: true);
          await temp.rename(file.path);
        }

        await store('ref', t.preview);
        await store('image', t.image);
        rows.add({
          'text': t.text,
          'reply': t.reply,
          'prompt': t.prompt,
          'draft': t.hasDraft,
          'photo': t.photo,
          'ref': t.preview != null,
          'image': t.image != null,
        });
      }
      final temp = File('$base.tmp');
      await temp.writeAsString(jsonEncode(rows), flush: true);
      await temp.rename('$base.json');
    });
    _writes = next.catchError((Object _) {});
    return next;
  }

  // 与保存共用队列，避免延迟的写入恢复已删除的会话。
  Future<void> delete(Set<String> ids) {
    final selected = Set.of(ids);
    final next = _writes.then((_) async {
      if (kIsWeb) {
        _web.removeWhere((id, _) => selected.contains(id));
        return;
      }
      final folder = await _folder();
      if (!await folder.exists()) return;
      final pattern = RegExp(
        r'^([0-9]+)(?:[.]json|[.]tmp|-[0-9]+-(?:ref|image)(?:[.]tmp)?)$',
      );
      final files = await folder.list(followLinks: false).toList();
      // 先移除会话索引，避免图片清理中断后仍展示损坏的会话。
      files.sort(
        (a, b) => (a.path.endsWith('.json') ? 0 : 1).compareTo(
          b.path.endsWith('.json') ? 0 : 1,
        ),
      );
      for (final file in files.whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (selected.contains(pattern.firstMatch(name)?.group(1))) {
          await file.delete();
        }
      }
    });
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<List<CreationRecord>> list() async {
    await _writes;
    if (kIsWeb) {
      return [
        for (final id in _web.keys.toList().reversed)
          (
            id: id,
            title: _web[id]!.first.text,
            updated: DateTime.fromMicrosecondsSinceEpoch(int.parse(id)),
          ),
      ];
    }
    final folder = await _folder();
    final records = <CreationRecord>[];
    if (!await folder.exists()) return records;
    await for (final file in folder.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      final id = file.uri.pathSegments.last.split('.').first;
      try {
        final rows = jsonDecode(await file.readAsString()) as List;
        records.add((
          id: id,
          title: rows.first['text'] as String,
          updated: await file.lastModified(),
        ));
      } on FormatException {
        continue;
      }
    }
    return records..sort((a, b) => b.updated.compareTo(a.updated));
  }

  Future<List<CreationTurn>> load(String id) async {
    await _writes;
    if (kIsWeb) return List.of(_web[id]!);
    final base = '${(await _folder()).path}/$id';
    final rows = jsonDecode(await File('$base.json').readAsString()) as List;
    final turns = <CreationTurn>[];
    for (final (i, row) in rows.indexed) {
      final t = CreationTurn(
        row['text'],
        // 旧会话会保存内置样片的原始资源路径。
        switch (row['photo']) {
          'assets/images/reference-v2/pose-shoulder.png' =>
            'assets/images/reference-v2/pose-shoulder.jpg',
          'assets/images/reference-v2/pose-seated.png' =>
            'assets/images/reference-v2/pose-seated.jpg',
          final photo => photo as String?,
        },
        row['reply'],
        row['prompt'],
        hasDraft: row['draft'],
      );
      if (row['ref'] == true) {
        t.preview = await File('$base-$i-ref').readAsBytes();
      }
      if (row['image'] == true) {
        t.image = await File('$base-$i-image').readAsBytes();
      }
      turns.add(t);
    }
    return turns;
  }
}
