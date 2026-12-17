import 'dart:convert';

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as image;

import 'camera_assistant.dart';
import 'creation_service.dart';
import 'development_service.dart';
import 'decorative_ui.dart';
import 'vision_connection_test.dart';

const _storage = FlutterSecureStorage();
const _settingsKey = 'smartphoto.scene-ai.v1';

typedef SceneSettings = ({Uri endpoint, String model, String token});

Uri? sceneChatEndpoint(String address) {
  final text = address.trim();
  if (RegExp(r'\s|\\').hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return uri;
}

SceneSettings? _settings(String address, String model, String token) {
  final uri = sceneChatEndpoint(address);
  if (uri == null || model.trim().isEmpty || token.trim().isEmpty) return null;
  return (endpoint: uri, model: model.trim(), token: token.trim());
}

Future<SceneSettings?> readSceneSettings() async {
  String? raw;
  try {
    raw = await _storage.read(key: _settingsKey);
  } on MissingPluginException {
    // 调试包可独立使用本机代理；正式包不能跳过凭据存储。
    if (!developmentServiceEnabled) rethrow;
  }
  if (raw == null && developmentServiceEnabled) {
    return (
      endpoint: Uri.parse('$developmentServiceUrl/v1/chat/completions'),
      model: 'development',
      token: '',
    );
  }
  if (raw == null) return null;
  final value = jsonDecode(raw) as Map<String, dynamic>;
  return _settings(
    value['endpoint'] as String,
    value['model'] as String,
    value['token'] as String,
  );
}

Future<bool> hasVoiceAi() async {
  try {
    final settings = await readSceneSettings();
    return settings != null && settings.token.isNotEmpty;
  } catch (_) {
    return false;
  }
}

Future<SceneSettings?> showSceneSettings(BuildContext context) async {
  final previous = await readSceneSettings();
  if (!context.mounted) return null;
  return Navigator.push<SceneSettings>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          _SceneSettingsPage(previous?.token.isEmpty == true ? null : previous),
    ),
  );
}

class _SceneSettingsPage extends StatefulWidget {
  const _SceneSettingsPage(this.previous);
  final SceneSettings? previous;

  @override
  State<_SceneSettingsPage> createState() => _SceneSettingsPageState();
}

class _SceneSettingsPageState extends State<_SceneSettingsPage> {
  late final _endpoint = TextEditingController(
    text: widget.previous?.endpoint.toString() ?? '',
  );
  late final _model = TextEditingController(text: widget.previous?.model ?? '');
  late final _token = TextEditingController(text: widget.previous?.token ?? '');
  bool _loadingModels = false;
  bool _saving = false;
  final _modelsUrl = TextEditingController();

  String? _lastOrigin;
  @override
  void initState() {
    super.initState();
    _lastOrigin = sceneChatEndpoint(_endpoint.text)?.origin;
  }

  void _addressChanged(String address) {
    final origin = sceneChatEndpoint(address)?.origin;
    // 跨服务商时清空当前草稿的密钥，防止测试请求把旧密钥发送到新地址。
    if (origin != null && _lastOrigin != null && origin != _lastOrigin) {
      _token.clear();
      _model.clear();
    }
    if (origin != null) _lastOrigin = origin;
    _edited(address);
  }

