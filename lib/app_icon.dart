import 'package:flutter/material.dart';

// 同一套位图图标在所有入口按统一画布显示；系统专用状态保留原生图标。
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color});
  final IconData? icon;
  final double? size;
  final Color? color;
  static String? asset(IconData? data) => switch (data) {
    Icons.camera_alt_outlined || Icons.camera_outlined => 'camera',
    Icons.grid_view_outlined ||
    Icons.accessibility_new_rounded ||
    Icons.photo_library_outlined => 'poses',
    Icons.settings_outlined ||
    Icons.settings ||
    Icons.tune_rounded => 'settings',
    Icons.favorite_border_rounded => 'heart',
    Icons.favorite_rounded => 'heart-filled',
    Icons.arrow_back_rounded ||
    Icons.arrow_back_ios_new_rounded ||
    Icons.arrow_back => 'back',
    Icons.arrow_forward_rounded ||
    Icons.chevron_right ||
    Icons.arrow_outward => 'forward',
    Icons.search => 'search',
    Icons.flash_auto_rounded ||
    Icons.flash_auto ||
    Icons.bolt_rounded => 'flash',
    Icons.flash_off_rounded || Icons.flash_off => 'flash-off',
    Icons.grid_3x3_rounded => 'grid',
    Icons.more_horiz_rounded => 'more',
    Icons.mic_none || Icons.mic_none_rounded => 'microphone',
    Icons.face_retouching_natural ||
    Icons.face_retouching_natural_rounded => 'beauty',
    Icons.filter_vintage_outlined => 'filters',
    Icons.cameraswitch_outlined => 'switch-camera',
    Icons.center_focus_strong_outlined ||
    Icons.center_focus_strong ||
    Icons.center_focus_strong_rounded => 'focus',
    Icons.image_outlined => 'image',
    Icons.timer_outlined => 'timer',
    Icons.aspect_ratio_rounded => 'aspect',
    Icons.visibility_outlined => 'eye',
    Icons.visibility_off_outlined => 'eye-off',
    _ => null,
  };
  @override
  Widget build(BuildContext context) {
    final name = asset(icon);
    final dimension = size ?? IconTheme.of(context).size ?? 24;
    if (name == null) return Icon(icon, size: size, color: color);
    return Image.asset(
      'assets/icons/$name.webp',
      width: dimension,
      height: dimension,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    );
  }
}
