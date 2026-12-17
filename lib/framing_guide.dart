import 'dart:math' as math;
import 'dart:ui';

enum Cue {
  waiting('把脸放进取景框'),
  left('手机往左一点'),
  right('手机往右一点'),
  up('手机稍微举高'),
  down('手机稍微放低'),
  closer('手机向人物靠近一点'),
  farther('手机离人物远一点'),
  showFeet('拉远镜头，让双脚入镜'),
  tooDark('光线太暗，让人物面向光源'),
  tooBright('画面过亮，避开强光直射'),
  showHead('手机稍微抬高，让头顶入镜'),
  side('身体稍微侧向镜头'),
  chin('一只手轻轻托住下巴'),
  turn('脸再侧一点，露出侧颜'),
  lift('下巴稍微抬高一点'),
  ready('构图好了，可以拍');

  const Cue(this.label);
  final String label;
}

// 仅将明确指向手机的指令转成箭头，避免把人物转头、视线等误当机位。
Cue? movementFromNote(String text) {
  final instruction = text.split(RegExp('[，。；！？]')).first;
  if (RegExp('不要|不用|别|无需').hasMatch(instruction)) return null;
  if (instruction.contains('拉远镜头')) return Cue.showFeet;
  final match = RegExp(
    r'(?:(?:手机|镜头|机位)(?:稍微|轻轻|再)?(?:向|往)?(左|右|上移|下移|抬高|举高|放低|降低|靠近|后退|离人物远|向人物靠近)|(?:向|往)(左|右|上|下)(?:移|平移|移动)(?:手机|镜头|机位))',
  ).firstMatch(instruction);
  return switch (match?.group(1) ?? match?.group(2)) {
    '左' => Cue.left,
    '右' => Cue.right,
    '上' || '上移' || '抬高' || '举高' => Cue.up,
    '下' || '下移' || '放低' || '降低' => Cue.down,
    '靠近' || '向人物靠近' => Cue.closer,
    '后退' || '离人物远' => Cue.farther,
    _ => null,
  };
}

String landscapeTip(Cue cue) => switch (cue) {
  Cue.tooDark => '画面偏暗，试着提高曝光',
  Cue.tooBright => '画面偏亮，降低曝光保留高光',
  _ => '保持手机水平，试着把地平线放在三分线上',
};

class FramingGuide {
  const FramingGuide({required this.selfie, this.mirrored = true});
  final bool mirrored;

  final bool selfie;
  double get targetWidth => selfie ? 0.42 : 0.24;
  Offset get targetCenter => Offset(0.5, selfie ? 0.43 : 0.36);
  Rect get outline => Rect.fromCenter(
    center: targetCenter,
    width: selfie ? 0.62 : 0.64,
    height: selfie ? 0.49 : 0.48,
  );

  // Bounds use the visible preview's coordinates, from 0 to 1.
  Cue evaluate(Rect? face) {
    if (face == null) return Cue.waiting;
    if (face.top < .015 && face.bottom > .95) return Cue.farther;
    if (face.top < .015) return Cue.showHead;
    if (face.left < 0 && face.right > 1) return Cue.farther;
    final dx = face.center.dx - targetCenter.dx;
    final dy = face.center.dy - targetCenter.dy;
    final horizontal = (selfie && mirrored ? -dx : dx) < 0
        ? Cue.left
        : Cue.right;
    if (dx.abs() > 0.11 && dx.abs() >= dy.abs()) {
      return horizontal;
    }
    if (dy.abs() > 0.105) return dy < 0 ? Cue.up : Cue.down;
    if (dx.abs() > 0.11) return horizontal;
    if (face.width > targetWidth * 1.55) return Cue.farther;
    if (face.width < targetWidth * 0.72) return Cue.closer;
    return Cue.ready;
  }

