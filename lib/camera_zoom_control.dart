import 'dart:ui' show ImageFilter;
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'pose_library.dart';

class CameraZoomControl extends StatefulWidget {
  const CameraZoomControl({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.expanded,
    required this.enabled,
    required this.onToggle,
    required this.onChanged,
  });
  final double value, min, max;
  final bool expanded, enabled;
  final VoidCallback onToggle;
  final ValueChanged<double> onChanged;

  @override
  State<CameraZoomControl> createState() => _CameraZoomControlState();
}

class _CameraZoomControlState extends State<CameraZoomControl> {
  Timer? _timer;
  void _scheduleClose() {
    _timer?.cancel();
    if (widget.expanded) {
      _timer = Timer(const Duration(seconds: 3), widget.onToggle);
    }
  }

  @override
  void initState() {
    super.initState();
    _scheduleClose();
  }

  @override
  void didUpdateWidget(CameraZoomControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded) _scheduleClose();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final min = widget.min, max = widget.max, value = widget.value;
    final stops = [
      5.0,
      3.0,
      2.0,
      1.0,
      if (min < 1) min,
    ].where((n) => n >= min && n <= max);
    final position = max > min
        ? math.log(value.clamp(min, max) / min) / math.log(max / min)
        : 0.0;
    // 滑动过程中固定档位数量和位置，避免控件的高度变化带着滑杆跳动。
    final current = '${value.toStringAsFixed(1)}×';
    return TapRegion(
      onTapOutside: widget.expanded ? (_) => widget.onToggle() : null,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.expanded)
              SizedBox(
                width: 54,
                height: 240,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(painter: _ZoomTicks(position)),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 0,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 18,
                          ),
                        ),
                        child: Slider(
                          key: const ValueKey('zoom-slider'),
                          activeColor: photoAccent,
                          value: position,
                          onChangeStart: (_) => _timer?.cancel(),
                          onChangeEnd: (_) => _scheduleClose(),
                          onChanged: widget.enabled && max > min
                              ? (v) => widget.onChanged(
                                  min * math.pow(max / min, v),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Material(
                  color: const Color(0x80301e30),
                  child: SizedBox(
                    width: 48,
                    child: widget.expanded
                        ? SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final stop in stops) _stop(stop, value),
                                if (max > min)
                                  InkWell(
                                    onTap: widget.onToggle,
                                    child: SizedBox(
                                      height: 40,
                                      child: Center(
                                        child: FittedBox(
                                          child: Text(
                                            current,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: photoAccent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : InkWell(
                            onTap: widget.enabled ? widget.onToggle : null,
                            child: SizedBox(
                              height: 48,
                              child: Center(
                                child: Text(
                                  current,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stop(double stop, double value) {
    final active = (value - stop).abs() < .05;
    return InkWell(
      onTap: widget.enabled
          ? () {
              widget.onChanged(stop);
              widget.onToggle();
            }
          : null,
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? const Color(0xffffcbd9) : Colors.transparent,
            ),
            child: FittedBox(
              child: Text(
                '${stop.toStringAsFixed(stop == stop.roundToDouble() ? 0 : 1)}×',
                style: TextStyle(
                  color: active ? photoInk : Colors.white,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomTicks extends CustomPainter {
  const _ZoomTicks(this.position);
  final double position;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i <= 30; i++) {
      final x = 18 + (size.width - 36) * i / 30;
      pen.color = (position - i / 30).abs() < .02
          ? photoAccent
          : Colors.white70;
      canvas.drawLine(Offset(x, 18), Offset(x, i % 5 == 0 ? 32 : 24), pen);
    }
  }

  @override
  bool shouldRepaint(_ZoomTicks oldDelegate) =>
      oldDelegate.position != position;
}
