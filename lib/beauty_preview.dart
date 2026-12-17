import 'cube_lut.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'beauty_frames.dart';
import 'photo_beauty.dart';

class BeautyPreview extends StatefulWidget {
  const BeautyPreview({
    super.key,
    required this.beauty,
    required this.child,
    this.frames,
    this.lut,
    this.strength = 1,
    this.photo,
    this.quarterTurns = 0,
    this.mirror = false,
    this.alignment = Alignment.center,
  });
  final PhotoBeauty beauty;
  final Widget child;
  final BeautyFrames? frames;
  final CubeLut? lut;
  final double strength;
  final ImageProvider? photo;
  final int quarterTurns;
  final bool mirror;
  final Alignment alignment;
  @override
  State<BeautyPreview> createState() => _BeautyPreviewState();
}

class _BeautyPreviewState extends State<BeautyPreview> {
  static Future<ui.FragmentProgram>? _program, _lutProgram;
  ui.FragmentShader? _shader;
  ui.FragmentShader? _lutShader;
  ui.Image? _texture;
  int _generation = 0;

  Future<void> _loadLut() async {
    final generation = ++_generation;
    _lutShader?.dispose();
    _lutShader = null;
    _texture?.dispose();
    _texture = null;
    final lut = widget.lut;
    if (lut == null) return;
    try {
      final program = await (_lutProgram ??= ui.FragmentProgram.fromAsset(
        'shaders/lut.frag',
      ));
      if (!mounted || generation != _generation) return;
      ui.decodeImageFromPixels(
        lut.pixels,
        lut.width,
        lut.width,
        ui.PixelFormat.rgba8888,
        (image) {
          if (!mounted || generation != _generation) {
            image.dispose();
            return;
          }
          final shader = program.fragmentShader();
          shader.setImageSampler(1, image, filterQuality: FilterQuality.low);
          shader.setFloat(6, lut.size.toDouble());
          shader.setFloat(7, lut.tiles.toDouble());
          for (var i = 0; i < 3; i++) {
            shader.setFloat(8 + i, lut.minimum[i]);
            shader.setFloat(11 + i, lut.maximum[i]);
          }
          setState(() {
            _texture = image;
            _lutShader = shader;
          });
        },
      );
    } catch (e) {
      _lutProgram = null;
      if (mounted && generation == _generation) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('LUT 预览不可用，保存时仍会应用')));
      }
    }
  }

  ImageStream? _stream;
  ImageInfo? _photo;
  late final _listener = ImageStreamListener(
    (image, _) {
      _photo?.dispose();
      setState(() => _photo = image);
    },
    onError: (Object error, StackTrace? stack) => debugPrint('美肤照片读取失败：$error'),
  );

  @override
  void initState() {
    super.initState();
    _loadLut();
    (_program ??= ui.FragmentProgram.fromAsset('shaders/beauty.frag'))
        .then((program) {
          if (mounted) setState(() => _shader = program.fragmentShader());
        })
        .catchError((Object error) {
          _program = null;
          debugPrint('美肤着色器加载失败：$error');
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(BeautyPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lut != widget.lut) _loadLut();
    if (oldWidget.photo != widget.photo) _resolve();
  }

  void _resolve() {
    if (ui.ImageFilter.isShaderFilterSupported) return;
    final next = widget.photo?.resolve(createLocalImageConfiguration(context));
    if (_stream?.key == next?.key) return;
    _stream?.removeListener(_listener);
    _photo?.dispose();
    _photo = null;
    _stream = next;
    next?.addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _photo?.dispose();
    _lutShader?.dispose();
    _texture?.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final beauty = widget.beauty;
    final shader = _lutShader ?? _shader;
    final enabled =
        beauty.enabled || (_lutShader != null && widget.strength > 0);
    _lutShader?.setFloat(5, widget.strength);
    if (ui.ImageFilter.isShaderFilterSupported && shader != null) {
      _setStrength(shader, beauty);
      return ImageFiltered(
        enabled: enabled,
        imageFilter: ui.ImageFilter.shader(shader),
        child: widget.child,
      );
    }
    // Skia 无法直接过滤相机纹理，使用同一着色器绘制显式传入的帧。
    // 始终保留底层相机，首帧到来前、帧流中断或按住对比时显示原始取景。
    Widget draw(ui.Image image) => Transform.flip(
      flipX: widget.mirror,
      child: RotatedBox(
        quarterTurns: widget.quarterTurns,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _BeautyPainter(
              shader!,
              image,
              beauty,
              widget.alignment,
              widget.strength,
            ),
          ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (enabled && shader != null)
          if (widget.frames case final frames?)
            ValueListenableBuilder<ui.Image?>(
              valueListenable: frames,
              builder: (_, frame, _) =>
                  frame == null ? const SizedBox.shrink() : draw(frame),
            )
          else if (_photo case final photo?)
            draw(photo.image),
      ],
    );
  }
}

void _setStrength(ui.FragmentShader shader, PhotoBeauty beauty) {
  shader.setFloat(2, beauty.smooth.clamp(0, 1));
  shader.setFloat(3, beauty.brighten.clamp(0, 1));
  shader.setFloat(4, beauty.rosy.clamp(0, 1));
}

class _BeautyPainter extends CustomPainter {
  _BeautyPainter(
    this.shader,
    this.image,
    this.beauty,
    this.alignment,
    this.strength,
  );
  final double strength;
  final ui.FragmentShader shader;
  final ui.Image image;
  final PhotoBeauty beauty;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, source, size);
    final full = source * (fit.destination.width / fit.source.width);
    final rect = alignment.inscribe(full, Offset.zero & size);
    shader.setFloat(0, full.width);
    shader.setFloat(1, full.height);
    _setStrength(shader, beauty);
    shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(rect.left, rect.top);
    canvas.drawRect(Offset.zero & full, Paint()..shader = shader);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BeautyPainter oldDelegate) =>
      shader != oldDelegate.shader ||
      strength != oldDelegate.strength ||
      image != oldDelegate.image ||
      beauty != oldDelegate.beauty ||
      alignment != oldDelegate.alignment;
}
