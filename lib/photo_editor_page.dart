import 'beauty_preview.dart';
import 'photo_beauty.dart';
import 'cube_lut.dart';
import 'lut_picker.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'photo_input.dart';
import 'package:flutter/material.dart';
import 'pose_library.dart';
import 'photo_filter.dart';
import 'photo_edit_controls.dart';

class PhotoEditorPage extends StatefulWidget {
  const PhotoEditorPage({super.key, this.photo = photoCover, this.picked});
  final String photo;
  final PickedPhoto? picked;
  @override
  State<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

class _PhotoEditorPageState extends State<PhotoEditorPage> {
  String _tool = '调节', _parameter = '亮度';
  final Map<String, double> _values = {};
  LutChoice? _lut;
  final _amount = ValueNotifier<double>(1);
  double get _strength => _amount.value;
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  PhotoFilter _filter = PhotoFilter.original;
  int _turns = 0;
  double get _originalRatio => widget.picked?.ratio ?? 3 / 4;
  late double _ratio = _originalRatio;
  bool _saving = false;
  ImageProvider get _source => widget.picked == null
      ? AssetImage(widget.photo)
      : MemoryImage(widget.picked!.bytes);
  Widget _photo() {
    const alignment = Alignment(.65, 0);
    final source = _source;
    final image = Image(image: source, fit: BoxFit.cover, alignment: alignment);
    if (_lut == null) return image;
    return BeautyPreview(
      beauty: const PhotoBeauty(),
      photo: source,
      alignment: alignment,
      lut: _lut?.cube,
      strength: _compare ? 0 : _strength,
      child: image,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    Directory? temp;
    try {
      final data =
          widget.picked?.bytes ??
          (await rootBundle.load(widget.photo)).buffer.asUint8List();
      final jpg = await compute(_render, (
        bytes: data,
        ratio: _originalRatio,
        crop: _appliedCrop,
        turns: _turns,
        filter: _filter.matrixAt(_strength),
        lut: _lut?.cube,
        strength: _strength,
        adjust: _matrix,
      ));
      temp = await Directory.systemTemp.createTemp('photo_edit_');
      final file = await File('${temp.path}/edited.jpg').writeAsBytes(jpg);
      await const MethodChannel(
        'app.smartphoto/gallery',
      ).invokeMethod<void>('save', file.path);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已保存到相册')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('导出失败，请检查相册权限后重试')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
      try {
        await temp?.delete(recursive: true);
      } on FileSystemException {
        /* 临时目录由系统回收 */
      }
    }
  }

  bool _compare = false;
  Rect _crop = const Rect.fromLTWH(.08, .08, .84, .84);
  Rect _appliedCrop = const Rect.fromLTWH(0, 0, 1, 1);
  static const ink = Color(0xFF623C3A),
      rose = Color(0xFFA34F53),
      paper = Color(0xFFFFF9F5);
  void _reset() => setState(() {
    _values.clear();
    _lut = null;
    _amount.value = 1;
    _filter = PhotoFilter.original;
    _turns = 0;
    _ratio = _originalRatio;
    _crop = const Rect.fromLTWH(.08, .08, .84, .84);
    _appliedCrop = const Rect.fromLTWH(0, 0, 1, 1);
  });
  List<double> get _matrix {
    if (_compare) return PhotoFilter.original.matrix;
    final brightness = (_values['亮度'] ?? 0) * 1.3;
    final contrast = 1 + (_values['对比度'] ?? 0) / 100;
    final saturation = 1 + (_values['饱和度'] ?? 0) / 100;
    final warmth = (_values['色温'] ?? 0) * .6;
    final offset = 128 * (1 - contrast) + brightness;
    return [
      contrast * (.213 + .787 * saturation),
      contrast * .715 * (1 - saturation),
      contrast * .072 * (1 - saturation),
      0,
      offset + warmth,
      contrast * .213 * (1 - saturation),
      contrast * (.715 + .285 * saturation),
      contrast * .072 * (1 - saturation),
      0,
      offset,
      contrast * .213 * (1 - saturation),
      contrast * .715 * (1 - saturation),
      contrast * (.072 + .928 * saturation),
      0,
      offset - warmth,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData(
      fontFamily: 'PreviewChinese',
      colorScheme: ColorScheme.fromSeed(seedColor: rose),
      scaffoldBackgroundColor: paper,
    ),
    child: Scaffold(
      backgroundColor: paper,
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 60,
              child: Row(
                children: [
                  IconButton(
                    tooltip: '关闭编辑',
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
                        '图片编辑',
                        style: TextStyle(
                          fontSize: 21,
                          fontFamily: 'PhotoHeading',
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: rose,
                        minimumSize: const Size(60, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: _saving || _compare || kIsWeb ? null : _save,
                      child: const Text(
                        '导出',
                        style: TextStyle(fontSize: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xff302626),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: _compare
                                ? _originalRatio
                                : _turns.isOdd
                                ? 1 / _ratio
                                : _ratio,
                            child: ClipRect(
                              child: RotatedBox(
                                quarterTurns: _compare ? 0 : _turns,
                                child: ColorFiltered(
                                  colorFilter: ColorFilter.matrix(_matrix),
                                  child: ValueListenableBuilder<double>(
                                    valueListenable: _amount,
                                    builder: (_, amount, _) => ColorFiltered(
                                      colorFilter: ColorFilter.matrix(
                                        (_compare
                                                ? PhotoFilter.original
                                                : _filter)
                                            .matrixAt(amount),
                                      ),
                                      child: LayoutBuilder(
                                        builder: (context, limits) {
                                          final crop = _compare
                                              ? const Rect.fromLTWH(0, 0, 1, 1)
                                              : _appliedCrop;
                                          return Stack(
                                            clipBehavior: Clip.hardEdge,
                                            children: [
                                              Positioned(
                                                left:
                                                    -crop.left *
                                                    limits.maxWidth /
                                                    crop.width,
                                                top:
                                                    -crop.top *
                                                    limits.maxHeight /
                                                    crop.height,
                                                width:
                                                    limits.maxWidth /
                                                    crop.width,
                                                height:
                                                    limits.maxHeight /
                                                    crop.height,
                                                child: _photo(),
                                              ),
                                              if (_tool == '裁剪' && !_compare)
                                                Positioned.fill(
                                                  child: PhotoCropOverlay(
                                                    rect: _crop,
                                                    onChanged: (value) =>
                                                        setState(
                                                          () => _crop = value,
                                                        ),
                                                  ),
                                                ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: '恢复原图',
                              onPressed: _reset,
                              icon: const Icon(
                                Icons.restart_alt_rounded,
                                color: Colors.white,
                                size: 25,
                              ),
                            ),
                            IconButton(
                              tooltip: '向右旋转',
                              onPressed: () => setState(() => _turns++),
                              icon: const Icon(
                                Icons.rotate_right_rounded,
                                color: Colors.white,
                                size: 25,
                              ),
                            ),
                            const Spacer(),
                            Listener(
                              onPointerDown: (_) =>
                                  setState(() => _compare = true),
                              onPointerUp: (_) =>
                                  setState(() => _compare = false),
                              onPointerCancel: (_) =>
                                  setState(() => _compare = false),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _compare ? '原图' : '按住对比',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        _tool == '调节'
                            ? '$_parameter   ${(_values[_parameter] ?? 0) > 0 ? "+" : ""}${(_values[_parameter] ?? 0).round()}'
                            : _tool == '滤镜'
                            ? (_lut == null ? _filter.label : 'LUT')
                            : _tool == '裁剪'
                            ? '画面比例'
                            : '旋转方向',
                        style: const TextStyle(
                          fontFamily: "PhotoHeading",
                          fontSize: 17,
                          color: rose,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_tool == '滤镜')
                        Expanded(
                          child: ValueListenableBuilder<double>(
                            valueListenable: _amount,
                            builder: (_, value, _) => Row(
                              children: [
                                Expanded(
                                  child: Slider(
                                    value: value,
                                    activeColor: rose,
                                    label: '${(value * 100).round()}%',
                                    onChanged:
                                        _saving ||
                                            (_lut == null &&
                                                _filter == PhotoFilter.original)
                                        ? null
                                        : (v) => _amount.value = v,
                                  ),
                                ),
                                LutPicker(
                                  selected: _lut == null
                                      ? null
                                      : (
                                          cube: _lut!.cube,
                                          name: _lut!.name,
                                          strength: value,
                                        ),
                                  onSelected: (lut) {
                                    if (mounted && !_saving) {
                                      setState(() {
                                        _lut = lut;
                                        _filter = PhotoFilter.original;
                                        _amount.value = lut.strength;
                                      });
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      TextButton(
                        onPressed: _reset,
                        child: const Text('重置', style: TextStyle(color: rose)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  if (_tool == '调节')
                    Row(
                      children: [
                        for (final name in ['亮度', '对比度', '饱和度', '色温'])
                          Expanded(
                            child: _chip(
                              name,
                              _parameter == name,
                              () => setState(() => _parameter = name),
                            ),
                          ),
                      ],
                    ),
                  if (_tool == '裁剪')
                    Row(
                      children: [
                        for (final item in [
                          ('3:4', 3 / 4),
                          ('1:1', 1.0),
                          ('9:16', 9 / 16),
                        ])
                          Expanded(
                            child: _chip(
                              item.$1,
                              ((_crop.width / _crop.height) * _ratio - item.$2)
                                      .abs() <
                                  .01,
                              () => setState(() {
                                final normalizedRatio = item.$2 / _ratio;
                                final width = normalizedRatio > 1
                                    ? .84
                                    : .84 * normalizedRatio;
                                final height = normalizedRatio > 1
                                    ? .84 / normalizedRatio
                                    : .84;
                                _crop = Rect.fromCenter(
                                  center: const Offset(.5, .5),
                                  width: width,
                                  height: height,
                                );
                              }),
                            ),
                          ),
                      ],
                    ),
                  if (_tool == '裁剪')
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '拖动裁切框或四角调整范围',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.black45,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            // 多次裁切叠加到原照片坐标，避免再次编辑时丢掉上次结果。
                            _appliedCrop = Rect.fromLTWH(
                              _appliedCrop.left +
                                  _crop.left * _appliedCrop.width,
                              _appliedCrop.top +
                                  _crop.top * _appliedCrop.height,
                              _appliedCrop.width * _crop.width,
                              _appliedCrop.height * _crop.height,
                            );
                            _ratio = _ratio * _crop.width / _crop.height;
                            _crop = const Rect.fromLTWH(.08, .08, .84, .84);
                            _tool = '调节';
                          }),
                          child: const Text('应用裁切'),
                        ),
                      ],
                    ),
                  if (_tool == '旋转')
                    Row(
                      children: [
                        Expanded(
                          child: _chip(
                            '向左旋转',
                            false,
                            () => setState(() => _turns--),
                          ),
                        ),
                        Expanded(
                          child: _chip(
                            '向右旋转',
                            false,
                            () => setState(() => _turns++),
                          ),
                        ),
                      ],
                    ),
                  if (_tool == '滤镜')
                    SizedBox(
                      height: 100,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemExtent: 74,
                        itemCount: PhotoFilter.values.length,
                        itemBuilder: (_, index) {
                          final f = PhotoFilter.values[index];
                          return InkWell(
                            onTap: () => setState(() {
                              _lut = null;
                              _filter = f;
                              if (_strength == 0) _amount.value = 1;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: Column(
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 150),
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: _lut == null && _filter == f
                                            ? rose
                                            : Colors.transparent,
                                        width: 2,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: ColorFiltered(
                                        colorFilter: ColorFilter.matrix(
                                          f.matrix,
                                        ),
                                        child: Image(
                                          image: ResizeImage.resizeIfNeeded(
                                            160,
                                            null,
                                            _source,
                                          ),
                                          width: 56,
                                          height: 66,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    f.label,
                                    style: TextStyle(
                                      color: _lut == null && _filter == f
                                          ? rose
                                          : ink,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (_tool == '调节') ...[
                    const SizedBox(height: 6),
                    AdjustmentRuler(
                      key: const ValueKey('editor-adjustment'),
                      value: _values[_parameter] ?? 0,
                      onChanged: (value) =>
                          setState(() => _values[_parameter] = value),
                    ),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '−100',
                          style: TextStyle(color: Colors.black38, fontSize: 11),
                        ),
                        Text(
                          '0',
                          style: TextStyle(color: Colors.black38, fontSize: 11),
                        ),
                        Text(
                          '+100',
                          style: TextStyle(color: Colors.black38, fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFEADDE3))),
              ),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
              child: Row(
                children: [
                  for (final item in [
                    ('裁剪', Icons.crop_rounded),
                    ('旋转', Icons.rotate_right_rounded),
                    ('调节', Icons.tune_rounded),
                    ('滤镜', Icons.filter_vintage_outlined),
                  ])
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: _tool == item.$1 ? rose : ink,
                          backgroundColor: _tool == item.$1
                              ? const Color(0xFFF7E6DF)
                              : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => setState(() => _tool = item.$1),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            children: [
                              Icon(item.$2, size: 23),
                              const SizedBox(height: 5),
                              Text(
                                item.$1,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ],
                          ),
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
  Widget _chip(String label, bool active, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        foregroundColor: active ? Colors.white : ink,
        backgroundColor: active ? const Color(0xFFA34F53) : Colors.transparent,
        side: BorderSide(
          color: active ? Colors.transparent : const Color(0xFFE4CDD7),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: onTap,
      child: Text(label, style: const TextStyle(fontSize: 13)),
    ),
  );
}

Uint8List _render(
  ({
    Uint8List bytes,
    double ratio,
    Rect crop,
    int turns,
    List<double> filter,
    CubeLut? lut,
    double strength,
    List<double> adjust,
  })
  job,
) {
  final source = img.bakeOrientation(img.decodeImage(job.bytes)!);
  final w = (source.height * job.ratio).round().clamp(1, source.width);
  final h = (source.width / job.ratio).round().clamp(1, source.height);
  final crop = job.crop;
  final selected = img.copyCrop(
    source,
    x: ((source.width - w) * .825 + crop.left * w).round().clamp(
      0,
      source.width - 1,
    ),
    y: ((source.height - h) * .5 + crop.top * h).round().clamp(
      0,
      source.height - 1,
    ),
    width: (crop.width * w).round().clamp(1, w),
    height: (crop.height * h).round().clamp(1, h),
  );
  final result = img.copyRotate(selected, angle: 90 * (job.turns % 4));
  job.lut?.apply(result, job.strength);
  for (final m in [job.filter, job.adjust]) {
    for (final p in result) {
      final r = p.r, g = p.g, b = p.b;
      p.r = (m[0] * r + m[1] * g + m[2] * b + m[4]).round().clamp(0, 255);
      p.g = (m[5] * r + m[6] * g + m[7] * b + m[9]).round().clamp(0, 255);
      p.b = (m[10] * r + m[11] * g + m[12] * b + m[14]).round().clamp(0, 255);
    }
  }
  return img.encodeJpg(result, quality: 94);
}
