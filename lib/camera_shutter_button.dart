import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'pose_library.dart';

class CameraShutterButton extends StatefulWidget {
  const CameraShutterButton({
    super.key,
    required this.enabled,
    required this.onPressed,
  });
  final bool enabled;
  final VoidCallback onPressed;
  @override
  State<CameraShutterButton> createState() => _CameraShutterButtonState();
}

class _CameraShutterButtonState extends State<CameraShutterButton> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '拍照',
    enabled: widget.enabled,
    child: GestureDetector(
      onTap: widget.enabled ? widget.onPressed : null,
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? .92 : 1,
        duration: const Duration(milliseconds: 100),
        child: AnimatedOpacity(
          opacity: widget.enabled ? 1 : .4,
          duration: const Duration(milliseconds: 120),
          child: CustomPaint(
            painter: const _ShutterRing(),
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFFDFCFD),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// 快门外环留出短缺口作为品牌识别；圆形命中区和按压缩放保持不变。
class _ShutterRing extends CustomPainter {
  const _ShutterRing();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = photoAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Offset.zero & size,
      -math.pi / 4 + .08,
      math.pi * 2 - .18,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ShutterRing oldDelegate) => false;
}
