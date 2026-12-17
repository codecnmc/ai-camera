import 'dart:math' as math;
import 'package:image/image.dart' as image;

// 与 beauty.frag 使用同一肤色权重、边缘权重和调色公式。
class PhotoBeauty {
  const PhotoBeauty({this.smooth = 0, this.brighten = 0, this.rosy = 0});
  final double smooth;
  final double brighten;
  final double rosy;
  bool get enabled => smooth > 0 || brighten > 0 || rosy > 0;

  static double _step(double a, double b, double value) {
    final t = ((value - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double skinWeight(double r, double g, double b) {
    final cb = .5 - .168736 * r - .331264 * g + .5 * b;
    final cr = .5 + .5 * r - .418688 * g - .081312 * b;
    return _step(.28, .34, cb) *
        (1 - _step(.49, .54, cb)) *
        _step(.51, .55, cr) *
        (1 - _step(.70, .76, cr)) *
        _step(.06, .15, r);
  }

  void apply(image.Image photo) {
    if (!enabled) return;
    final source = smooth > 0 ? image.Image.from(photo) : photo;
    final radius = math.max(
      1,
      (math.min(photo.width, photo.height) / 600).round(),
    );
    for (final pixel in photo) {
      final original = source.getPixel(pixel.x, pixel.y);
      final r = original.r / 255, g = original.g / 255, b = original.b / 255;
      final mask = skinWeight(r, g, b);
      if (mask < .001) continue;
      var rr = r, gg = g, bb = b;
      if (smooth > 0) {
        var ar = 0.0, ag = 0.0, ab = 0.0, total = 0.0;
        var contrast = 0.0;
        for (var y = -1; y <= 1; y++) {
          for (var x = -1; x <= 1; x++) {
            final sample = source.getPixel(
              (pixel.x + x * radius).clamp(0, photo.width - 1),
              (pixel.y + y * radius).clamp(0, photo.height - 1),
            );
            final sr = sample.r / 255, sg = sample.g / 255, sb = sample.b / 255;
            final distance =
                (sr - r) * (sr - r) + (sg - g) * (sg - g) + (sb - b) * (sb - b);
            contrast = math.max(contrast, distance);
            final weight =
                math.exp(-distance * 48) * (x != 0 && y != 0 ? .65 : 1);
            ar += sr * weight;
            ag += sg * weight;
            ab += sb * weight;
            total += weight;
          }
        }
        // 发丝、下颌线等高反差边界减少平滑，避免肤色外溢。
        final mix =
            smooth.clamp(0, 1) * mask * .85 * (1 - _step(.035, .16, contrast));
        rr += (ar / total - rr) * mix;
        gg += (ag / total - gg) * mix;
        bb += (ab / total - bb) * mix;
      }
      final lift = brighten.clamp(0, 1) * mask * .24;
      rr += (1 - rr) * lift;
      gg += (1 - gg) * lift;
      bb += (1 - bb) * lift;
      final tint = rosy.clamp(0, 1) * mask;
      rr += tint * .075;
      gg -= tint * .022;
      bb += tint * .012;
      pixel.setRgb(
        (rr * 255).clamp(0, 255),
        (gg * 255).clamp(0, 255),
        (bb * 255).clamp(0, 255),
      );
    }
  }
}
