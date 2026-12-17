import 'package:flutter/foundation.dart';
import 'app_icon.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'pose_library.dart';
import 'decorative_ui.dart';
import 'system_tts.dart';
import 'development_service.dart';
import 'system_asr.dart';

class _VoiceFields {
  final address = TextEditingController();
  final model = TextEditingController();
  final token = TextEditingController();
  final voice = TextEditingController();
  bool external = false;
  bool hidden = true;

  void load(Map<String, dynamic> data) {
    external = data['external'] == true;
    address.text = data['endpoint'] as String? ?? '';
    model.text = data['model'] as String? ?? '';
    token.text = data['token'] as String? ?? '';
    voice.text = data['voice'] as String? ?? '';
  }

  Map<String, dynamic> toJson() => {
    'external': external,
    'endpoint': address.text.trim(),
    'model': model.text.trim(),
    'token': token.text.trim(),
    'voice': voice.text.trim(),
  };
  void dispose() {
    address.dispose();
    model.dispose();
    token.dispose();
    voice.dispose();
  }
}

class VoiceSettingsPage extends StatefulWidget {
  const VoiceSettingsPage({super.key});
  @override
  State<VoiceSettingsPage> createState() => _VoiceSettingsPageState();
}

class _VoiceSettingsPageState extends State<VoiceSettingsPage> {
  static const _key = 'smartphoto.voice.v2';
  final _storage = const FlutterSecureStorage();
  final _asr = _VoiceFields();
  final _tts = _VoiceFields();
  final _form = GlobalKey<FormState>();
  bool _busy = true;
  String? _error;
  bool _legacy = false;
  bool _loadFailed = false;
  final _systemTts = SystemTts();
  final _systemAsr = SystemAsr();
  bool _recognizing = false;
  bool _asrAvailable = false;
  bool _asrOffline = false;
  String _asrStatus = '正在检查系统语音识别…';

  Future<void> _checkAsr() async {
    try {
      final capability = await _systemAsr.capabilities();
      if (!mounted) return;
      setState(() {
        _asrAvailable = capability.available;
        _asrOffline = capability.offline;
        _asrStatus = capability.offline
            ? '系统提供离线识别，可测试中文支持。'
            : capability.available
            ? '系统未报告离线识别能力。'
            : '系统识别暂不可用。';
      });
    } catch (_) {
      if (mounted) setState(() => _asrStatus = '当前平台尚未接入系统识别检测。');
    }
  }

  bool _local = false;
  bool _finishing = false;
  bool _ready = false;
  String _transcript = '';
  String? _localError;

  Future<void> _finishSpeech() async {
    if (!_recognizing || !_ready || _finishing) return;
    setState(() => _finishing = true);
    try {
      // endSpeech 排空已采集的语音并返回结果，stop 仅在退出页面时取消任务。
      await _systemAsr.endSpeech();
    } catch (_) {
      if (mounted && _recognizing) setState(() => _finishing = false);
    }
  }