  // 先纠正取景，再提示可可靠判断的动作。无法辨认的姿势不做推断。
  Cue poseCue(
    Cue framing, {
    String? pose,
    BodyFraming? body,
    double? yaw,
    double? pitch,
  }) {
    if (framing != Cue.ready) return framing;
    if (pose == 'shoulder' && body?.squareShoulders == true) return Cue.side;
    if (pose == 'seated' && body?.handNearChin == false) return Cue.chin;
    if (pose == 'profile' && yaw != null) {
      if (yaw.abs() < 25) return Cue.turn;
      if (pitch != null && pitch < 5) return Cue.lift;
    }
    return framing;
  }

  double? automaticZoom(Rect face, double current, double maximum) {
    if (selfie || evaluate(face) != Cue.closer || face.width < 0.08) {
      return null;
    }
    final target = math.min(
      math.min(maximum, current * 1.35),
      current * targetWidth / face.width,
    );
    return target - current >= 0.08 ? target : null;
  }

  Cue evaluateBody(BodyFraming body, {required bool needsLegs}) {
    final x = body.centerX - 0.5;
    if (x.abs() > 0.13) {
      return (selfie && mirrored ? -x : x) < 0 ? Cue.left : Cue.right;
    }
    if (body.top < 0.045) {
      return body.bottom != null && body.bottom! > .95
          ? Cue.farther
          : Cue.showHead;
    }
    if (needsLegs && (body.bottom == null || body.bottom! > 0.95)) {
      return Cue.showFeet;
    }
    if (body.bottom != null &&
        body.bottom! - body.top < (needsLegs ? .55 : .42)) {
      return Cue.closer;
    }
    if (body.bottom != null && body.bottom! > 0.97) return Cue.down;
    if (body.top > (needsLegs ? 0.22 : 0.31)) return Cue.down;
    return Cue.ready;
  }
}

class BodyFraming {
  const BodyFraming({
    required this.centerX,
    required this.top,
    this.bottom,
    this.squareShoulders,
    this.handNearChin,
  });

  static BodyFraming? fromLandmarks({
    required List<Offset> shoulders,
    required List<Offset> hips,
    required List<Offset> ankles,
    Offset? head,
    List<Offset> wrists = const [],
    double aspect = 1,
  }) {
    if (shoulders.isEmpty || hips.isEmpty) return null;
    Offset center(List<Offset> pair) =>
        pair.reduce((a, b) => a + b) / pair.length.toDouble();
    final shoulder = center(shoulders);
    final hip = center(hips);
    final torso = hip.dy - shoulder.dy;
    if (torso < 0.07) return null;
    // 找不到脸时根据肩胯间距估计头顶，侧身也能得到构图提示。
    final top = head == null
        ? shoulder.dy - torso * 0.45
        : head.dy - torso * 0.28;
    final bottom = ankles.length < 2
        ? null
        : ankles.map((point) => point.dy).reduce(math.max) + torso * 0.11;
    // 只有双侧都可信时才判断动作。用躯干长度归一化，修正竖屏的宽高差。
    double distance(Offset a, Offset b) =>
        Offset((a.dx - b.dx) * aspect, a.dy - b.dy).distance;
    final chin = head?.translate(0, torso * .16);
    return BodyFraming(
      squareShoulders: shoulders.length == 2
          ? distance(shoulders.first, shoulders.last) > torso * .76
          : null,
      handNearChin: chin != null && wrists.length == 2
          ? wrists.any((p) => distance(p, chin) < torso * .38)
          : null,
      centerX: shoulder.dx * 0.6 + hip.dx * 0.4,
      top: top,
      bottom: bottom,
    );
  }

  final double centerX;
  final double top;
  final double? bottom;
  final bool? squareShoulders;
  final bool? handNearChin;
}

Rect coverInPreview(Rect bounds, Size source, Size viewport) {
  final scale = math.max(
    viewport.width / source.width,
    viewport.height / source.height,
  );
  final cropX = (source.width * scale - viewport.width) / 2;
  final cropY = (source.height * scale - viewport.height) / 2;
  return Rect.fromLTRB(
    (bounds.left * scale - cropX) / viewport.width,
    (bounds.top * scale - cropY) / viewport.height,
    (bounds.right * scale - cropX) / viewport.width,
    (bounds.bottom * scale - cropY) / viewport.height,
  );
}
