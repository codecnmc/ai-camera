import 'package:flutter/material.dart';
import 'pose_library.dart';

class CameraModeSelector extends StatelessWidget {
  const CameraModeSelector({
    super.key,
    required this.landscape,
    required this.onSubject,
    required this.professional,
    required this.manual,
    required this.enabled,
    required this.onChanged,
  });
  final bool landscape, professional, manual, enabled;
  final ValueChanged<bool> onSubject;
  final ValueChanged<bool> onChanged;
  Widget _option(
    String label,
    bool selected,
    VoidCallback select, {
    Key? key,
  }) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      key: key,
      onTap: enabled ? select : null,
      child: SizedBox(
        width: 58,
        height: 42,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                height: 1.25,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? Colors.white : Colors.white60,
              ),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: selected ? 24 : 0,
              height: 2,
              decoration: BoxDecoration(
                color: photoAccent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 42,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final scenery in [false, true])
          _option(
            scenery ? '风景' : '人像',
            landscape == scenery,
            () => onSubject(scenery),
          ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: SizedBox(
            height: 16,
            child: VerticalDivider(width: 20, color: Colors.white24),
          ),
        ),
        for (final pro in [false, true])
          _option(
            pro ? '专业' : '简洁',
            professional == pro,
            () => onChanged(pro),
            key: ValueKey(pro ? 'camera-mode-pro' : 'camera-mode-simple'),
          ),
        if (manual)
          const Tooltip(
            message: '当前保持手动曝光，可在专业模式恢复自动',
            child: Padding(
              padding: EdgeInsets.only(left: 6),
              child: Text(
                'M',
                style: TextStyle(color: photoAccent, fontSize: 11),
              ),
            ),
          ),
      ],
    ),
  );
}

class CameraParameterStrip extends StatelessWidget {
  const CameraParameterStrip({
    super.key,
    required this.iso,
    required this.timeNs,
    required this.ev,
    required this.wb,
    required this.focus,
    required this.enabled,
    required this.onTap,
    this.selected,
  });
  final int? iso, timeNs;
  final double ev;
  final int wb;
  final double? focus;
  final bool enabled;
  final ValueChanged<String> onTap;
  final String? selected;
  String get _shutter => timeNs == null
      ? 'AUTO'
      : timeNs! <= 1000000000
      ? '1/${(1000000000 / timeNs!).round()}'
      : '${(timeNs! / 1000000000).toStringAsFixed(1)}s';
  @override
  Widget build(BuildContext context) {
    final values = <String, String>{
      'ISO': iso?.toString() ?? 'AUTO',
      'S': _shutter,
      'EV': iso != null ? 'M' : '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(1)}',
      'WB': {1: 'AUTO', 5: '日光', 6: '阴天', 3: '荧光', 2: '白炽'}[wb] ?? '$wb',
      'AF': focus == null
          ? 'AF'
          : focus == 0
          ? '∞'
          : '${(1 / focus!).toStringAsFixed(1)}m',
    };
    return Container(
      key: const ValueKey('camera-parameter-strip'),
      height: 47,
      margin: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF343437), width: .5)),
      ),
      child: Row(
        children: [
          for (final entry in values.entries)
            Expanded(
              child: InkWell(
                key: ValueKey('parameter-${entry.key}'),
                onTap: enabled ? () => onTap(entry.key) : null,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      entry.key,
                      style: TextStyle(
                        color: selected == entry.key
                            ? photoAccent
                            : Colors.white54,
                        fontSize: 9,
                        letterSpacing: .6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.value,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: entry.key == 'EV' && ev.abs() > .01
                            ? photoAccent
                            : Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
