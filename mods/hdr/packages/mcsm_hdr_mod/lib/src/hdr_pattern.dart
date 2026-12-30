// The test patterns of the HDR setup, drawn as the renderer's picture is. A
// texture of half floats in extended sRGB goes into the window's surface as
// it is, and its values above paper white reach the display.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'hdr_curve.dart' show halfBits;

/// A logo's mask, one value from 0 to 1 a pixel, rows from the top.
class PatternMask {
  PatternMask(this.width, this.height, this.alpha);

  final int width, height;
  final Float32List alpha;

  /// Reads the mask of [region] of [image], each texel's alpha times its
  /// brightest channel scaled to reach 1. A logo's letter faces are then in
  /// the mask and their dark outlines are not.
  static Future<PatternMask?> of(ui.Image image, Rect region) async {
    final data = await image.toByteData();
    if (data == null) return null;
    final x0 = (region.left * image.width).round();
    final y0 = (region.top * image.height).round();
    final w = (region.width * image.width).round();
    final h = (region.height * image.height).round();
    final alpha = Float32List(w * h);
    var top = 0.0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final o = ((y0 + y) * image.width + x0 + x) * 4;
        final c = math.max(
          data.getUint8(o),
          math.max(data.getUint8(o + 1), data.getUint8(o + 2)),
        );
        final a = data.getUint8(o + 3) * c / (255 * 255);
        alpha[y * w + x] = a;
        if (a > top) top = a;
      }
    }
    if (top > 0) {
      for (var i = 0; i < alpha.length; i++) {
        alpha[i] /= top;
      }
    }
    return PatternMask(w, h, alpha);
  }

  /// Returns a pixel inside the logo and one of the field, as shares of the
  /// mask's width and height.
  (Offset, Offset) probes() {
    Offset? logo, field;
    final cx = width ~/ 2, cy = height ~/ 2;
    for (var r = 0; r < width && (logo == null || field == null); r++) {
      for (final (x, y) in [(cx + r, cy), (cx - r, cy), (cx, cy + r)]) {
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        final a = alpha[y * width + x];
        final at = Offset((x + 0.5) / width, (y + 0.5) / height);
        if (a >= 0.75 && logo == null) logo = at;
        if (a <= 0 && field == null) field = at;
      }
    }
    return (logo ?? const Offset(0.5, 0.5), field ?? const Offset(0.02, 0.02));
  }

  /// Returns the picture of the mask with the logo at the encoded value
  /// [logo] over a field at [field], as an image of half floats.
  ui.Image picture(double logo, double field) {
    final bytes = ByteData(width * height * 8);
    final one = halfBits(1);
    for (var i = 0; i < alpha.length; i++) {
      final a = alpha[i];
      final h = halfBits(field + (logo - field) * a);
      bytes
        ..setUint16(i * 8, h, Endian.host)
        ..setUint16(i * 8 + 2, h, Endian.host)
        ..setUint16(i * 8 + 4, h, Endian.host)
        ..setUint16(i * 8 + 6, one, Endian.host);
    }
    return halfImage(bytes, width, height);
  }
}

/// Returns a one-pixel image of the encoded value [v], as half floats.
ui.Image solidPicture(double v) {
  final h = halfBits(v);
  final bytes = ByteData(8)
    ..setUint16(0, h, Endian.host)
    ..setUint16(2, h, Endian.host)
    ..setUint16(4, h, Endian.host)
    ..setUint16(6, halfBits(1), Endian.host);
  return halfImage(bytes, 1, 1);
}

/// Makes the image of [bytes], half floats of [width] x [height] pixels. A test
/// without a GPU sets another way.
ui.Image Function(ByteData bytes, int width, int height) halfImage = _halfImage;

ui.Image _halfImage(ByteData bytes, int width, int height) {
  final texture = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    width,
    height,
    format: gpu.PixelFormat.r16g16b16a16Float,
  )..overwrite(bytes);
  return texture.asImage();
}

/// Returns the place of a [width] x [height] image in the middle of [box],
/// at the largest whole number of device pixels a texel that fits, or
/// scaled down to fit a box smaller than the image. [ratio] is the device
/// pixels a logical pixel.
Rect patternRect(Size box, double ratio, int width, int height) {
  final w = width.toDouble(), h = height.toDouble();
  final fit = math.min(box.width * ratio / w, box.height * ratio / h);
  final texel = (fit >= 1 ? fit.floorToDouble() : fit) / ratio;
  return Rect.fromLTWH(
    ((box.width - w * texel) / 2 * ratio).roundToDouble() / ratio,
    ((box.height - h * texel) / 2 * ratio).roundToDouble() / ratio,
    w * texel,
    h * texel,
  );
}

/// Paints [image] at its [patternRect] over [field] stretched to the box.
class PatternView extends StatelessWidget {
  const PatternView({super.key, required this.image, required this.field});

  final ui.Image? image;
  final ui.Image? field;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PatternPainter(
      image,
      field,
      MediaQuery.devicePixelRatioOf(context),
    ),
    size: Size.infinite,
  );
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.image, this.field, this.ratio);

  final ui.Image? image, field;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final i = image;
    if (i == null) return;
    final paint = Paint()..filterQuality = FilterQuality.low;
    if (field case final f?) {
      canvas.drawImageRect(
        f,
        const Rect.fromLTWH(0, 0, 1, 1),
        Offset.zero & size,
        paint,
      );
    }
    canvas.drawImageRect(
      i,
      Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
      patternRect(size, ratio, i.width, i.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PatternPainter old) =>
      !identical(old.image, image) ||
      !identical(old.field, field) ||
      old.ratio != ratio;
}
