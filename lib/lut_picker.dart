import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'beauty_preview.dart';
import 'cube_lut.dart';
import 'lut_library.dart';
import 'photo_beauty.dart';
import 'photo_input.dart';
import 'pose_library.dart';

typedef LutChoice = ({CubeLut cube, double strength, String name});

class LutIcon extends StatelessWidget {
  const LutIcon({super.key, required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icons/lut.webp',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

const _lake = 'assets/images/reference-v2/portrait-lake.jpg';

class LutPicker extends StatelessWidget {
  const LutPicker({
    super.key,
    required this.selected,
    required this.onSelected,
    this.onBrowse,
  });
  final LutChoice? selected;
  final ValueChanged<LutChoice> onSelected;
  final ValueChanged<bool>? onBrowse;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () async {
      onBrowse?.call(true);
      try {
        final result = await Navigator.push<LutChoice>(
          context,
          MaterialPageRoute(
            builder: (_) => LutLibraryPage(picking: true, initial: selected),
          ),
        );
        if (result != null) onSelected(result);
      } finally {
        onBrowse?.call(false);
      }
    },
    style: TextButton.styleFrom(
      backgroundColor: selected == null
          ? null
          : photoAccent.withValues(alpha: .22),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      foregroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xffffc4d5)
          : photoRose,
    ),
    icon: const LutIcon(size: 24),
    label: const Text('LUT'),
  );
}

class LutLibraryPage extends StatefulWidget {
  const LutLibraryPage({super.key, this.picking = false, this.initial});
  final bool picking;
  final LutChoice? initial;
  @override
  State<LutLibraryPage> createState() => _LutLibraryPageState();
}

class _LutLibraryPageState extends State<LutLibraryPage> {
  final _entries = [...LutLibrary.builtIns];
  final _cache = <LutPreset, CubeLut>{};
  late LutEntry _selected = _entries.first;
  CubeLut? _cube;
  late final _amount = ValueNotifier<double>(widget.initial?.strength ?? .8);
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  ImageProvider _source = const AssetImage(photoCover);
  bool _comparing = false, _busy = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = _request;
    try {
      final entries = await LutLibrary.entries();
      if (!mounted) return;
      setState(() {
        _entries
          ..clear()
          ..addAll(entries);
      });
      if (request != _request) return;
      final selected = entries
          .where((e) => e.name == widget.initial?.name)
          .firstOrNull;
      await _select(selected ?? entries.first);
    } catch (_) {
      if (!mounted) return;
      if (request == _request) await _select(_entries.first);
      if (mounted) _message('无法读取本地色彩库，仍可预览内置 LUT');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _select(LutEntry entry) async {
    final ticket = ++_request;
    setState(() {
      _selected = entry;
      _error = null;
      _cube = null;
    });
    try {
      final cube = _cache[entry.preset] ?? await entry.load();
      if (!mounted || ticket != _request) return;
      if (entry.preset case final preset?) _cache[preset] = cube;
      setState(() => _cube = cube);
    } catch (_) {
      if (mounted && ticket == _request) {
        setState(() => _error = '无法读取这个 LUT，请重新导入');
      }
    }
  }

  Future<String?> _name(String initial, {LutEntry? editing}) async {
    var value = initial;
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(editing == null ? '导入 LUT' : '重命名'),
          content: TextFormField(
            initialValue: initial,
            autofocus: true,
            maxLength: 40,
            onChanged: (text) => value = text,
            decoration: InputDecoration(labelText: '名称', errorText: error),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = LutLibrary.cleanName(value);
                if (name.isEmpty ||
                    name != value.trim() ||
                    name == '.' ||
                    name == '..') {
                  update(() => error = '请填写有效名称');
                  return;
                }
                if (_entries.any(
                  (e) =>
                      e != editing &&
                      e.name.toLowerCase() == name.toLowerCase(),
                )) {
                  update(() => error = '已有同名 LUT');
                  return;
                }
                Navigator.pop(ctx, name);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _manage(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final entry = _selected;
    try {
      if (action == 'import') {
        final file = await openFile();
        if (file == null || !mounted) return;
        if (await file.length() > CubeLut.maxBytes) {
          throw const FormatException('文件超过 24 MB');
        }
        final bytes = await file.readAsBytes();
        // 系统文档提供方可能改写扩展名，依据实际数据校验。
        final cube = await compute(CubeLut.parse, bytes);
        if (!mounted) return;
        final name = await _name(
          LutLibrary.cleanName(file.name.replaceFirst(RegExp(r'\.[^.]+$'), '')),
        );
        if (name == null || !mounted) return;
        final added = await LutLibrary.add(name, bytes, cube);
        if (!mounted) return;
        _request++;
        setState(() {
          _entries.add(added);
          _selected = added;
          _cube = cube;
          _error = null;
          _amount.value = 1;
        });
      } else if (action == 'rename') {
        final name = await _name(entry.name, editing: entry);
        if (name == null || !mounted) return;
        final updated = await LutLibrary.rename(entry, name);
        if (mounted) {
          setState(() {
            _entries[_entries.indexOf(entry)] = updated;
            _selected = updated;
          });
        }
      } else {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('删除「${entry.name}」？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('删除', style: TextStyle(color: photoRose)),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
        await LutLibrary.remove(entry);
        if (!mounted) return;
        _entries.remove(entry);
        await _select(_entries.first);
      }
    } catch (error) {
      if (mounted) {
        _message(
          error is FormatException && error.source == null
              ? error.message
              : '操作失败，请检查文件后重试',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _preview() => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _amount,
          child: Image(image: _source, fit: BoxFit.cover),
          builder: (_, value, child) => BeautyPreview(
            beauty: const PhotoBeauty(),
            lut: _cube,
            strength: _comparing ? 0 : value,
            photo: _source,
            child: child!,
          ),
        ),
        if (_cube == null || _busy)
          Center(
            child: _error == null
                ? const CircularProgressIndicator(color: Colors.white)
                : Material(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(_error!),
                    ),
                  ),
          ),
        Positioned(
          right: 12,
          bottom: 12,
          child: Listener(
            onPointerDown: (_) => setState(() => _comparing = true),
            onPointerUp: (_) => setState(() => _comparing = false),
            onPointerCancel: (_) => setState(() => _comparing = false),
            child: Material(
              color: Colors.black54,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  _comparing ? '原图' : '按住对比',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: photoPaper,
    appBar: AppBar(
      title: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LutIcon(size: 30),
          SizedBox(width: 8),
          Flexible(child: Text('LUT 色彩库')),
        ],
      ),
      centerTitle: true,
      actions: [
        TextButton.icon(
          onPressed: _busy ? null : () => _manage('import'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('导入'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .34).clamp(
                        118,
                        410,
                      ),
                      child: _preview(),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        for (final sample in [
                          ('人像', photoCover),
                          ('风景', _lake),
                        ])
                          TextButton(
                            onPressed: () =>
                                setState(() => _source = AssetImage(sample.$2)),
                            child: Text(sample.$1),
                          ),
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final picked = await pickPhoto(
                                    context,
                                    thumbnail: true,
                                  );
                                  if (mounted && picked != null) {
                                    setState(
                                      () => _source = MemoryImage(picked.bytes),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.photo_outlined, size: 18),
                          label: const Text('我的照片'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _selected.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'PhotoHeading',
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              color: photoRose,
                            ),
                          ),
                        ),
                        if (!_selected.builtIn)
                          PopupMenuButton<String>(
                            enabled: !_busy,
                            onSelected: _manage,
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text('重命名'),
                              ),
                              PopupMenuItem(value: 'delete', child: Text('删除')),
                            ],
                          ),
                        ValueListenableBuilder<double>(
                          valueListenable: _amount,
                          builder: (_, value, _) => Text(
                            '${(value * 100).round()}%',
                            style: const TextStyle(color: photoRose),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      _selected.preset?.description ??
                          '我的 LUT · ${_cube?.size ?? "…"} 阶',
                      style: const TextStyle(
                        color: Color(0xff876c6e),
                        fontSize: 13,
                      ),
                    ),
                    ValueListenableBuilder<double>(
                      valueListenable: _amount,
                      builder: (_, value, _) => Slider(
                        value: value,
                        activeColor: photoRose,
                        onChanged: (v) => _amount.value = v,
                      ),
                    ),
                    for (final builtIn in [true, false]) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                        child: Text(
                          builtIn ? '内置色调' : '我的 LUT',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: photoInk,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in _entries.where(
                            (e) => e.builtIn == builtIn,
                          ))
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text(
                                entry.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: _selected == entry,
                              selectedColor: const Color(0xfff5cfd6),
                              backgroundColor: Colors.white,
                              onSelected: _busy ? null : (_) => _select(entry),
                            ),
                          if (!builtIn)
                            ActionChip(
                              avatar: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('导入 .cube'),
                              onPressed: _busy ? null : () => _manage('import'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.picking)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: photoRose,
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    onPressed: _busy || _cube == null
                        ? null
                        : () => Navigator.pop(context, (
                            cube: _cube!,
                            strength: _amount.value,
                            name: _selected.name,
                          )),
                    child: const Text('使用此 LUT'),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
