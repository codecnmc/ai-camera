import 'photo_input.dart';
import 'creation_history.dart';
import 'creation_result.dart';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as image;
import 'creation_service.dart';
import 'scene_coach.dart';
import 'settings_page.dart';
import 'system_asr.dart';
import 'decorative_ui.dart';
import 'pose_library.dart';

Uint8List _thumbnail(Uint8List data) {
  final source = image.decodeImage(data)!;
  return image.encodeJpg(image.copyResize(source, width: 480), quality: 82);
}

class AiCreationPage extends StatefulWidget {
  const AiCreationPage({super.key, this.service});
  final CreationService? service;
  @override
  State<AiCreationPage> createState() => _AiCreationPageState();
}

class _AiCreationPageState extends State<AiCreationPage> {
  static const rose = Color(0xff9e5054), ink = Color(0xff663c3a);
  static const examples = [
    (
      name: '樱花写真',
      photo: 'assets/images/reference-v2/pose-shoulder.jpg',
      prompt: '在樱花树下拍一张回眸人像，背景柔和虚化。',
    ),
    (name: '夏日胶片', photo: photoCover, prompt: '午后的街角，树影落在肩上，暖色胶片质感。'),
    (
      name: '花园午茶',
      photo: 'assets/images/reference-v2/pose-seated.jpg',
      prompt: '坐在花园咖啡桌边，托着下巴，光线柔和自然。',
    ),
  ];
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _messages = <CreationTurn>[];
  final _history = CreationHistory();
  String _id = DateTime.now().microsecondsSinceEpoch.toString();
  Timer? _saveTimer;
  CreationTurn? _pending;
  Uint8List? _picked;