  Future<void> _testAsr({bool offline = true, bool local = false}) async {
    if (_recognizing || _testingTts) return;
    setState(() {
      _recognizing = true;
      _local = local;
      _ready = _finishing = false;
      if (local) {
        _transcript = '';
        _localError = null;
      } else {
        _asrStatus = '正在听，请说话…';
      }
    });
    try {
      await _systemTts.stop().catchError((_) {});
      if (!mounted) return;
      if (!local) setState(() => _ready = true);
      final text = local
          ? await _systemAsr.listenLocal(
              onReady: () {
                if (mounted) setState(() => _ready = true);
              },
              onPartial: (partial) {
                if (mounted && _local && _recognizing) {
                  setState(() => _transcript = partial);
                }
              },
            )
          : await _systemAsr.listen(offline: offline);
      if (!mounted) return;
      if (text.trim().isEmpty) {
        throw PlatformException(code: 'empty', message: '没有听清，请再说一次');
      }
      setState(() {
        if (local) {
          _transcript = text.trim();
        } else {
          _asrStatus = '识别结果：$text';
        }
      });
    } catch (error) {
      final message = error is PlatformException
          ? error.message ?? '识别失败，请重试'
          : '识别超时或服务不可用，请重试';
      if (mounted) {
        setState(() {
          if (local) {
            _localError = message;
          } else {
            _asrStatus = message;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  bool _testingTts = false;
  String? _ttsStatus;

  Future<void> _testSystemTts() async {
    setState(() {
      _testingTts = true;
      _ttsStatus = '正在测试离线中文朗读…';
    });
    try {
      await _systemTts.test();
      if (mounted) setState(() => _ttsStatus = '系统中文朗读已完成。');
    } catch (_) {
      if (mounted) {
        setState(() => _ttsStatus = '系统离线中文朗读不可用，请在系统语音设置检查引擎和中文语音包，然后重试。');
      }
    } finally {
      if (mounted) setState(() => _testingTts = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    _checkAsr();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
      _loadFailed = false;
    });
    try {
      final raw = await _storage.read(key: _key);
      if (!mounted) return;
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _asr.load(data['asr'] as Map<String, dynamic>);
        _tts.load(data['tts'] as Map<String, dynamic>);
      } else {
        final old = await _storage.read(key: 'smartphoto.voice.v1');
        if (!mounted) return;
        if (old != null) {
          final data = jsonDecode(old) as Map<String, dynamic>;
          // 旧版共用配置分别复制为草稿，之后只读各自独立的值。
          _asr.load({...data, 'external': data['speech'] == '外部服务'});
          _tts.load({...data, 'external': data['reply'] == '外部服务'});
          _legacy = true;
        }
      }
    } catch (_) {
      _error = '读取配置失败，请重试，已有配置不会被覆盖';
      _loadFailed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // 同次写入两项配置，避免其中一项成功而另一项写入失败。
      await _storage.write(
        key: _key,
        value: jsonEncode({'asr': _asr.toJson(), 'tts': _tts.toJson()}),
      );
      if (mounted) {
        setState(() => _legacy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('识别与回复配置已分别保存')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败，请重试');
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _offlineCard() {
    final active = _local && _recognizing;
    final hasText = _transcript.isNotEmpty;
    final state = active
        ? (_finishing
              ? '正在识别…'
              : _ready
              ? '可以说话了'
              : '正在准备…')
        : _localError != null
        ? '请重试'
        : hasText
        ? '识别结果'
        : '标准版 · 本机处理';
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff44343c), Color(0xff221f25)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox.square(dimension: 54, child: StudioArt('voice')),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '内置离线识别',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        state,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xffecc5cb),
                        ),
                      ),
                    ],
                  ),
                ),
                if (active)
                  const Icon(
                    Icons.graphic_eq_rounded,
                    color: Color(0xffffc9d6),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, color: Colors.white12),
            ),
            Semantics(
              liveRegion: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    hasText
                        ? _transcript
                        : active
                        ? '请说话，停顿后自动识别'
                        : '试着说「切换到风景模式」',
                    key: const ValueKey('local-transcript'),
                    style: TextStyle(
                      fontSize: hasText ? 21 : 15,
                      height: 1.45,
                      color: hasText ? Colors.white : Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
            if (_localError != null)
              Text(
                hasText ? '以上为中间结果。$_localError' : _localError!,
                style: const TextStyle(color: Color(0xffffc9d6)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xffffccd6),
                foregroundColor: const Color(0xff4d2633),
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: active
                  ? (_finishing || !_ready ? null : _finishSpeech)
                  : _recognizing || _testingTts
                  ? null
                  : () => _testAsr(local: true),
              icon: Icon(active ? Icons.check_rounded : Icons.mic_none_rounded),
              label: Text(
                active
                    ? (_finishing ? '识别中…' : '说完了')
                    : hasText || _localError != null
                    ? '再试一次'
                    : '开始测试',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(_VoiceFields fields, {required bool reply}) {
    return StudioSurface(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  reply
                      ? Icons.volume_up_outlined
                      : Icons.settings_voice_outlined,
                  color: const Color(0xff96535e),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    reply ? '语音朗读' : '其他识别服务',
                    style: const TextStyle(
                      fontSize: 17,
                      color: Color(0xff633937),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<bool>(
                    value: fields.external,
                    style: const TextStyle(
                      fontFamily: 'PreviewChinese',
                      fontSize: 13,
                      color: Color(0xff945461),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: false,
                        child: Text(reply ? '系统朗读' : '系统识别'),
                      ),
                      const DropdownMenuItem(
                        value: true,
                        child: Text('外部 API'),
                      ),
                    ],
                    onChanged: _recognizing || _testingTts
                        ? null
                        : (v) => setState(() => fields.external = v!),
                  ),
                ),
              ],
            ),
            if (fields.external)
              const Text(
                '外部服务配置仅保存到本机，当前版本暂未接入调用。',
                style: TextStyle(fontSize: 12, color: Color(0xff725a65)),
              ),
            if (!reply && !fields.external)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Text('系统识别测试', style: TextStyle(fontSize: 14)),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _asrStatus,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xff725a65),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_recognizing && !_local)
                    FilledButton(
                      onPressed: _finishing || !_ready ? null : _finishSpeech,
                      child: const Text('说完了'),
                    ),
                  OutlinedButton(
                    onPressed: _testingTts || _recognizing || !_asrOffline
                        ? null
                        : () => _testAsr(offline: true),
                    child: const Text('测试系统离线识别'),
                  ),
                  if (_asrAvailable) ...[
                    const Text(
                      '联网测试可能将语音发送给系统服务商。',
                      style: TextStyle(fontSize: 12, color: Color(0xff725a65)),
                    ),
                    OutlinedButton(
                      onPressed: _recognizing || _testingTts
                          ? null
                          : () => _testAsr(offline: false),
                      child: const Text('测试系统识别（可能联网）'),
                    ),
                  ],
                  TextButton(
                    onPressed: _recognizing ? null : _checkAsr,
                    child: const Text('重新检查识别能力'),
                  ),
                ],
              ),
            if (reply && !fields.external) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _testingTts || _recognizing ? null : _testSystemTts,
                child: Text(_testingTts ? '正在朗读…' : '测试系统中文朗读'),
              ),
              if (_ttsStatus != null) Text(_ttsStatus!),
            ],
            if (reply && fields.external && developmentServiceEnabled) ...[
              const SizedBox(height: 16),
              const Text('开发模式使用本机服务 /v1/audio/speech，手机无需填写密钥。'),
            ],
            if (fields.external && !(reply && developmentServiceEnabled)) ...[
              const SizedBox(height: 22),
              TextFormField(
                key: ValueKey(reply ? 'tts-endpoint' : 'asr-endpoint'),
                controller: fields.address,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: '接口完整地址'),
                validator: (value) {
                  final uri = Uri.tryParse(value?.trim() ?? '');
                  return uri == null ||
                          uri.scheme != 'https' ||
                          uri.host.isEmpty ||
                          uri.userInfo.isNotEmpty ||
                          uri.hasFragment
                      ? '请输入有效的 HTTPS 接口地址'
                      : null;
                },
              ),
              const SizedBox(height: 22),
              TextFormField(
                controller: fields.model,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: reply ? '语音合成模型' : '语音识别模型',
                ),
                validator: (value) => value!.trim().isEmpty ? '请输入模型名称' : null,
              ),
              const SizedBox(height: 22),
              TextFormField(
                controller: fields.token,
                enabled: !_busy,
                obscureText: fields.hidden,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  suffixIcon: IconButton(
                    tooltip: fields.hidden ? '显示密钥' : '隐藏密钥',
                    onPressed: () =>
                        setState(() => fields.hidden = !fields.hidden),
                    icon: AppIcon(
                      fields.hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) =>
                    value!.trim().isEmpty ? '请输入 API Key' : null,
              ),
              if (reply) ...[
                const SizedBox(height: 22),
                TextFormField(
                  controller: fields.voice,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: '音色 ID（选填）',
                    helperText: '填写服务商支持的音色；留空使用服务默认值。',
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: photoPaper,
    appBar: AppBar(title: const Text('语音服务配置')),
    body: BlossomBackdrop(
      child: _busy
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_legacy)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 20),
                        child: Text('已将旧版共用配置复制到两组，请分别核对地址和模型后保存。'),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android) ...[
                      _offlineCard(),
                      const SizedBox(height: 18),
                    ],
                    _section(_tts, reply: true),
                    const SizedBox(height: 14),
                    _section(_asr, reply: false),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _loadFailed || _recognizing || _testingTts
                          ? null
                          : _save,
                      child: const Text('保存语音配置'),
                    ),
                    if (_error != null)
                      TextButton(onPressed: _load, child: const Text('重新读取配置')),
                  ],
                ),
              ),
            ),
    ),
  );
  @override
  void dispose() {
    _systemAsr.stop().catchError((_) {});
    _systemTts.stop().catchError((_) {});
    _asr.dispose();
    _tts.dispose();
    super.dispose();
  }
}
