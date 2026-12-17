import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'app_icon.dart';
import 'package:flutter/material.dart';

const photoRose = Color(0xFF9E4D6D);
const photoPaper = Color(0xFFFFF8F8);
const photoInk = Color(0xFF3B3034);
const photoAccent = Color(0xFFE9AFC4);
const photoCover = 'assets/images/portrait-cover.jpg';

class PosePreset {
  const PosePreset(
    this.id,
    this.title,
    this.detail,
    this.action,
    this.icon, {
    required this.summary,
    this.landscape = false,
    required this.sceneTags,
    required this.cardRatio,
    required this.needsLegs,
    this.jpeg,
  });
  final String id, title, detail, action, summary, sceneTags;
  final double cardRatio;
  final bool needsLegs, landscape;
  final IconData icon;
  final Uint8List? jpeg;
  String get assetPath => 'assets/images/reference-v2/portrait-$id.jpg';
  static const shoulder = PosePreset(
    'shoulder',
    '回眸肩视',
    '半身 · 靠墙或沿街',
    '身体侧向一边，头轻轻回转',
    Icons.person_outline,
    summary: '不经意的回头，温柔又灵动',
    sceneTags: '人像写真 · 肩部 / 情绪',
    cardRatio: 390 / 448,
    needsLegs: false,
  );
  static const walking = PosePreset(
    'walking',
    '自然行走',
    '全身 · 街道或公园',
    '向前迈一小步，让双手自然摆动',
    Icons.directions_walk,
    summary: '放松步伐，抓拍动态的自然美',
    sceneTags: '全身姿态 · 行走 / 动态',
    cardRatio: 389 / 516,
    needsLegs: true,
  );
  static const seated = PosePreset(
    'seated',
    '优雅坐姿',
    '坐姿 · 咖啡馆或长椅',
    '坐在椅边，前臂自然搭在桌上',
    Icons.event_seat_outlined,
    summary: '自然支撑，展现松弛气质',
    sceneTags: '半身 / 坐姿 · 日常 / 气质',
    cardRatio: 390 / 410,
    needsLegs: false,
  );
  static const profile = PosePreset(
    'profile',
    '侧颜仰视',
    '半身 · 侧颜或逆光',
    '身体侧向光源，轻轻抬头',
    Icons.wb_sunny_outlined,
    summary: '抬头感受阳光，轮廓更立体',
    sceneTags: '半身 / 侧颜 · 情绪 / 光影',
    cardRatio: 389 / 316,
    needsLegs: false,
  );
  static const lake = PosePreset(
    'lake',
    '樱映雪山',
    '风景 · 山湖',
    '让花枝从左上角入画，湖岸放在下三分线',
    Icons.landscape_outlined,
    summary: '用近处花枝衬托远山',
    sceneTags: '风景 · 湖泊 / 春日',
    cardRatio: .8,
    needsLegs: false,
    landscape: true,
  );
  static const values = [shoulder, walking, seated, profile, lake];
  static final custom = ValueNotifier<List<PosePreset>>([]);
  static final _removed = <String>{};
  static bool _builtin(String id) => values.any((p) => p.id == id);
  static List<PosePreset> get templates => [
    for (final original in values)
      if (!_removed.contains(original.id))
        custom.value.where((p) => p.id == original.id).firstOrNull ?? original,
  ];
  static List<String> _order = [];
  static List<PosePreset> get all {
    final remaining = {
      for (final p in [
        ...custom.value.where((p) => !_builtin(p.id)),
        ...templates,
      ])
        p.id: p,
    };
    final ordered = <PosePreset>[];
    for (final id in _order) {
      final pose = remaining.remove(id);
      if (pose != null) ordered.add(pose);
    }
    return [...remaining.values, ...ordered];
  }

  // 只移动当前筛选结果占用的位置，其他分类的相对顺序保持不变。
  static Future<void> move(
    List<PosePreset> visible,
    String source,
    String target,
  ) async {
    final ids = visible.map((p) => p.id).toList();
    final index = ids.indexOf(target);
    if (index < 0 || source == target || !ids.remove(source)) return;
    ids.insert(index, source);
    final slots = ids.toSet();
    var next = 0;
    final order = [
      for (final p in all) slots.contains(p.id) ? ids[next++] : p.id,
    ];
    if (!kIsWeb) {
      final file = File('${(await _folder()).path}/order.json');
      final draft = File('${file.path}.tmp');
      await draft.writeAsString(jsonEncode(order), flush: true);
      await draft.rename(file.path);
    }
    _order = order;
    custom.value = [...custom.value];
  }

