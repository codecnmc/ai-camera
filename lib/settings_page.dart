import 'app_icon.dart';
import 'update_tile.dart';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'lut_picker.dart';
import 'creation_service.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'pose_library.dart';
import 'scene_coach.dart';
import 'voice_settings_page.dart';
import 'decorative_ui.dart';
import 'development_service.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(19, 24, 19, 28),
    children: [
      const DecorativeHeading(title: '拍摄设置', subtitle: '让相机更懂你的习惯'),
      const SizedBox(height: 34),
      const StudioSection('智能服务'),
      const SizedBox(height: 14),
      StudioSurface(
        child: Column(
          children: [
            _service(
              'lens',
              '视觉 AI',
              '相机指导与创作对话共用此模型',
              () => showSceneSettings(context),
            ),
            const Divider(
              indent: 84,
              endIndent: 18,
              height: 1,
              color: Color(0xffefddd7),
            ),
            _service(
              'paint',
              '生图 API',
              '确认提示词后生成图片',
              () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const ServiceConfigPage(voice: false),
                ),
              ),
            ),
            const Divider(
              indent: 84,
              endIndent: 18,
              height: 1,
              color: Color(0xffefddd7),
            ),
            _service(
              'voice',
              '语音服务',
              '设置语音识别和朗读方式',
              () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const VoiceSettingsPage(),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 30),
      StudioSurface(
        child: _service(
          'lut',
          'LUT 色彩库',
          '预览色调 · 导入与管理',
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const LutLibraryPage()),
          ),
        ),
      ),
      const SizedBox(height: 24),
      const StudioSection('隐私与数据'),
      const SizedBox(height: 14),
      StudioSurface(
        child: Column(
          children: [
            _info(
              Icons.visibility_outlined,
              '取景画面何时发送？',
              '使用视觉 AI 分析场景时，只有在你确认后才会发送画面。手动拍照无需发送。',
            ),
            const Divider(
              indent: 54,
              endIndent: 18,
              height: 1,
              color: Color(0xffefddd7),
            ),
            _info(
              Icons.lock_outline_rounded,
              '密钥存在哪里？',
              '服务密钥保存在当前设备的安全存储中。请勿在公共设备上保存个人密钥。',
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      const StudioSurface(child: UpdateTile()),
    ],
  );
  Widget _info(IconData icon, String title, String body) => ExpansionTile(
    shape: const Border(),
    collapsedShape: const Border(),
    leading: Icon(icon, size: 20, color: const Color(0xffa05c58)),
    title: Text(
      title,
      style: const TextStyle(fontSize: 14, color: Color(0xff62403d)),
    ),
    childrenPadding: const EdgeInsets.fromLTRB(54, 0, 20, 18),
    children: [
      Text(
        body,
        style: const TextStyle(
          fontSize: 13,
          height: 1.65,
          color: Color(0xff815e59),
        ),
      ),
    ],
  );
  Widget _service(String art, String title, String detail, VoidCallback open) =>
      InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Row(
            children: [
              art == 'lut'
                  ? const LutIcon(size: 52)
                  : SizedBox.square(dimension: 52, child: StudioArt(art)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'PhotoHeading',
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xff633937),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xff85655e),
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: Color(0xffb28277),
              ),
            ],
          ),
        ),
      );
}

class ServiceConfigPage extends StatefulWidget {
  const ServiceConfigPage({super.key, required this.voice, this.service});
  final CreationService? service;
  final bool voice;
  @override
  State<ServiceConfigPage> createState() => _ServiceConfigPageState();
}

