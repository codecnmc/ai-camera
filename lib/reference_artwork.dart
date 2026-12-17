import 'package:flutter/material.dart';

/// 直接显示生成图集中的独立素材，不改写或重绘艺术字和图案。
/// source 是检查透明图集后记录的像素区域，避免把大片透明留白缩成小图标。
class AtlasArtwork extends StatelessWidget {
  const AtlasArtwork({
    super.key,
    required this.asset,
    required this.source,
    required this.atlasSize,
    this.fit = BoxFit.contain,
  });
  final String asset;
  final Rect source;
  final Size atlasSize;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      fit: fit,
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: source.width,
        height: source.height,
        child: ClipRect(
          child: Stack(
            children: [
              Positioned(
                left: -source.left,
                top: -source.top,
                width: atlasSize.width,
                height: atlasSize.height,
                child: Image.asset(
                  asset,
                  width: atlasSize.width,
                  height: atlasSize.height,
                  fit: BoxFit.fill,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class NavigationArtwork extends StatelessWidget {
  const NavigationArtwork({
    super.key,
    required this.index,
    this.selected = false,
  });
  final int index;
  final bool selected;
  static const regions = [
    Rect.fromLTWH(107, 331, 242, 211),
    Rect.fromLTWH(501, 321, 252, 220),
    Rect.fromLTWH(909, 334, 237, 206),
    Rect.fromLTWH(117, 730, 220, 235),
    Rect.fromLTWH(494, 729, 266, 233),
    Rect.fromLTWH(884, 828, 293, 40),
  ];
  @override
  Widget build(BuildContext context) => ColorFiltered(
    colorFilter: ColorFilter.mode(
      selected || index == 4
          ? const Color(0xFFC33F5D)
          : const Color(0xFF80453D),
      BlendMode.srcIn,
    ),
    child: index == 2
        ?
          // 用原稿星芒的绿色通道提取覆盖度，去掉纸面底色后再跟随选中态着色。
          ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              0, 0, 0, 0, 0, //
              0, 0, 0, 0, 0, //
              0, 0, 0, 0, 0, //
              0, -1.65, 0, 1.37, 0,
            ]),
            child: Image.asset(
              'assets/images/reference-v2/creation-stars.jpg',
              excludeFromSemantics: true,
            ),
          )
        : AtlasArtwork(
            asset: 'assets/images/reference-v2/nav-icons-atlas.webp',
            source: regions[index],
            atlasSize: const Size(1254, 1254),
          ),
  );
}