  factory PosePreset.personal(
    String id,
    String name,
    String instruction,
    bool full,
    Uint8List? bytes, {
    bool landscape = false,
    String? sceneTags,
    String? summary,
  }) {
    final tags = landscape
        ? '风景'
        : full
        ? '全身'
        : '半身';
    return PosePreset(
      id,
      name,
      tags,
      instruction,
      Icons.person,
      summary: summary ?? instruction,
      landscape: landscape,
      sceneTags: sceneTags ?? (landscape ? '风景' : '我的姿势 · $tags'),
      cardRatio: bytes == null
          ? values.firstWhere((p) => p.id == id).cardRatio
          : .8,
      needsLegs: !landscape && full,
      jpeg: bytes,
    );
  }
  static Future<Directory> _folder() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/my_poses',
  ).create(recursive: true);
  static Future<void> load() async {
    final loaded = <PosePreset>[];
    final folder = await _folder();
    final orderFile = File('${folder.path}/order.json');
    _order = [];
    if (await orderFile.exists()) {
      try {
        final order = jsonDecode(await orderFile.readAsString());
        if (order is List) _order = order.whereType<String>().toList();
      } on FormatException {
        // 排序记录损坏时仍然加载全部姿势。
      }
    }
    final removed = <String>{};
    await for (final file in folder.list()) {
      if (file is! File) continue;
      final id = file.uri.pathSegments.last.split('.').first;
      if (file.uri.pathSegments.last != '$id.json' ||
          (!_builtin(id) && !RegExp(r'^pose_[0-9]+$').hasMatch(id))) {
        continue;
      }
      try {
        final item = jsonDecode(await file.readAsString());
        if (_builtin(id) && item['removed'] == true) {
          removed.add(id);
          continue;
        }
        loaded.add(
          PosePreset.personal(
            id,
            item['name'],
            item['instruction'],
            item['full'],
            _builtin(id) && item['jpeg'] == null
                ? null
                : base64Decode(item['jpeg']),
            landscape: item['landscape'] ?? false,
            sceneTags: item['sceneTags'],
            summary: item['summary'],
          ),
        );
      } catch (_) {
        continue;
      }
    }
    _removed
      ..clear()
      ..addAll(removed);
    loaded.sort((a, b) => b.id.compareTo(a.id));
    custom.value = loaded;
  }

  Future<void> persist({bool remove = false}) async {
    // 内置图从资源包读取，仅保存改动或删除标记，避免重启后重新出现。
    if (!kIsWeb) {
      final file = File('${(await _folder()).path}/$id.json');
      if (remove && !_builtin(id)) {
        await file.delete();
      } else {
        final draft = File('${file.path}.tmp');
        await draft.writeAsString(
          jsonEncode(
            remove
                ? {'removed': true}
                : {
                    'name': title,
                    'instruction': action,
                    'full': needsLegs,
                    'landscape': landscape,
                    'sceneTags': sceneTags,
                    'summary': summary,
                    if (jpeg != null) 'jpeg': base64Encode(jpeg!),
                  },
          ),
          flush: true,
        );
        await draft.rename(file.path);
      }
    }
    if (remove && _builtin(id)) {
      _removed.add(id);
    } else {
      _removed.remove(id);
    }
    custom.value = [
      if (!remove && !custom.value.any((p) => p.id == id)) this,
      for (final p in custom.value)
        if (p.id != id) p else if (!remove) this,
    ];
  }
}

class PosePhoto extends StatelessWidget {
  const PosePhoto(this.pose, {super.key});
  final PosePreset pose;

  @override
  Widget build(BuildContext context) => pose.jpeg != null
      ? Image.memory(pose.jpeg!, fit: BoxFit.cover)
      : Image.asset(
          pose.assetPath,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
        );
}

Future<PosePreset?> showPoseLibrary(
  BuildContext context, {
  PosePreset? current,
  VoidCallback? onClear,
}) => showModalBottomSheet<PosePreset>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: photoPaper,
  builder: (context) => Theme(
    data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: photoInk)),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '姿势库',
              style: TextStyle(
                color: photoInk,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (onClear != null)
              TextButton.icon(
                onPressed: () {
                  onClear();
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.close_rounded),
                label: const Text('取消姿势引导'),
              ),
            const SizedBox(height: 16),
            for (final pose in PosePreset.all)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: current == pose ? photoAccent : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.pop(context, pose),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 66,
                          height: 102,
                          child: PosePhoto(pose),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pose.title,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: photoInk,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  pose.action,
                                  style: const TextStyle(color: photoInk),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(right: 14),
                          child: AppIcon(
                            Icons.arrow_outward,
                            size: 19,
                            color: photoInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  ),
);