class _ServiceConfigPageState extends State<ServiceConfigPage> {
  final _endpoint = TextEditingController();
  final _model = TextEditingController();
  final _token = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _storage = const FlutterSecureStorage();
  bool _external = false, _hidden = true, _busy = true;
  String _speech = '系统识别';
  String _reply = '系统朗读';
  String get _key => widget.voice ? 'smartphoto.voice.v1' : imageSettingsKey;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (!mounted) return;
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _endpoint.text = data['endpoint'] as String? ?? '';
        _model.text = data['model'] as String? ?? '';
        _token.text = data['token'] as String? ?? '';
        _external = data['external'] == true;
        _speech = data['speech'] as String? ?? '系统识别';
        _reply = data['reply'] as String? ?? '系统朗读';
      }
    } catch (_) {
      if (mounted) _notice('读取配置失败，请重试');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'endpoint': _endpoint.text.trim(),
          'model': _model.text.trim(),
          'token': _token.text.trim(),
          'external': _external,
          'speech': _speech,
          'reply': _reply,
        }),
      );
      if (mounted) _notice('配置已保存');
    } catch (_) {
      if (mounted) _notice('保存失败，请重试');
    }
    if (mounted) setState(() => _busy = false);
  }

  bool _testing = false;
  String? _testError;
  Uint8List? _testImage;
  void _clearTest() {
    if (_testImage == null && _testError == null) return;
    setState(() {
      _testError = null;
      _testImage = null;
    });
  }

  Future<void> _testGeneration() async {
    if (_busy || !_form.currentState!.validate()) return;
    _clearTest();
    setState(() {
      _testing = true;
      _busy = true;
    });
    try {
      final bytes = await (widget.service ?? CreationService()).generate((
        endpoint: Uri.parse(_endpoint.text.trim()),
        model: _model.text.trim(),
        token: _token.text.trim(),
      ), '一朵粉色樱花，纯白背景，无文字');
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 120);
      try {
        final frame = await codec.getNextFrame();
        frame.image.dispose();
      } finally {
        codec.dispose();
      }
      _testImage = bytes;
    } on AiFailure catch (error) {
      _testError = error.message;
    } catch (_) {
      _testError = '测试图解码失败，返回的内容无法作为图片打开';
    } finally {
      if (mounted) {
        setState(() {
          _testing = false;
          _busy = false;
        });
      }
    }
  }

  bool get _needsApi => !widget.voice || _external;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: photoPaper,
    appBar: AppBar(
      title: Text(widget.voice ? '语音服务配置' : '生图 API 配置'),
      backgroundColor: photoPaper,
    ),
    body: BlossomBackdrop(
      child: Form(
        key: _form,
        onChanged: _clearTest,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.voice) ...[
              DropdownButtonFormField<String>(
                initialValue: _speech,
                decoration: const InputDecoration(labelText: '语音识别'),
                items: const [
                  DropdownMenuItem(value: '系统识别', child: Text('系统识别')),
                  DropdownMenuItem(value: '外部服务', child: Text('外部服务')),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _speech = value!;
                        _external = value == '外部服务' || _reply == '外部服务';
                      }),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _reply,
                decoration: const InputDecoration(labelText: '语音回复'),
                items: const [
                  DropdownMenuItem(value: '系统朗读', child: Text('系统朗读')),
                  DropdownMenuItem(value: '外部服务', child: Text('外部服务')),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _reply = value!;
                        _external = value == '外部服务' || _speech == '外部服务';
                      }),
              ),
              const SizedBox(height: 18),
            ],
            if (developmentServiceEnabled && !widget.voice)
              const Text('未配置时使用本机开发服务。'),
            if (_needsApi) ...[
              TextFormField(
                controller: _endpoint,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '服务域名或完整接口地址'),
                validator: (value) {
                  final uri = Uri.tryParse(value?.trim() ?? '');
                  return uri == null ||
                          uri.scheme != 'https' ||
                          uri.host.isEmpty ||
                          uri.userInfo.isNotEmpty ||
                          uri.hasQuery ||
                          uri.hasFragment
                      ? '请输入有效的 HTTPS 接口地址'
                      : null;
                },
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _model,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '模型名称'),
                validator: (value) => value!.trim().isEmpty ? '请输入模型名称' : null,
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _token,
                enabled: !_busy,
                obscureText: _hidden,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: AppIcon(
                      _hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) =>
                    value!.trim().isEmpty ? '请输入 API Key' : null,
              ),
            ],
            const SizedBox(height: 24),
            if (!widget.voice) ...[
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _endpoint,
                builder: (_, value, _) {
                  final uri = Uri.tryParse(value.text.trim());
                  if (uri == null ||
                      uri.scheme != 'https' ||
                      uri.host.isEmpty ||
                      uri.hasQuery ||
                      uri.hasFragment ||
                      uri.userInfo.isNotEmpty) {
                    return const SizedBox.shrink();
                  }
                  try {
                    final generate = imageEndpoint(uri, edit: false);
                    final edit = imageEndpoint(uri, edit: true);
                    return SelectableText(
                      generate == edit
                          ? 'Responses · $generate'
                          : '文生图 · $generate\n参考图 · $edit',
                      style: const TextStyle(fontSize: 12, color: photoRose),
                    );
                  } on AiFailure catch (error) {
                    return Text(error.message);
                  }
                },
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _busy ? null : _testGeneration,
                icon: _testing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.image_outlined),
                label: Text(_testing ? '正在生成测试图…' : '测试生图 API'),
              ),
              const Text(
                '使用当前填写的配置生成 1 张樱花测试图，可能消耗额度。',
                style: TextStyle(fontSize: 12, color: photoRose),
              ),
              if (_testError != null)
                Text(_testError!, style: const TextStyle(color: photoRose)),
              if (_testImage != null)
                ListTile(
                  leading: Image.memory(
                    _testImage!,
                    cacheWidth: 120,
                    width: 52,
                  ),
                  title: const Text('测试成功，已收到图片'),
                ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy && !_testing ? '处理中…' : '保存配置'),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  void dispose() {
    _endpoint.dispose();
    _model.dispose();
    _token.dispose();
    super.dispose();
  }
}
