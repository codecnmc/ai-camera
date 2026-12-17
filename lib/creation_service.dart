import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'development_service.dart';
import 'scene_coach.dart';

// 兼容域名、版本根目录、Images 完整地址及原有 Responses 配置。
Uri imageEndpoint(Uri source, {required bool edit}) {
  var path = source.path.replaceFirst(RegExp(r'/+$'), '');
  if (path.endsWith('/responses')) return source.replace(path: path);
  if (path.endsWith('/chat/completions')) {
    throw const AiFailure('这是对话地址。请填写生图服务域名或 Images 接口地址');
  }
  final suffix = edit ? 'edits' : 'generations';
  if (path.isEmpty) path = '/v1';
  if (path.endsWith('/v1')) path += '/images';
  path = path.replaceFirst(RegExp(r'/images/(generations|edits)$'), '/images');
  if (path.endsWith('/images')) return source.replace(path: '$path/$suffix');
  if (edit) {
    throw const AiFailure('参考图需要 /v1/images/edits 或 /v1/responses，请核对生图地址');
  }
  return source;
}

const imageSettingsKey = 'smartphoto.image.v1';

Future<SceneSettings?> readImageSettings() async {
  final raw = await const FlutterSecureStorage().read(key: imageSettingsKey);
  if (raw == null && developmentServiceEnabled) {
    return (
      endpoint: Uri.parse('$developmentServiceUrl/v1/images/generations'),
      model: 'development',
      token: '',
    );
  }
  if (raw == null) return null;
  final values = jsonDecode(raw) as Map;
  final address = (values['endpoint'] as String? ?? '').trim();
  final model = (values['model'] as String? ?? '').trim();
  final token = (values['token'] as String? ?? '').trim();
  final uri = Uri.tryParse(address);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      token.isEmpty) {
    return null;
  }
  return (endpoint: uri, model: model.isEmpty ? 'auto' : model, token: token);
}

class AiFailure implements Exception {
  const AiFailure(this.message);
  final String message;
}

class CreationTurn {
  CreationTurn(this.text, this.photo, this.reply, this.prompt, {bool? hasDraft})
    : hasDraft = hasDraft ?? prompt.isNotEmpty;
  final bool hasDraft;
  final String text, reply;
  final String? photo;
  String prompt;
  Uint8List? image, preview;
}

bool usesChat(Uri endpoint) => endpoint.path.endsWith('/chat/completions');

class CreationService {
  CreationService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;
  final http.Client Function() _clientFactory;

