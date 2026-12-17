import 'package:flutter/material.dart';
import 'pose_library.dart';

class CameraExposureRail extends StatelessWidget {
  const CameraExposureRail({
    super.key,
    required this.ev,
    required this.min,
    required this.max,
    required this.manual,
    required this.onChanged,
    required this.onReset,
  });
  final double ev, min, max;
  final bool manual;
  final ValueChanged<double>? onChanged;
  final VoidCallback onReset;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xCC101114),
    borderRadius: BorderRadius.circular(22),
    child: SizedBox(
      width: 56,
      height: 220,
      child: Column(
        children: [
          const SizedBox(height: 10),
          const Icon(Icons.wb_sunny_outlined, color: photoAccent, size: 19),
          Text(
            manual ? 'M' : '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(1)}',
            style: const TextStyle(color: photoAccent, fontSize: 12),
          ),
          Expanded(
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                ),
                child: Slider(
                  key: const ValueKey('viewfinder-exposure'),
                  value: ev.clamp(min, max),
                  min: min,
                  max: max,
                  activeColor: photoAccent,
                  inactiveColor: Colors.white30,
                  onChanged: manual || max <= min ? null : onChanged,
                ),
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('exposure-reset'),
            onPressed: onReset,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(54, 40),
              padding: EdgeInsets.zero,
            ),
            child: Text(
              manual ? '自动' : '归零',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
