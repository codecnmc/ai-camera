import 'dart:ui';
import 'package:flutter/material.dart';
import 'reference_artwork.dart';

class BlossomBackdrop extends StatelessWidget {
  const BlossomBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const Positioned.fill(child: ColoredBox(color: Color(0xFFFFF8F8))),
      const Positioned.fill(
        child: Opacity(
          opacity: .74,
          child: Image(
            image: AssetImage('assets/images/blossom-paper.jpg'),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
        ),
      ),
      child,
    ],
  );
}

/// 固定页面标题使用已生成的品牌艺术字，保留完整读屏标题与副标题。
class DecorativeHeading extends StatelessWidget {
  const DecorativeHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.compact = false,
  });
  final String title, subtitle;
  final bool compact;
  static const rows = {'智能拍照': 0, '姿势灵感': 1, '创作工作室': 2, '拍摄设置': 3};
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: '$title，$subtitle',
    child: LayoutBuilder(
      builder: (context, limits) {
        final scale = (limits.maxWidth / (compact ? 275 : 390)).clamp(
          .72,
          1.08,
        );
        // 原图每行内的标题和花枝相隔较远，单取字区，右侧沿用纸面上的花枝。
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 209 * scale,
            height: 64 * scale,
            child: AtlasArtwork(
              asset: 'assets/images/reference-v2/headings-atlas.webp',
              source: Rect.fromLTWH(
                48,
                (rows[title] ?? 0) * 313.5 + 65,
                794,
                238,
              ),
              atlasSize: const Size(1254, 1254),
            ),
          ),
        );
      },
    ),
  );
}

// 标题旁的玫瑰金蘸水笔，笔尖和笔杆分别描边。
class StudioPen extends CustomPainter {
  const StudioPen();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(12, 12);
    canvas.rotate(-.68);
    final outline = Paint()
      ..color = const Color(0xffa45348)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final barrel = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-4, -2, 16, 4),
      const Radius.circular(1.6),
    );
    canvas.drawRRect(barrel, Paint()..color = const Color(0xfff6c4ae));
    canvas.drawRRect(barrel, outline);
    canvas.drawLine(const Offset(-1, -2), const Offset(-1, 2), outline);
    final nib = Path()
      ..moveTo(-4, -1.6)
      ..lineTo(-7, -2.4)
      ..lineTo(-12, 0)
      ..lineTo(-7, 2.4)
      ..lineTo(-4, 1.6)
      ..close();
    canvas.drawPath(nib, outline);
    canvas.drawLine(const Offset(-11, 0), const Offset(-7, 0), outline);
  }

  @override
  bool shouldRepaint(StudioPen oldDelegate) => false;
}

class PoseCard extends StatefulWidget {
  const PoseCard({
    super.key,
    required this.image,
    this.trailing,
    this.landscape = false,
    required this.title,
    required this.detail,
    required this.summary,
    this.imageRatio = 3 / 4,
    required this.onOpen,
  });
  final Widget image;
  final Widget? trailing;
  final bool landscape;
  final String title, detail, summary;
  final double imageRatio;
  final VoidCallback onOpen;
  @override
  State<PoseCard> createState() => _PoseCardState();
}

class _PoseCardState extends State<PoseCard> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 170),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7F3),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _hovered ? const Color(0xFFD49AAE) : const Color(0xFFF3DCD4),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF9E6C69,
            ).withValues(alpha: _hovered ? .28 : .21),
            blurRadius: _hovered ? 12 : 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpen,
          hoverColor: Colors.transparent,
          splashColor: const Color(0x22D49AAE),
          highlightColor: const Color(0x11D49AAE),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: widget.imageRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedScale(
                      scale: _hovered ? 1.025 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: widget.image,
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: const BoxDecoration(
                  image: DecorationImage(
                    image: AssetImage(
                      'assets/images/reference-v2/card-paper.jpg',
                    ),
                    fit: BoxFit.cover,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 6, 8, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              style: const TextStyle(
                                fontFamily: 'PhotoHeading',
                                fontFamilyFallback: ['PreviewChinese'],
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF602D29),
                                height: 1.4,
                              ),
                            ),
                          ),
                          if (widget.trailing != null) widget.trailing!,
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.summary,
                        style: const TextStyle(
                          fontFamily: 'PhotoHeading',
                          fontFamilyFallback: ['PreviewChinese'],
                          fontSize: 11,
                          height: 1.4,
                          color: Color(0xFF874D44),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              widget.landscape
                                  ? Icons.landscape_outlined
                                  : Icons.person_rounded,
                              size: 13,
                              color: const Color(0xFFA07973),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              widget.detail,
                              style: TextStyle(
                                fontFamily: 'PhotoHeading',
                                fontSize: MediaQuery.sizeOf(context).width < 370
                                    ? 10
                                    : 11,
                                height: 1.4,
                                color: const Color(0xFF79443D),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class FrostedSurface extends StatelessWidget {
  const FrostedSurface({super.key, required this.child, this.radius = 22});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .38),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: Colors.white.withValues(alpha: .85),
            width: 1.3,
          ),
        ),
        child: child,
      ),
    ),
  );
}

