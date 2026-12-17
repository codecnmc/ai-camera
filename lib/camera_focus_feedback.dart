import 'package:flutter/material.dart';
import 'pose_library.dart';

class CameraFocusFeedback extends StatelessWidget {
  const CameraFocusFeedback({super.key, required this.locked});
  final bool locked;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.55, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          border: Border.all(color: photoAccent, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66562842),
              blurRadius: 4,
              blurStyle: BlurStyle.outer,
            ),
          ],
          borderRadius: BorderRadius.circular(10),
        ),
        child: locked
            ? const Icon(Icons.lock_outline, color: photoAccent, size: 18)
            : const Icon(Icons.add_rounded, color: photoPaper, size: 16),
      ),
    ),
  );
}

// 独立图层只动画目标环，避免重绘取景和着色器。
class GuideFocusPulse extends StatefulWidget {
  const GuideFocusPulse({super.key});
  @override
  State<GuideFocusPulse> createState() => _GuideFocusPulseState();
}

class _GuideFocusPulseState extends State<GuideFocusPulse>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = .5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: 54,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ScaleTransition(
            scale: Tween(begin: .68, end: 1.0).animate(_pulse),
            child: FadeTransition(
              opacity: Tween(begin: 1.0, end: .38).animate(_pulse),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: photoAccent, width: 2.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black45,
                      blurStyle: BlurStyle.outer,
                      blurRadius: 5,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Icon(
            Icons.center_focus_strong_rounded,
            color: photoPaper,
            size: 26,
            shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
          ),
        ],
      ),
    ),
  );
}
