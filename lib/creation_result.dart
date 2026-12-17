import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'pose_library.dart';

class CreationResult extends StatefulWidget {
  const CreationResult({super.key, required this.bytes, required this.prompt});
  final Uint8List bytes;
  final String prompt;
  @override
  State<CreationResult> createState() => _CreationResultState();
}

class _CreationResultState extends State<CreationResult> {
  final _saving = ValueNotifier(false);
  bool _expanded = false;
  @override
  void dispose() {
    _saving.dispose();
    super.dispose();
  }

  Future<void> _save(BuildContext source) async {
    if (_saving.value) return;
    _saving.value = true;
    Directory? temp;
    final bytes = widget.bytes;
    final extension = switch (bytes.first) {
      137 => 'png',
      82 => 'webp',
      71 => 'gif',
      _ => 'jpg',
    };
    final name = 'yingka_${DateTime.now().millisecondsSinceEpoch}.$extension';
    var message = kIsWeb ? '已开始下载' : '已保存到相册';
    try {
      if (kIsWeb) {
        await XFile.fromData(
          bytes,
          name: name,
          mimeType: extension == 'jpg' ? 'image/jpeg' : 'image/$extension',
        ).saveTo(name);
      } else {
        // 原始文件写入相册后，仅移除本次创建的临时目录。
        temp = await Directory.systemTemp.createTemp('yingka_result_');
        final file = await File(
          '${temp.path}/$name',
        ).writeAsBytes(bytes, flush: true);
        await const MethodChannel(
          'app.smartphoto/gallery',
        ).invokeMethod<void>('save', file.path);
      }
    } on PlatformException catch (error) {
      message = error.code == 'gallery_permission'
          ? '请允许相册写入权限后重试'
          : '保存失败，请检查剩余空间后重试';
    } catch (_) {
      message = '保存失败，请重试';
    } finally {
      try {
        await temp?.delete(recursive: true);
      } on FileSystemException {
        /* 系统会回收缓存 */
      }
      if (mounted) _saving.value = false;
    }
    if (!mounted) return;
    final target = source.mounted ? source : context;
    if (target.mounted) {
      ScaffoldMessenger.of(
        target,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _saveButton(BuildContext source) => ValueListenableBuilder<bool>(
    valueListenable: _saving,
    builder: (_, busy, _) => FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: photoRose,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      onPressed: busy
          ? null
          : () async {
              await _save(source);
            },
      icon: busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_rounded, size: 20),
      label: Text(
        busy
            ? '保存中'
            : kIsWeb
            ? '下载图片'
            : '保存到相册',
      ),
    ),
  );

  void _view() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              leading: const CloseButton(),
              actions: [
                Builder(builder: _saveButton),
                const SizedBox(width: 12),
              ],
            ),
            body: SafeArea(
              child: InteractiveViewer(
                maxScale: 8,
                child: Center(
                  child: Image.memory(widget.bytes, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xfffffcfb),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x145d2738),
          blurRadius: 16,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '查看大图',
          child: GestureDetector(
            onTap: _view,
            child: Stack(
              children: [
                Image.memory(
                  widget.bytes,
                  width: double.infinity,
                  fit: BoxFit.fitWidth,
                  cacheWidth: 1080,
                ),
                const Positioned(
                  right: 12,
                  bottom: 12,
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: Colors.black45,
                    child: Icon(
                      Icons.open_in_full_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                label: const Text('提示词'),
              ),
              _saveButton(context),
            ],
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: SelectableText(
              widget.prompt,
              style: const TextStyle(
                color: photoInk,
                fontSize: 14,
                height: 1.65,
              ),
            ),
          ),
      ],
    ),
  );
}
