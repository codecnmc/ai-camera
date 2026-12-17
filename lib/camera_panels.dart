import 'beauty_frames.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'lut_picker.dart';

import 'package:flutter/material.dart';

import 'photo_filter.dart';
import 'pose_library.dart';

const cameraPanelColor = Color(0xF21C1C1F);

const naturalBeauty = <String, double>{'磨皮': 55, '提亮': 35, '红润': 30};
const beautyParameters = ['磨皮', '提亮', '红润'];

class CameraBeautyPanel extends StatelessWidget {
  const CameraBeautyPanel({
    super.key,
    required this.values,
    required this.onValue,
    required this.onReset,
    required this.onNatural,
  });

  final Map<String, double> values;
  final void Function(String, double) onValue;
  final VoidCallback onReset, onNatural;

  @override
  Widget build(BuildContext context) => CameraPanelSurface(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Icon(
              Icons.face_retouching_natural_outlined,
              size: 19,
              color: photoAccent,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '自然美肤',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: onNatural,
              style: TextButton.styleFrom(
                foregroundColor: photoAccent,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: const Text('一键自然'),
            ),
            TextButton.icon(
              onPressed: onReset,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: const Text('重置'),
            ),
          ],
        ),
        for (final name in beautyParameters)
          CameraValueSlider(
            label: name,
            value: values[name] ?? 0,
            max: 100,
            valueLabel: (values[name] ?? 0).round().toString(),
            onChanged: (value) => onValue(name, value.roundToDouble()),
          ),
      ],
    ),
  );
}

class CameraFilterPanel extends StatelessWidget {
  const CameraFilterPanel({
    super.key,
    required this.selected,
    required this.strength,
    required this.sample,
    required this.turns,
    required this.mirror,
    this.previewPhoto,
    required this.onFilter,
    required this.lut,
    required this.onLut,
    required this.onBrowse,
    required this.onStrength,
  });

  final LutChoice? lut;
  final ValueChanged<LutChoice> onLut;
  final ValueChanged<bool> onBrowse;
  final PhotoFilter selected;
  final ValueListenable<double> strength;
  final BeautyFrames sample;
  final int turns;
  final bool mirror;
  final ImageProvider? previewPhoto;
  final ValueChanged<PhotoFilter> onFilter;
  final ValueChanged<double> onStrength;

  @override
  Widget build(BuildContext context) => CameraPanelSurface(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (lut != null)
          Text(
            lut!.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: photoAccent),
          ),
        ValueListenableBuilder<double>(
          valueListenable: strength,
          builder: (_, amount, _) => Row(
            children: [
              Expanded(
                child: CameraValueSlider(
                  label: '强度',
                  labelWidth: 40,
                  value: amount,
                  max: 100,
                  valueLabel: amount.round().toString(),
                  onChanged: selected == PhotoFilter.original && lut == null
                      ? null
                      : onStrength,
                ),
              ),
              LutPicker(
                selected: lut == null
                    ? null
                    : (
                        cube: lut!.cube,
                        name: lut!.name,
                        strength: amount / 100,
                      ),
                onSelected: onLut,
                onBrowse: onBrowse,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 84,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: 68,
            itemCount: PhotoFilter.values.length,
            itemBuilder: (_, i) => _tile(PhotoFilter.values[i]),
          ),
        ),
      ],
    ),
  );

  Widget _tile(PhotoFilter filter) {
    final active = lut == null && filter == selected;

    return Semantics(
      button: true,
      selected: active,
      label: filter.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onFilter(filter),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(3, 3, 3, 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 1.2,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: active ? photoAccent : Colors.white24,
                      width: active ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ColorFiltered(
                      colorFilter: ColorFilter.matrix(filter.matrix),
                      child: ListenableBuilder(
                        listenable: sample,
                        builder: (_, _) {
                          final frame = sample.value;
                          if (previewPhoto != null || frame == null) {
                            return Image(
                              image: ResizeImage.resizeIfNeeded(
                                160,
                                null,
                                previewPhoto ?? const AssetImage(photoCover),
                              ),
                              fit: BoxFit.cover,
                            );
                          }
                          return Transform.flip(
                            flipX: mirror,
                            child: RotatedBox(
                              quarterTurns: turns,
                              child: RawImage(
                                image: frame,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.low,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                filter.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: active ? photoAccent : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CameraPanelSurface extends StatelessWidget {
  const CameraPanelSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: cameraPanelColor,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: const BorderSide(color: Colors.white12),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: child,
    ),
  );
}

class CameraPanelTab extends StatelessWidget {
  const CameraPanelTab({
    super.key,
    required this.label,
    this.icon,
    required this.active,
    this.onTap,
  });
  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: active ? photoAccent : Colors.white,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        backgroundColor: active
            ? const Color(0xFF332C32)
            : const Color(0xFF252528),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final data?) ...[
            Icon(data, size: 19),
            const SizedBox(height: 5),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

class CameraValueSlider extends StatelessWidget {
  const CameraValueSlider({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    required this.valueLabel,
    this.min = 0,
    this.onChanged,
    this.onChangeEnd,
    this.labelWidth = 68,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final double labelWidth;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: labelWidth,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: Colors.white),
        ),
      ),
      Expanded(
        child: SizedBox(
          height: 39,
          child: Semantics(
            label: label,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: photoAccent,
                thumbColor: photoAccent,
                inactiveTrackColor: Colors.white30,
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Slider(
                key: ValueKey('slider-$label'),
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        width: 34,
        child: Text(
          valueLabel,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 13, color: Colors.white),
        ),
      ),
    ],
  );
}