  Future<List<String>> listModels(Uri uri, String token) async {
    final request = http.Request('GET', uri);
    request.headers['Authorization'] = 'Bearer $token';
    final body = jsonDecode(utf8.decode(await _send(request, image: false)));
    if (body is! Map || body['data'] is! List) {
      throw const AiFailure('服务未提供模型列表，请手动填写模型名');
    }
    final ids =
        (body['data'] as List)
            .whereType<Map>()
            .map((item) => item['id'])
            .whereType<String>()
            .where((id) => id.trim().isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    if (ids.isEmpty) throw const AiFailure('模型列表为空，请检查分组或手动填写模型名');
    return ids;
  }

  Future<String> requestReply(
    SceneSettings config,
    String text,
    Uint8List? sample, {
    Uint8List? reference,
    String? instructions,
    List<CreationTurn> history = const [],
  }) async {
    final chat = usesChat(config.endpoint);
    final images = [
      if (sample != null) sample,
      if (reference != null) reference,
    ];
    Map<String, Object> imagePart(Uint8List bytes) {
      final data = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      return {
        'type': chat ? 'image_url' : 'input_image',
        'image_url': chat ? {'url': data} : data,
      };
    }

    final messages = [
      if (instructions != null && chat)
        {'role': 'system', 'content': instructions},
      for (final turn in history.skip(
        history.length > 8 ? history.length - 8 : 0,
      )) ...[
        {'role': 'user', 'content': turn.text},
        {
          'role': 'assistant',
          'content': jsonEncode({'reply': turn.reply, 'prompt': turn.prompt}),
        },
      ],
      {
        'role': 'user',
        'content': images.isEmpty
            ? text
            : [
                {'type': chat ? 'text' : 'input_text', 'text': text},
                ...images.map(imagePart),
              ],
      },
    ];
    final result = await _post(config, {
      'stream': false,
      if (!chat) 'store': false,
      if (!chat && instructions != null) 'instructions': instructions,
      (chat ? 'messages' : 'input'): messages,
    });
    return _reply(result);
  }

  String _reply(Map result) {
    if (result['error'] != null ||
        ['failed', 'incomplete', 'cancelled'].contains(result['status'])) {
      throw const AiFailure('模型未完成请求，请检查模型权限或重试');
    }
    final output = result['output'];
    if (output is List) {
      final parts = <String>[];
      for (final item in output.whereType<Map>()) {
        if (item['type'] != 'message' || item['content'] is! List) continue;
        for (final part in (item['content'] as List).whereType<Map>()) {
          if (part['type'] == 'output_text' && part['text'] is String) {
            parts.add(part['text']);
          }
        }
      }
      final text = parts.join().trim();
      if (text.isNotEmpty) return text;
    }
    final direct = result['output_text'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
    final choices = result['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final message = choices.first['message'];
      if (message is Map && message['content'] is String) {
        final text = (message['content'] as String).trim();
        if (text.isNotEmpty) return text;
      }
    }
    throw const AiFailure('未收到有效回复，请检查接口协议和模型');
  }

  Future<CreationTurn> discuss(
    SceneSettings config,
    List<CreationTurn> history,
    String text,
    String? photo,
    Uint8List? thumbnail,
  ) async {
    final raw = await requestReply(
      config,
      text,
      thumbnail,
      history: history,
      instructions:
          '''你是摄影创作助手。用简短中文自然对话，结合前文理解用户修改意图。普通聊天、咨询或需要澄清时只回答或问一个问题。用户有创作意图且信息足够时，整理出能独立使用的完整中文文生图提示词，包括主体、姿势、构图、光线、背景、风格，参考样片需转述视觉细节。你只负责拟稿，用户确认后才会生图。仅输出 JSON {"reply":"回答","prompt":null}，有草稿时 prompt 为字符串。''',
    );
    final content = raw
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '');
    if (content.isEmpty) throw const AiFailure('对话模型没有返回内容，请重试');
    // 普通文本回复只展示给用户，绝不作为生图指令。
    if (!content.startsWith('{')) return CreationTurn(text, photo, content, '');
    final dynamic answer;
    try {
      answer = jsonDecode(content);
    } on FormatException {
      throw const AiFailure('视觉 AI 返回的提示词 JSON 不完整，请重试对话');
    }
    if (answer is! Map ||
        (answer['prompt'] != null && answer['prompt'] is! String) ||
        (answer['reply'] != null && answer['reply'] is! String)) {
      throw const AiFailure('视觉 AI 草稿格式异常，reply 和 prompt 需为文字');
    }
    final prompt = (answer['prompt'] as String? ?? '').trim();
    final reply = (answer['reply'] as String? ?? '').trim();
    if (reply.isEmpty && prompt.isEmpty) throw const AiFailure('对话内容为空，请重试');
    return CreationTurn(text, photo, reply, prompt);
  }

  Future<Uint8List> generate(
    SceneSettings config,
    String prompt, {
    Uint8List? reference,
  }) async {
    if (prompt.trim().isEmpty || prompt.length > 4000) {
      throw const AiFailure('请输入 1 到 4000 字的提示词');
    }
    final endpoint = imageEndpoint(config.endpoint, edit: reference != null);
    final target = (
      endpoint: endpoint,
      token: config.token,
      model: config.model.trim().isEmpty ? 'auto' : config.model.trim(),
    );
    try {
      return await _generateImage(target, prompt, reference);
    } on AiFailure catch (error) {
      throw AiFailure('生图 · $endpoint · 模型 ${target.model}\n${error.message}');
    } on FormatException {
      throw AiFailure('生图 · $endpoint 返回的图片编码无效');
    }
  }

  Future<Uint8List> _generateImage(
    SceneSettings config,
    String prompt,
    Uint8List? reference,
  ) async {
    if (config.endpoint.path.endsWith('/responses')) {
      final result = await _post(config, {
        'store': false,
        'stream': false,
        'input': [
          {
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': prompt},
              if (reference != null)
                {
                  'type': 'input_image',
                  'image_url':
                      'data:image/jpeg;base64,${base64Encode(reference)}',
                },
            ],
          },
        ],
        'tools': [
          {'type': 'image_generation'},
        ],
        'tool_choice': {'type': 'image_generation'},
      }, image: true);
      if (result['output'] is List) {
        for (final item in (result['output'] as List).whereType<Map>()) {
          if (item['type'] == 'image_generation_call' &&
              item['result'] is String) {
            return base64Decode(item['result']);
          }
        }
      }
      throw const AiFailure('模型未返回图片，请检查生图工具权限');
    }
    final fields = <String, Object>{
      'prompt': prompt,
      'size': '1024x1024',
      'n': 1,
      'quality': 'high',
      'output_format': 'png',
      'moderation': 'low',
    };
    final Map result;
    if (reference == null) {
      result = await _post(config, fields, image: true);
    } else {
      final request = http.MultipartRequest('POST', config.endpoint);
      if (config.token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer ${config.token}';
      }
      request.fields['model'] = config.model;
      for (final entry in fields.entries) {
        request.fields[entry.key] = entry.value.toString();
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          'image[]',
          reference,
          filename: 'reference.jpg',
          contentType: http.MediaType('image', 'jpeg'),
        ),
      );
      result = await _json(request, image: true);
    }
    final data = result['data'];
    final item = data is List ? data.firstOrNull : result;
    if (item is! Map) throw const AiFailure('服务返回空图片列表，请查看服务端任务记录');
    final encoded = item['b64_json'];
    if (encoded is String && encoded.isNotEmpty) {
      return base64Decode(encoded.split(',').last);
    }
    if (item['url'] is! String) {
      throw const AiFailure('返回内容缺少 url 或 b64_json，请核对生图协议');
    }
    final url = Uri.tryParse(item['url']);
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const AiFailure('服务返回的图片下载地址无效，需要 HTTPS');
    }
    try {
      return await _send(http.Request('GET', url), image: true);
    } on AiFailure catch (error) {
      throw AiFailure('已收到图片地址，下载失败 · ${error.message}');
    }
  }

  Future<Map> _post(
    SceneSettings config,
    Map<String, Object> payload, {
    bool image = false,
  }) async {
    final request = http.Request('POST', config.endpoint);
    request.headers['Content-Type'] = 'application/json; charset=utf-8';
    if (config.token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer ${config.token}';
    }
    request.bodyBytes = utf8.encode(
      jsonEncode({'model': config.model, ...payload}),
    );
    return _json(request, image: image);
  }

  Future<Map> _json(http.BaseRequest request, {required bool image}) async {
    final bytes = await _send(request, image: image);
    if (bytes.isEmpty) throw const AiFailure('接口返回空内容');
    final dynamic value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const AiFailure('接口未返回 JSON，请检查是否填写了网站首页或网关地址');
    }
    if (value is! Map) throw const AiFailure('接口返回格式不符，预期 JSON 对象');
    if (value['error'] != null || value['success'] == false) {
      throw AiFailure('服务拒绝请求${_detail(value, request)}');
    }
    return value;
  }

  String _detail(Map body, http.BaseRequest request) {
    final error = body['error'];
    final detail = error is Map
        ? error['message'] ?? error['code']
        : error ?? body['message'] ?? body['detail'];
    if (detail is! String || detail.isEmpty) return '';
    final token = request.headers['Authorization']?.replaceFirst('Bearer ', '');
    var message = detail.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (token != null && token.isNotEmpty) {
      message = message.replaceAll(token, '***');
    }
    message = message.replaceAll(
      RegExp(r'sk-[\w.-]+|https?://\S+|[a-zA-Z0-9+/=]{48,}'),
      '***',
    );
    return ' · ${String.fromCharCodes(message.runes.take(160))}';
  }

  Future<Uint8List> _send(
    http.BaseRequest request, {
    required bool image,
  }) async {
    final client = _clientFactory();
    request.followRedirects = false;
    try {
      return await (() async {
        final response = await client.send(request);
        final code = response.statusCode;
        if (code < 200 || code >= 300) {
          final reason = switch (code) {
            401 || 403 => '请检查 API Key 和模型访问权限',
            404 => '接口或模型不存在，请核对地址、模型和分组',
            400 || 422 => '请求被拒绝，请检查模型及输入格式',
            429 => '请求过多或额度不足，请稍后重试',
            >= 500 => '服务端或网关异常',
            _ => '服务请求失败',
          };
          var detail = '';
          final bytes = BytesBuilder();
          await for (final chunk in response.stream) {
            if (bytes.length + chunk.length > 16384) break;
            bytes.add(chunk);
          }
          try {
            final body = jsonDecode(utf8.decode(bytes.takeBytes()));
            if (body is Map) detail = _detail(body, request);
          } on FormatException {
            // 网关可能只返回 HTML，保留状态码和本地说明。
          }
          throw AiFailure('HTTP $code · $reason$detail');
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (buffer.length + chunk.length >
              (image ? 32 * 1024 * 1024 : 512 * 1024)) {
            throw const AiFailure('服务返回的内容过大');
          }
          buffer.add(chunk);
        }
        return buffer.takeBytes();
      })().timeout(Duration(seconds: image ? 150 : 60));
    } on TimeoutException {
      throw AiFailure(image ? '等待图片超时，请先核对服务记录再重试' : '对话超时，请重试');
    } on http.ClientException {
      throw const AiFailure('无法连接服务，请检查网络和接口地址');
    } finally {
      client.close();
    }
  }
}
