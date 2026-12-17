import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;

import 'creation_service.dart';
import 'decorative_ui.dart';
import 'scene_coach.dart';

class VisionConnectionTest extends StatefulWidget {
  const VisionConnectionTest({
    super.key,
    required this.validate,
    required this.onTesting,
    required this.saving,
    this.service,
  });
  final SceneSettings? Function() validate;
  final ValueChanged<bool> onTesting;
  final bool saving;
  final CreationService? service;

  @override
  State<VisionConnectionTest> createState() => _VisionConnectionTestState();
}

typedef _Result = ({bool ok, String detail, int ms});

class _VisionConnectionTestState extends State<VisionConnectionTest> {
  late final _service = widget.service ?? CreationService();
  _Result? _chat, _vision;
  Uint8List? _sample;
  bool _testing = false;

  // 每次随机生成样图，期望答案只留在本地，防止把纯文本回显误判为识图成功。
  String _makeSample() {
    final random = Random();
    final colors = {
      '红': image.ColorRgb8(235, 20, 20),
      '蓝': image.ColorRgb8(10, 60, 245),
      '绿': image.ColorRgb8(10, 175, 30),
    };
    final color = colors.keys.elementAt(random.nextInt(colors.length));
    final circle = random.nextBool();
    final canvas = image.Image(width: 256, height: 256);
    image.fill(canvas, color: image.ColorRgb8(255, 255, 255));
    if (circle) {
      image.fillCircle(
        canvas,
        x: 128,
        y: 128,
        radius: 88,
        color: colors[color]!,
      );
    } else {
      image.fillRect(
        canvas,
        x1: 40,
        y1: 40,
        x2: 216,
        y2: 216,
        color: colors[color]!,
      );
    }
    _sample = image.encodeJpg(canvas);
    return '$color色${circle ? '圆形' : '正方形'}';
  }

  Future<_Result> _probe(SceneSettings config, {String? expected}) async {
    final timer = Stopwatch()..start();
    final visual = expected != null;
    final question = visual
        ? '请只用中文回答白底图片中图形的颜色和形状，格式为颜色加形状，不加解释。'
        : '请只回复“收到”两个字。';
    try {
      final reply = await _service.requestReply(
        config,
        question,
        visual ? _sample : null,
      );
      // 对话能正常返回文本即表示可连接。识图还需校验样图内容。
      final answer = reply
          .trim()
          .replaceAll(RegExp(r'[。！\s“”".]'), '')
          .replaceAll('的', '')
          .replaceAll('色', '')
          .replaceAll('正方形', '方形');
      final target = (expected ?? '收到')
          .replaceAll('色', '')
          .replaceAll('正方形', '方形');
      final ok =
          !visual ||
          answer == target ||
          answer == '这是一个$target' ||
          answer == '一个$target';
      return (
        ok: ok,
        detail: ok ? expected ?? '收到' : '回复与预期不符',
        ms: timer.elapsedMilliseconds,
      );
    } on AiFailure catch (error) {
      return (ok: false, detail: error.message, ms: timer.elapsedMilliseconds);
    } catch (_) {
      return (
        ok: false,
        detail: '响应异常，请检查接口格式和模型能力',
        ms: timer.elapsedMilliseconds,
      );
    }
  }

  Future<void> _run() async {
    if (_testing || widget.saving) return;
    final config = widget.validate();
    if (config == null) return;
    FocusScope.of(context).unfocus();
    widget.onTesting(true);
    setState(() {
      _testing = true;
      _chat = _vision = null;
      _sample = null;
    });
    try {
      final chat = await _probe(config);
      if (!mounted) return;
      setState(() => _chat = chat);
      if (!chat.ok) return;
      final expected = _makeSample();
      final result = await _probe(config, expected: expected);
      if (mounted) setState(() => _vision = result);
    } finally {
      if (mounted) {
        setState(() => _testing = false);
        widget.onTesting(false);
      }
    }
  }

  Widget _row(String label, IconData icon, _Result? result, bool running) {
    final state = result == null
        ? (running ? '测试中…' : '未测试')
        : '${result.ok ? '通过' : '未通过'} · ${(result.ms / 1000).toStringAsFixed(1)} 秒';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(label)),
              Text(
                state,
                style: TextStyle(
                  fontSize: 13,
                  color: result == null
                      ? Colors.black54
                      : result.ok
                      ? const Color(0xff297057)
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
          if (result != null && !result.ok)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(result.detail, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StudioSurface(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '连接测试',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          _row(
            '创作对话',
            Icons.chat_bubble_outline,
            _chat,
            _testing && _chat == null,
          ),
          _row(
            '图片识别',
            Icons.image_outlined,
            _vision,
            _testing && _chat?.ok == true,
          ),
          if (_vision?.ok == true)
            Row(
              children: [
                Image.memory(_sample!, width: 36, height: 36),
                const SizedBox(width: 10),
                Text('识别结果：${_vision!.detail}'),
              ],
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '使用当前填写的配置发送测试文字和内置样图，最多两次请求，可能产生费用。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Color(0xff725a65),
              ),
            ),
          ),
          FilledButton(
            onPressed: _testing || widget.saving ? null : _run,
            child: Text(
              _testing
                  ? '测试中…'
                  : _chat == null
                  ? '测试连接'
                  : '重新测试',
            ),
          ),
        ],
      ),
    ),
  );
}
