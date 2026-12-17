import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart' show compute;
import 'pose_library.dart';
import 'photo_input.dart';
import 'decorative_ui.dart';

Uint8List compressPosePhoto(Uint8List data) =>
    img.encodeJpg(img.decodeImage(data)!, quality: 86);

Future<void> editPose(
  BuildContext context, {
  PosePreset? pose,
  bool landscape = false,
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => _EditPose(pose, initialLandscape: landscape),
  ),
);

Future<bool> confirmPoseDeletion(BuildContext context, int count) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除 $count 个姿势？'),
        content: const Text('删除后无法撤销，手机相册中的原图会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    ) ??
    false;

class _EditPose extends StatefulWidget {
  const _EditPose(this.pose, {this.initialLandscape = false});
  final bool initialLandscape;
  final PosePreset? pose;
  @override
  State<_EditPose> createState() => _EditPoseState();
}

class _EditPoseState extends State<_EditPose> {
  late final name = TextEditingController(text: widget.pose?.title);
  late final action = TextEditingController(text: widget.pose?.action);
  late final tags = TextEditingController(text: widget.pose?.sceneTags);
  late final summary = TextEditingController(text: widget.pose?.summary);
  late bool landscape = widget.pose?.landscape ?? widget.initialLandscape;
  late bool full = widget.pose?.needsLegs ?? false;
  late Uint8List? bytes = widget.pose?.jpeg;
  bool busy = false;
  @override
  void dispose() {
    name.dispose();
    tags.dispose();
    summary.dispose();
    action.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => busy = true);
    try {
      final photo = await pickPhoto(context, thumbnail: true);
      if (photo != null) bytes = await compute(compressPosePhoto, photo.bytes);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片读取失败')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save({bool remove = false}) async {
    if ((bytes == null && widget.pose == null) ||
        (!remove && name.text.trim().isEmpty)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择参考图并填写姿势名称')));
      return;
    }
    if (remove) {
      final ok = await confirmPoseDeletion(context, 1);
      if (ok != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      final pose = PosePreset.personal(
        widget.pose?.id ?? 'pose_${DateTime.now().microsecondsSinceEpoch}',
        name.text.trim(),
        action.text.trim().isEmpty
            ? (landscape ? '参照样图调整构图' : '参照样图调整姿势')
            : action.text.trim(),
        full,
        bytes,
        landscape: landscape,
        sceneTags: tags.text.trim().isEmpty ? null : tags.text.trim(),
        summary: summary.text.trim().isEmpty ? null : summary.text.trim(),
      );
      await pose.persist(remove: remove);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('更新失败，请重试')));
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String hint,
    int length,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      enabled: !busy,
      maxLength: length,
      maxLines: length == 18 ? 1 : 3,
      minLines: 1,
      decoration: InputDecoration(
        counterText: '',
        hintText: hint,
        prefixIcon: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            label,
            style: const TextStyle(
              color: photoInk,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xfff0dfe5)),
        ),
      ),
    ),
  );

  Widget _choice(
    String label,
    String first,
    String second,
    bool selected,
    ValueChanged<bool> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        SizedBox(
          width: 88,
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Text(
              label,
              style: const TextStyle(
                color: photoInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        for (final option in [false, true])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: option == selected
                      ? const Color(0xfff7d1da)
                      : Colors.white,
                  foregroundColor: photoInk,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: busy ? null : () => change(option),
                child: Text(option ? second : first),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _preview() {
    final empty = bytes == null && widget.pose == null;
    return Center(
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * .26).clamp(190, 340),
        child: AspectRatio(
          aspectRatio: 1.65,
          child: Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(26),
            child: GestureDetector(
              onTap: busy ? null : _pick,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!empty)
                    bytes == null
                        ? PosePhoto(widget.pose!)
                        : Image.memory(bytes!, fit: BoxFit.cover),
                  Align(
                    alignment: empty
                        ? Alignment.center
                        : Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: empty
                              ? const Color(0xffffe4ea)
                              : Colors.white.withValues(alpha: .88),
                          foregroundColor: photoInk,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: busy ? null : _pick,
                        icon: Icon(
                          empty ? Icons.add_rounded : Icons.refresh_rounded,
                          size: 20,
                        ),
                        label: Text(empty ? '选择参考图' : '更换参考图'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: photoPaper,
    appBar: AppBar(
      centerTitle: true,
      backgroundColor: photoPaper,
      title: Text(
        widget.pose == null ? '添加姿势' : '编辑姿势',
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
      ),
    ),
    body: BlossomBackdrop(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              children: [
                _preview(),
                const SizedBox(height: 18),
                _field(name, landscape ? '风景名称' : '姿势名称', '输入名称', 18),
                _choice(
                  '分类',
                  '人像',
                  '风景',
                  landscape,
                  (v) => setState(() {
                    landscape = v;
                  }),
                ),
                _field(tags, '分类词条', landscape ? '湖泊 / 春日' : '街拍 / 动态', 48),
                _field(summary, '卡片简介', '留空使用拍摄提示', 80),
                _field(action, landscape ? '构图提示' : '动作提示', '输入拍摄提示（选填）', 80),
                if (!landscape)
                  _choice(
                    '拍摄范围',
                    '半身',
                    '全身',
                    full,
                    (v) => setState(() => full = v),
                  ),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xffc95776),
                    minimumSize: const Size(48, 50),
                  ),
                  onPressed: busy ? null : _save,
                  child: const Text(
                    '保存',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                if (widget.pose != null)
                  TextButton(
                    onPressed: busy ? null : () => _save(remove: true),
                    child: const Text(
                      '删除姿势',
                      style: TextStyle(color: Color(0xffa44258)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
