import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'update_package.dart';
import 'pose_library.dart';

class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});
  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  static const channel = MethodChannel('app.smartphoto/update');
  Map<String, dynamic>? info;
  String? status;
  // 设置页在下载期间可能被销毁并重建，避免同时写入同一个安装文件。
  static bool downloading = false;
  bool ready = false;
  bool fullOnly = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _readVersion();
  }

  Future<void> _readVersion() async {
    try {
      final value = await channel.invokeMapMethod<String, dynamic>('version');
      if (mounted) setState(() => info = value);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _check() async {
    if (downloading) {
      _message('更新包正在下载中');
      return;
    }
    downloading = true;
    final installed = info!;
    setState(() => status = '检查中…');
    var delta = false;
    try {
      if (!ready) {
        final release = await latestRelease();
        if (release == null) {
          _message('暂未找到公开的更新包');
          return;
        }
        if (release['code'] <= installed['code']) {
          _message('已是最新版本');
          return;
        }
        if (!fullOnly &&
            release['base'] != null &&
            release['patchSize'] < release['size']) {
          final path = installed['source'] as String;
          delta = await compute(_hashSource, path) == release['base'];
        }
        if (!mounted) return;
        final bytes = delta ? release['patchSize'] : release['size'];
        final choice = await showDialog<bool>(
          context: context,
          builder: (_) => UpdateDialog(
            version: release['version'],
            bytes: bytes,
            delta: delta,
          ),
        );
        if (choice != true || !mounted) return;
        setState(() => status = '下载并校验中…');
        await compute(_prepare, (installed, release, delta));
        ready = true;
      }
      if (!mounted) return;
      final opened = await channel.invokeMethod<bool>('install');
      if (opened == false) _message('允许安装后，请返回点击「继续安装」');
    } on PlatformException catch (e) {
      ready = false;
      _message(e.message ?? '安装失败');
    } catch (_) {
      if (delta) fullOnly = true;
      _message(delta ? '增量更新失败，请再次点击检查更新下载完整包' : '更新失败，请检查网络和存储空间后重试');
    } finally {
      downloading = false;
      if (mounted) setState(() => status = null);
    }
  }

  static Future<String> _hashSource(String path) => fileHash(File(path));
  static Future<void> _prepare(
    (Map<String, dynamic>, Map<String, dynamic>, bool) args,
  ) => prepareUpdate(args.$1, args.$2, args.$3);

  @override
  Widget build(BuildContext context) {
    if (info == null) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.system_update_rounded, color: photoRose),
      title: Text(
        '樱咔 v${info!['version']}',
        style: const TextStyle(fontSize: 15),
      ),
      trailing: info!['source'] == null
          ? null
          : TextButton(
              onPressed: status == null ? _check : null,
              child: Text(status ?? (ready ? '继续安装' : '检查更新')),
            ),
    );
  }
}

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({
    super.key,
    required this.version,
    required this.delta,
    required this.bytes,
  });
  final String version;
  final bool delta;
  final int bytes;

  @override
  Widget build(BuildContext context) {
    final size = bytes < 1048576
        ? '${(bytes / 1024).ceil()} KB'
        : '${(bytes / 1048576).toStringAsFixed(1)} MB';
    const paper = Color(0xfffffaf7);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      constraints: const BoxConstraints(maxWidth: 354),
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 2.5,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00fffaf7), paper],
                    stops: [.8, 1],
                  ),
                ),
                child: Image.asset(
                  'assets/images/update-camera.jpg',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 10),
              child: Column(
                children: [
                  const Text(
                    '樱咔有新版本',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'PhotoHeading',
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.3,
                      color: Color(0xff54343b),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'v$version   ·   ${delta ? '增量更新' : '完整更新'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: photoRose,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '下载并校验后，系统会请你确认安装。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xff795f61),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: photoRose,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.download_rounded, size: 21),
                      label: Text(
                        '下载更新  ·  $size',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xff805f63),
                    ),
                    child: const Text('稍后再说'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