  void _saveHistory() {
    _saveTimer?.cancel();
    if (_messages.isEmpty) return;
    _history.save(_id, _messages).catchError((Object error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本次对话未能保存，请检查本机存储')));
      }
    });
  }

  void _resetConversation() {
    if (_saveTimer?.isActive == true) _saveHistory();
    _messages.clear();
    _id = DateTime.now().microsecondsSinceEpoch.toString();
    _photo = null;
    _picked = null;
    _dictation = null;
    _error = null;
    _needsChat = _needsImage = false;
    _text.clear();
    _focus.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _openHistory() {
    if (_saveTimer?.isActive == true) _saveHistory();
    _run('正在读取历史…', () async {
      final records = await _history.list();
      if (!mounted) return;
      final selected = <String>{};
      var managing = false;
      var deleting = false;
      final id = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: photoPaper,
        builder: (sheet) => StatefulBuilder(
          builder: (context, update) {
            Future<bool> remove(Set<String> ids) async {
              if (deleting) return false;
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: Text('删除 ${ids.length} 条创作历史？'),
                  content: const Text('对话、参考图副本和生成图将从本机移除，无法恢复。已保存到相册的照片会保留。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('确认删除'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return false;
              update(() => deleting = true);
              try {
                await _history.delete(ids);
                if (mounted && ids.contains(_id)) setState(_resetConversation);
                if (context.mounted) {
                  update(() {
                    records.removeWhere((record) => ids.contains(record.id));
                    selected.clear();
                    managing = false;
                  });
                }
              } catch (_) {
                if (mounted) {
                  final current = await _history.list();
                  if (mounted &&
                      ids.contains(_id) &&
                      !current.any((r) => r.id == _id)) {
                    setState(_resetConversation);
                  }
                  if (context.mounted) {
                    update(() {
                      records
                        ..clear()
                        ..addAll(current);
                      selected.removeWhere(
                        (id) => !current.any((r) => r.id == id),
                      );
                    });
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      const SnackBar(content: Text('部分记录删除失败，请重试')),
                    );
                  }
                }
              } finally {
                if (context.mounted) update(() => deleting = false);
              }
              // 列表由数据源刷新，取消 Dismissible 自身的二次移除。
              return false;
            }

            return PopScope(
              canPop: !deleting,
              child: SafeArea(
                child: AbsorbPointer(
                  absorbing: deleting,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '创作历史',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (records.isNotEmpty)
                              TextButton(
                                onPressed: () => update(() {
                                  managing = !managing;
                                  selected.clear();
                                }),
                                child: Text(managing ? '完成' : '管理'),
                              ),
                          ],
                        ),
                      ),
                      if (records.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Text('还没有保存的对话'),
                        ),
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: records.length,
                          itemBuilder: (_, i) {
                            final record = records[i];
                            final checked = selected.contains(record.id);
                            return Dismissible(
                              key: ValueKey(record.id),
                              direction: managing
                                  ? DismissDirection.none
                                  : DismissDirection.endToStart,
                              background: const ColoredBox(
                                color: photoRose,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: EdgeInsets.only(right: 24),
                                    child: Text(
                                      '删除',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ),
                              ),
                              confirmDismiss: (_) => remove({record.id}),
                              child: ListTile(
                                title: Text(
                                  record.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  record.updated.toLocal().toString().substring(
                                    0,
                                    16,
                                  ),
                                ),
                                trailing: managing
                                    ? Icon(
                                        checked
                                            ? Icons.check_circle
                                            : Icons.circle_outlined,
                                        color: photoRose,
                                      )
                                    : const Icon(Icons.chevron_right_rounded),
                                onTap: () {
                                  if (!managing) {
                                    Navigator.pop(sheet, record.id);
                                    return;
                                  }
                                  update(() {
                                    if (checked) {
                                      selected.remove(record.id);
                                    } else {
                                      selected.add(record.id);
                                    }
                                  });
                                },
                              ),
                            );
                          },
                        ),
                      ),
                      if (managing)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              TextButton(
                                onPressed: () => update(() {
                                  if (selected.length == records.length) {
                                    selected.clear();
                                  } else {
                                    selected.addAll(records.map((r) => r.id));
                                  }
                                }),
                                child: Text(
                                  selected.length == records.length
                                      ? '取消全选'
                                      : '全选',
                                ),
                              ),
                              FilledButton(
                                onPressed: selected.isEmpty
                                    ? null
                                    : () => remove(Set.of(selected)),
                                child: Text('删除（${selected.length}）'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      if (id == null || !mounted) return;
      final turns = await _history.load(id);
      if (!mounted) return;
      _resetConversation();
      _id = id;
      _messages.addAll(turns);
    });
  }

  String? _photo, _progress, _error;
  bool _needsChat = false, _needsImage = false;
  bool get _busy => _progress != null;
  late final _service = widget.service ?? CreationService();
  final _asr = SystemAsr();
  bool _aiReady = false;
  String? _dictation;
  @override
  void initState() {
    super.initState();
    _refreshAi();
  }

  Future<void> _refreshAi() async {
    final ready = await hasVoiceAi();
    if (mounted) setState(() => _aiReady = ready);
  }

  @override
  void dispose() {
    if (_progress == '正在准备录音…' || _progress == '可以说话了') {
      _asr.stop().catchError((_) {});
    }
    if (_saveTimer?.isActive == true) _saveHistory();
    _scroll.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _draft(String text) {
    if (_busy) return;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  void _bottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _run(String progress, Future<void> Function() action) async {
    if (_busy) return;
    _focus.unfocus();
    setState(() {
      _progress = progress;
      _error = null;
      _needsImage = _needsChat = false;
    });
    try {
      await action();
    } on AiFailure catch (failure) {
      _error = progress == '正在思考…'
          ? '视觉 AI 对话 · ${failure.message}'
          : failure.message;
      if (progress == '正在生成图片…') _needsImage = true;
    } on PlatformException catch (failure) {
      _error = progress == '正在准备录音…'
          ? failure.message ?? '系统识别失败'
          : '请检查设备的安全存储';
    } catch (_) {
      if (progress == '正在读取历史…') {
        _error = '无法读取本机创作历史';
        return;
      }
      _error = switch (progress) {
        '正在准备录音…' => '识别超时或系统服务不可用',
        '正在思考…' => '视觉 AI 返回的对话草稿格式异常，请检查视觉 AI 的模型与协议',
        '正在生成图片…' => '生图请求异常，请在生图 API 设置中测试当前端点',
        _ => '参考图处理失败，请重新选择图片',
      };
    } finally {
      if (mounted) {
        if (_pending case final failed?) {
          _photo = failed.photo;
          _picked = failed.photo == null ? failed.preview : null;
          _text.text = failed.text;
          _pending = null;
        }
        setState(() => _progress = null);
        _bottom();
      }
    }
  }

  void _send() {
    final text = _text.text.trim();
    if (_busy || (text.isEmpty && _picked == null && _photo == null)) return;
    final photo = _photo;
    final picked = _picked;
    final outgoing = CreationTurn(
      text.isEmpty ? '请分析这张图片' : text,
      photo,
      '',
      '',
    )..preview = picked;
    _pending = outgoing;
    _picked = null;
    _photo = null;
    _text.clear();
    _bottom();
    _run('正在思考…', () async {
      final config = await readSceneSettings();
      if (config == null) {
        _needsChat = true;
        throw const AiFailure('请先配置视觉 AI，接通创作对话');
      }
      Uint8List? thumbnail = picked;
      if (photo != null) {
        final data = await rootBundle.load(photo);
        thumbnail = await compute(
          _thumbnail,
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }
      if (!mounted) return;
      final turn = await _service.discuss(
        config,
        _messages,
        text.isEmpty ? "请分析这张图片" : text,
        photo,
        thumbnail,
      );
      turn.preview = thumbnail;
      _pending = null;
      _messages.add(turn);
      _saveHistory();
    });
  }

  void _generate(CreationTurn turn) {
    final prompt = turn.prompt.trim();
    if (_busy ||
        prompt.isEmpty ||
        turn.image != null ||
        turn != _messages.last) {
      return;
    }
    _run('正在生成图片…', () async {
      final config = await readImageSettings();
      if (config == null) {
        _needsImage = true;
        throw const AiFailure('请配置生图模型和 API Key，再确认生成');
      }
      if (!mounted) return;
      final reference = turn.preview;
      if (reference != null) {
        final send = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('使用参考图生成'),
            content: Text('将提示词和参考图缩略图发送至 ${config.endpoint.host}'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('发送并生成'),
              ),
            ],
          ),
        );
        if (send != true || !mounted) return;
      }
      final bytes = await _service.generate(
        config,
        prompt,
        reference: reference,
      );
      try {
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
        try {
          final frame = await codec.getNextFrame();
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
      } catch (_) {
        throw const AiFailure('服务已响应，但图片解码失败，请检查返回的图片文件');
      }
      turn.image = bytes;
      _saveHistory();
    });
  }

  void _dictate() {
    _run('正在准备录音…', () async {
      final speech = await _asr.listenLocal(
        onReady: () {
          if (mounted) setState(() => _progress = '可以说话了');
        },
      );
      if (mounted) _dictation = speech;
    });
  }

  Widget _answer(CreationTurn turn) {
    if (turn == _pending) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: rose),
            ),
            SizedBox(width: 10),
            Text('正在思考…', style: TextStyle(color: rose)),
          ],
        ),
      );
    }
    final draft = turn == _messages.last && turn.image == null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            turn.reply,
            style: const TextStyle(color: ink, height: 1.6),
          ),
          if (turn.hasDraft && turn.preview != null && turn.image == null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.memory(
                      turn.preview!,
                      width: 58,
                      height: 58,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('参考图', style: TextStyle(color: rose)),
                  ),
                ],
              ),
            ),
          if (turn.hasDraft && !draft && turn.image == null)
            SelectableText(turn.prompt, style: const TextStyle(color: ink)),
          if (turn.hasDraft && draft) ...[
            const SizedBox(height: 12),
            TextFormField(
              key: ObjectKey(turn),
              initialValue: turn.prompt,
              enabled: !_busy,
              minLines: 2,
              maxLines: 6,
              maxLength: 4000,
              decoration: const InputDecoration(
                labelText: '生图提示词 · 可编辑',
                filled: true,
                fillColor: Color(0xfffffaf7),
              ),
              onChanged: (value) {
                setState(() => turn.prompt = value);
                _saveTimer?.cancel();
                _saveTimer = Timer(
                  const Duration(milliseconds: 350),
                  _saveHistory,
                );
              },
            ),
            FilledButton(
              onPressed:
                  _busy ||
                      turn.prompt.trim().isEmpty ||
                      turn.prompt.length > 4000
                  ? null
                  : () => _generate(turn),
              style: FilledButton.styleFrom(backgroundColor: rose),
              child: const Text('确认提示词并生成'),
            ),
          ],
          if (turn.image != null)
            CreationResult(
              key: ObjectKey(turn),
              bytes: turn.image!,
              prompt: turn.prompt,
            ),
        ],
      ),
    );
  }

  void _choose() async {
    final photo = await pickPhoto(context, thumbnail: true);
    if (!mounted || photo == null || _busy) return;
    await _run('正在准备照片…', () async {
      _picked = await compute(_thumbnail, photo.bytes);
      _photo = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: BlossomBackdrop(
      child: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '返回创作',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: ink,
                  ),
                ),
                const Expanded(
                  child: Center(
                    child: Text(
                      'AI 创作',
                      style: TextStyle(
                        fontFamily: 'PhotoHeading',
                        fontSize: 21,
                        color: ink,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '创作历史',
                  onPressed: _busy ? null : _openHistory,
                  icon: const Icon(Icons.history_rounded, color: ink),
                ),
                IconButton(
                  tooltip: '新建对话',
                  onPressed: _busy ? null : () => setState(_resetConversation),
                  icon: const Icon(Icons.edit_square, size: 21, color: ink),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                children: [
                  if (_messages.isEmpty && _pending == null) ...[
                    const SizedBox(height: 112, child: StudioArt('dream')),
                    const SizedBox(height: 12),
                    const Text(
                      '想创作怎样的画面？',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'PhotoHeading',
                        fontSize: 23,
                        color: ink,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '选择一张样片，或写下你的想法',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Color(0xff876663)),
                    ),
                    const SizedBox(height: 28),
                    const StudioSection('灵感示例'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        for (final item in examples) ...[
                          if (item != examples.first) const SizedBox(width: 9),
                          Expanded(
                            child: Semantics(
                              button: true,
                              child: GestureDetector(
                                onTap: _busy
                                    ? null
                                    : () {
                                        setState(() {
                                          _picked = null;
                                          _photo = item.photo;
                                        });
                                        _draft(item.prompt);
                                      },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: AspectRatio(
                                    aspectRatio: .68,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.asset(
                                          item.photo,
                                          fit: BoxFit.cover,
                                          alignment: const Alignment(.55, 0),
                                        ),
                                        const DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.transparent,
                                                Color(0xaa341d22),
                                              ],
                                              stops: [.54, 1],
                                            ),
                                          ),
                                        ),
                                        Align(
                                          alignment: const Alignment(0, .83),
                                          child: Text(
                                            item.name,
                                            style: const TextStyle(
                                              fontFamily: 'PhotoHeading',
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 22),
                  ],
                  for (final message in [..._messages, ?_pending]) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 300),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xfff4dad5),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (message.preview != null)
                              Image.memory(message.preview!, height: 110),
                            if (message.photo != null &&
                                message.preview == null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.asset(
                                    message.photo!,
                                    height: 110,
                                  ),
                                ),
                              ),
                            Text(
                              message.text,
                              style: const TextStyle(color: ink, height: 1.6),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _answer(message),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Column(
                children: [
                  if (_progress != null && _pending == null)
                    Text(_progress!, style: const TextStyle(color: rose)),
                  if (_error != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 100),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          _error!,
                          style: const TextStyle(color: rose, fontSize: 13),
                        ),
                      ),
                    ),
                  if (_needsChat || _needsImage)
                    TextButton(
                      onPressed: () async {
                        if (_needsChat) {
                          await showSceneSettings(context);
                          if (mounted) await _refreshAi();
                        } else {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const ServiceConfigPage(voice: false),
                            ),
                          );
                        }
                        if (mounted) {
                          setState(() {
                            _error = null;
                            _needsChat = _needsImage = false;
                          });
                        }
                      },
                      child: Text(_needsChat ? '配置视觉 AI' : '配置生图 API'),
                    ),
                  if (_dictation != null)
                    Material(
                      color: const Color(0xffffe8ed),
                      borderRadius: BorderRadius.circular(18),
                      child: Row(
                        children: [
                          Expanded(child: Text(_dictation!)),
                          TextButton(
                            onPressed: () => setState(() {
                              _text.text += _dictation!;
                              _dictation = null;
                            }),
                            child: const Text('确定'),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _dictation = null),
                            child: const Text('取消'),
                          ),
                        ],
                      ),
                    ),
                  if (!_busy && MediaQuery.viewInsetsOf(context).bottom == 0)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final option in [
                            ('换背景', '把背景换成海边，保留人物的姿势。'),
                            ('调光线', '把光线调成落日时的暖色侧光。'),
                            ('加胶片感', '添加细腻的胶片颗粒和柔和的高光。'),
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: ActionChip(
                                backgroundColor: const Color(0xfffffaf7),
                                shape: const StadiumBorder(),
                                side: const BorderSide(
                                  color: Color(0xffe8cdc7),
                                ),
                                label: Text(
                                  option.$1,
                                  style: const TextStyle(
                                    color: rose,
                                    fontSize: 12,
                                  ),
                                ),
                                onPressed: () => _draft(_text.text + option.$2),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  StudioSurface(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              if (_photo != null || _picked != null)
                                GestureDetector(
                                  onTap: _busy
                                      ? null
                                      : () => setState(() {
                                          _picked = null;
                                          _photo = null;
                                        }),
                                  child: Tooltip(
                                    message: '移除图片',
                                    child: Stack(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: _picked != null
                                                ? Image.memory(
                                                    _picked!,
                                                    width: 42,
                                                    height: 52,
                                                    fit: BoxFit.cover,
                                                  )
                                                : Image.asset(
                                                    _photo!,
                                                    width: 42,
                                                    height: 52,
                                                    fit: BoxFit.cover,
                                                  ),
                                          ),
                                        ),
                                        const Positioned(
                                          right: 4,
                                          child: CircleAvatar(
                                            radius: 9,
                                            backgroundColor: rose,
                                            child: Icon(
                                              Icons.close,
                                              size: 12,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: TextField(
                                  controller: _text,
                                  readOnly: _busy,
                                  focusNode: _focus,
                                  minLines: 1,
                                  maxLines: 3,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: ink,
                                  ),
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _send(),
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    filled: false,
                                    contentPadding: EdgeInsets.all(6),
                                    hintText: '描述你想要的画面…',
                                    hintStyle: TextStyle(
                                      color: Color(0xff9a7770),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              IconButton(
                                tooltip: '添加图片',
                                onPressed: _busy ? null : _choose,
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  color: rose,
                                ),
                              ),
                              if (!kIsWeb &&
                                  defaultTargetPlatform ==
                                      TargetPlatform.android)
                                IconButton(
                                  tooltip: '离线中文听写',
                                  onPressed:
                                      !_aiReady || _busy || _dictation != null
                                      ? null
                                      : _dictate,
                                  icon: Icon(
                                    Icons.mic_none,
                                    color: _aiReady ? rose : Colors.grey,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  _photo == null && _picked == null
                                      ? '发送给 AI · 确认后生图'
                                      : '发送文字和图片缩略图给 AI',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xff87635e),
                                  ),
                                ),
                              ),
                              IconButton.filled(
                                tooltip: '发送',
                                style: IconButton.styleFrom(
                                  backgroundColor: rose,
                                ),
                                onPressed: _busy ? null : _send,
                                icon: const Icon(
                                  Icons.arrow_upward_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