  Future<void> _chooseModel() async {
    if (_loadingModels) return;
    final endpoint = sceneChatEndpoint(_modelsUrl.text);
    if (endpoint == null ||
        endpoint.origin != sceneChatEndpoint(_endpoint.text)?.origin) {
      setState(() => _error = '请填写同一服务的模型列表完整地址，或手动填写模型名');
      return;
    }
    final token = _token.text.trim();
    if (token.isEmpty) {
      setState(() => _error = '请先填写服务地址和 API Key');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loadingModels = true;
      _error = null;
    });
    try {
      final models = await CreationService().listModels(endpoint, token);
      if (!mounted) return;
      final choice = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (context) {
          var query = '';
          return StatefulBuilder(
            builder: (context, update) {
              final matches = models
                  .where((id) => id.toLowerCase().contains(query))
                  .toList();
              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    18,
                    18,
                    MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * .62,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '选择模型',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          decoration: const InputDecoration(
                            hintText: '搜索模型名称',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (value) =>
                              update(() => query = value.trim().toLowerCase()),
                        ),
                        if (matches.isEmpty)
                          const ListTile(title: Text('没有匹配项，可返回手动填写')),
                        Expanded(
                          child: ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) => ListTile(
                              title: Text(matches[index]),
                              onTap: () =>
                                  Navigator.pop(context, matches[index]),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
      if (mounted && choice != null) {
        _model.text = choice;
        _edited(choice);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AiFailure ? error.message : '读取失败，可手动填写模型名称',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  bool _testing = false;
  int _revision = 0;

  void _edited(String _) => setState(() {
    _revision++;
    _error = null;
  });

  SceneSettings? _validate() {
    final config = _settings(_endpoint.text, _model.text, _token.text);
    if (config == null) {
      setState(() => _error = '请填写 HTTPS 服务地址、模型名称和 API Key');
    }
    return config;
  }

  String? _error;

  Future<void> _save({bool clear = false}) async {
    final config = clear ? null : _validate();
    if (!clear && config == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (config == null) {
        await _storage.delete(key: _settingsKey);
      } else {
        await _storage.write(
          key: _settingsKey,
          value: jsonEncode({
            'endpoint': config.endpoint.toString(),
            'model': config.model,
            'token': config.token,
          }),
        );
      }
      if (mounted) Navigator.pop(context, config);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '无法修改设备上的 AI 设置';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _testing || _loadingModels;
    final endpoint = sceneChatEndpoint(_endpoint.text);
    return Scaffold(
      appBar: AppBar(
        title: const Text('视觉 AI'),
        actions: [
          TextButton(onPressed: busy ? null : _save, child: const Text('保存')),
        ],
      ),
      body: BlossomBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            const StudioSection('模型配置'),
            const SizedBox(height: 16),
            StudioSurface(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                child: Column(
                  children: [
                    TextField(
                      controller: _endpoint,
                      readOnly: busy,
                      onChanged: _addressChanged,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: '完整请求地址（原样发送）',
                      ),
                    ),
                    if (endpoint != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            usesChat(endpoint)
                                ? 'Chat Completions · 旧版兼容'
                                : 'Responses · 支持图片输入',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xff85655e),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _model,
                      readOnly: busy,
                      onChanged: _edited,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: '模型名',
                        hintText: '选择或填写支持图片的模型',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _token,
                      readOnly: busy,
                      onChanged: _edited,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'API Key'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _modelsUrl,
                      readOnly: busy,
                      decoration: const InputDecoration(
                        labelText: '模型列表完整地址（选填）',
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: busy ? null : _chooseModel,
                        icon: const Icon(Icons.list_alt_rounded, size: 18),
                        label: Text(_loadingModels ? '正在读取…' : '读取模型列表'),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            // 任一字段变化后，旧测试结果不再代表当前配置。
            VisionConnectionTest(
              key: ValueKey(_revision),
              validate: _validate,
              saving: _saving || _loadingModels,
              onTesting: (value) => setState(() => _testing = value),
            ),
            const SizedBox(height: 16),
            const Text(
              '创作时发送对话和所选图片缩略图。相机中可选择是否附加取景缩略图。',
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: Color(0xFF725A65),
              ),
            ),
            if (widget.previous != null)
              TextButton(
                onPressed: busy ? null : () => _save(clear: true),
                child: const Text('移除配置'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _modelsUrl.dispose();
    _endpoint.dispose();
    _model.dispose();
    _token.dispose();
    super.dispose();
  }
}

Future<CameraAdvice> requestSceneAdvice(
  SceneSettings config,
  Uint8List? jpeg, {
  required Map<String, dynamic> state,
  required String question,
  String? previous,
  Uint8List? reference,
}) async {
  final questionText = jsonEncode({
    '问题': question,
    '相机': state,
    if (previous != null) '上一轮建议': previous,
  });
  try {
    final text = await CreationService().requestReply(
      config,
      questionText,
      jpeg,
      reference: reference,
      instructions: reference != null && jpeg != null
          ? '$cameraSystemPrompt\n第一张是当前取景，第二张是目标参考。按差异给出一句具体指导，风景只指导构图和机位，人像可指导动作，pose 必须为 null。'
          : reference != null
          ? '$cameraSystemPrompt\n只有一张目标样图，未提供当前取景。根据参考图和提问指导复现机位、动作和用光，pose 必须为 null。'
          : jpeg == null
          ? '$cameraSystemPrompt\n本次仅有文字和参数，请根据对话提供建议，不要假设看到了画面。'
          : cameraSystemPrompt,
    );
    return CameraAdvice.decode(text, state);
  } on AiFailure catch (error) {
    throw FormatException(error.message);
  }
}

typedef ScenePixels = ({
  Uint8List bytes,
  int width,
  int height,
  int stride,
  int rotation,
  bool bgra,
});

Uint8List encodeScenePreview(
  ({ScenePixels frame, double ratio, bool mirror}) sample,
) => _encodePreview(
  sample.frame,
  640,
  ratio: sample.ratio,
  mirror: sample.mirror,
);

Uint8List _encodePreview(
  ScenePixels frame,
  int longestEdge, {
  double? ratio,
  bool mirror = false,
}) {
  final step = math.max(
    1,
    (math.max(frame.width, frame.height) / longestEdge).ceil(),
  );
  final thumbnail = image.Image(
    width: frame.width ~/ step,
    height: frame.height ~/ step,
  );
  int channel(int input) => input.clamp(0, 255);
  for (final pixel in thumbnail) {
    final x = pixel.x * step;
    final y = pixel.y * step;
    if (frame.bgra) {
      final offset = y * frame.stride + x * 4;
      pixel.setRgb(
        frame.bytes[offset + 2],
        frame.bytes[offset + 1],
        frame.bytes[offset],
      );
    } else {
      final offset =
          frame.width * frame.height + (y ~/ 2) * frame.width + (x & ~1);
      final yy = math.max(0, frame.bytes[y * frame.width + x] - 16) * 298;
      final v = frame.bytes[offset] - 128;
      final u = frame.bytes[offset + 1] - 128;
      pixel.setRgb(
        channel((yy + 409 * v + 128) >> 8),
        channel((yy - 100 * u - 208 * v + 128) >> 8),
        channel((yy + 516 * u + 128) >> 8),
      );
    }
  }
  var visible = frame.rotation == 0
      ? thumbnail
      : image.copyRotate(thumbnail, angle: frame.rotation);
  // 仅发送取景框内的区域，避免宽画幅时把预览之外的内容提交给模型。
  if (ratio != null) {
    final w = math.min(visible.width, (visible.height * ratio).round());
    final h = math.min(visible.height, (visible.width / ratio).round());
    visible = image.copyCrop(
      visible,
      x: (visible.width - w) ~/ 2,
      y: (visible.height - h) ~/ 2,
      width: w,
      height: h,
    );
  }
  if (mirror) visible = image.flipHorizontal(visible);
  return image.encodeJpg(visible, quality: 76);
}

ScenePixels pixelsFromInput(InputImage input, {required bool android}) {
  final meta = input.metadata!;
  return (
    bytes: input.bytes!,
    width: meta.size.width.toInt(),
    height: meta.size.height.toInt(),
    stride: meta.bytesPerRow,
    rotation: android ? meta.rotation.rawValue : 0,
    bgra: !android,
  );
}
