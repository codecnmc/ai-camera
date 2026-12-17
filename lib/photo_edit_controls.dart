import 'package:flutter/material.dart';

/// 带固定中线和可拖动刻度的数值控件，保留键盘及读屏调节能力。
class AdjustmentRuler extends StatelessWidget {
  const AdjustmentRuler({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final double value;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      void update(Offset point) => onChanged(
        ((point.dx / limits.maxWidth) * 200 - 100).clamp(-100, 100),
      );
      return Semantics(
        label: '编辑刻度',
        value: value.round().toString(),
        increasedValue: (value + 1).clamp(-100, 100).round().toString(),
        decreasedValue: (value - 1).clamp(-100, 100).round().toString(),
        onIncrease: () => onChanged((value + 1).clamp(-100, 100)),
        onDecrease: () => onChanged((value - 1).clamp(-100, 100)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (event) => update(event.localPosition),
          onHorizontalDragUpdate: (event) => update(event.localPosition),
          child: CustomPaint(
            size: Size(limits.maxWidth, 48),
            painter: _RulerPainter(value),
          ),
        ),
      );
    },
  );
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter(this.value);
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFB6A5AE)
      ..strokeWidth = 1;
    for (var i = 0; i <= 40; i++) {
      final x = i * size.width / 40;
      final height = i % 10 == 0
          ? 24.0
          : i % 5 == 0
          ? 18.0
          : 10.0;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
    final x = (value + 100) / 200 * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: 3,
          height: 34,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF97516F),
    );
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) => value != oldDelegate.value;
}

/// 裁切框以规范化坐标保存，视口变化后仍位于同一照片区域。
class PhotoCropOverlay extends StatelessWidget {
  const PhotoCropOverlay({
    super.key,
    required this.rect,
    required this.onChanged,
  });
  final Rect rect;
  final ValueChanged<Rect> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final width = limits.maxWidth, height = limits.maxHeight;
      final area = Rect.fromLTRB(
        rect.left * width,
        rect.top * height,
        rect.right * width,
        rect.bottom * height,
      );
      void move(DragUpdateDetails event) {
        final left = (rect.left + event.delta.dx / width).clamp(
          0.0,
          1 - rect.width,
        );
        final top = (rect.top + event.delta.dy / height).clamp(
          0.0,
          1 - rect.height,
        );
        onChanged(Rect.fromLTWH(left, top, rect.width, rect.height));
      }

      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _CropPainter(area)),
            ),
          ),
          Positioned.fromRect(
            rect: area,
            child: GestureDetector(
              key: const ValueKey('crop-move'),
              behavior: HitTestBehavior.opaque,
              onPanUpdate: move,
            ),
          ),
          for (final corner in [0, 1, 2, 3])
            Positioned(
              left: (corner % 2 == 0 ? area.left : area.right) - 17,
              top: (corner < 2 ? area.top : area.bottom) - 17,
              child: GestureDetector(
                key: ValueKey('crop-corner-$corner'),
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (event) {
                  final dx = event.delta.dx / width,
                      dy = event.delta.dy / height;
                  onChanged(
                    Rect.fromLTRB(
                      corner % 2 == 0
                          ? (rect.left + dx).clamp(0.0, rect.right - .18)
                          : rect.left,
                      corner < 2
                          ? (rect.top + dy).clamp(0.0, rect.bottom - .18)
                          : rect.top,
                      corner % 2 == 1
                          ? (rect.right + dx).clamp(rect.left + .18, 1.0)
                          : rect.right,
                      corner >= 2
                          ? (rect.bottom + dy).clamp(rect.top + .18, 1.0)
                          : rect.bottom,
                    ),
                  );
                },
                child: const SizedBox(
                  width: 34,
                  height: 34,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(width: 10, height: 10),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.area);
  final Rect area;
  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(area);
    canvas.drawPath(shade, Paint()..color = const Color(0x88000000));
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(area, line);
    line.color = const Color(0x88FFFFFF);
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(
        Offset(area.left + area.width * i / 3, area.top),
        Offset(area.left + area.width * i / 3, area.bottom),
        line,
      );
      canvas.drawLine(
        Offset(area.left, area.top + area.height * i / 3),
        Offset(area.right, area.top + area.height * i / 3),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_CropPainter oldDelegate) => area != oldDelegate.area;
}