class PhotoBottomTabs extends StatelessWidget {
  const PhotoBottomTabs({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onCamera,
  });
  final int selected;
  final ValueChanged<int> onSelected;
  final VoidCallback onCamera;
  static const labels = ['拍照', '姿势', '创作', '设置'];
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final width = limits.maxWidth.clamp(0.0, 480.0);
      final height = (width * .24).clamp(90.0, 116.0);
      final safe = MediaQuery.viewPaddingOf(context).bottom;
      // 底板中心位于原图纵向 38.5%，裁去下方透明边，避免透出滚动内容。
      final diameter = width * .18;
      final center = height * .39;
      return SizedBox(
        height: height + safe,
        child: Center(
          child: SizedBox(
            width: width,
            child: Stack(
              children: [
                if (safe > 0)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: safe + 2,
                    child: const ColoredBox(color: Color(0xffffe9e6)),
                  ),
                Positioned(
                  left: -width * .012,
                  width: width * 1.024,
                  top: center - width * 1.024 * .385 / 3,
                  child: IgnorePointer(
                    child: Image.asset(
                      'assets/images/reference-v2/nav-shell.webp',
                      width: width * 1.024,
                      height: width * 1.024 / 3,
                      fit: BoxFit.fill,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                Positioned(
                  left: width * .02,
                  right: width * .02,
                  top: height * .32,
                  bottom: safe,
                  child: Row(
                    children: [
                      _item(0),
                      _item(1),
                      SizedBox(width: width * .20),
                      _item(2),
                      _item(3),
                    ],
                  ),
                ),
                Positioned(
                  left: (width - diameter) / 2,
                  top: center - diameter / 2,
                  width: diameter,
                  height: diameter,
                  child: Semantics(
                    button: true,
                    label: '快捷拍照',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onCamera,
                        child: Center(
                          child: SizedBox(
                            width: diameter * .64,
                            height: diameter * .58,
                            child: const StudioArt('camera'),
                          ),
                        ),
                      ),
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
  Widget _item(int index) => Expanded(
    child: Semantics(
      button: true,
      selected: selected == index,
      label: labels[index],
      child: InkWell(
        onTap: () => onSelected(index),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            SizedBox(
              width: 23,
              height: 22,
              child: NavigationArtwork(
                index: index,
                selected: selected == index,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(
                fontFamily: 'PhotoHeading',
                fontFamilyFallback: const ['PreviewChinese'],
                fontSize: 13,
                height: 1.3,
                color: selected == index
                    ? const Color(0xFFC33F5D)
                    : const Color(0xFF80453D),
                fontWeight: selected == index
                    ? FontWeight.w700
                    : FontWeight.w400,
              ),
              child: Text(labels[index]),
            ),
            const SizedBox(height: 2),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: selected == index ? 1 : 0,
              child: const SizedBox(
                width: 34,
                height: 4,
                child: NavigationArtwork(index: 5, selected: true),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PhotoLaunchButton extends StatefulWidget {
  const PhotoLaunchButton({super.key, required this.onPressed});
  final VoidCallback onPressed;
  @override
  State<PhotoLaunchButton> createState() => _PhotoLaunchButtonState();
}

class _PhotoLaunchButtonState extends State<PhotoLaunchButton> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: AnimatedScale(
      scale: _hovered ? 1.025 : 1,
      duration: const Duration(milliseconds: 150),
      child: Semantics(
        button: true,
        label: '开始拍照',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('launch-camera'),
            onTap: widget.onPressed,
            borderRadius: BorderRadius.circular(32),
            child: Image.asset(
              'assets/images/button-camera-pearl.webp',
              width: 186,
              height: 60,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    ),
  );
}

class PoseCategoryChip extends StatefulWidget {
  const PoseCategoryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<PoseCategoryChip> createState() => _PoseCategoryChipState();
}

class _PoseCategoryChipState extends State<PoseCategoryChip> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.selected,
    label: widget.label,
    child: MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _hover ? 1.035 : 1,
        duration: const Duration(milliseconds: 160),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: widget.onTap,
            child: SizedBox(
              width: 70,
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 70,
                    height: 26,
                    child: Image.asset(
                      'assets/images/chip-${widget.selected ? 'selected' : 'idle'}-pearl.webp',
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 3),
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1,
                        color: const Color(0xFF69344D),
                        fontWeight: widget.selected
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 各入口共用一套透明插画，实际点击区和文字交给 Flutter 布局。
class StudioArt extends StatelessWidget {
  const StudioArt(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/reference-v2/studio-$name.webp',
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

class StudioSurface extends StatelessWidget {
  const StudioSurface({
    super.key,
    required this.child,
    this.colors = const [Color(0xfffffdf9), Color(0xfffff5f2)],
  });
  final Widget child;
  final List<Color> colors;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x17814638),
          blurRadius: 16,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(20),
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white),
        ),
        child: child,
      ),
    ),
  );
}

class StudioSection extends StatelessWidget {
  const StudioSection(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(
          fontFamily: 'PhotoHeading',
          fontWeight: FontWeight.bold,
          color: Color(0xff76403f),
          fontSize: 18,
          letterSpacing: 1,
        ),
      ),
      const SizedBox(width: 10),
      Image.asset(
        'assets/images/accent-blossom.webp',
        width: 24,
        height: 24,
        excludeFromSemantics: true,
      ),
    ],
  );
}
