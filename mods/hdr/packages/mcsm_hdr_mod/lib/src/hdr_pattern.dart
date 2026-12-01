// The test patterns of the HDR setup, drawn as the renderer's picture is. A
// texture of half floats in extended sRGB goes into the window's surface as
// it is, and its values above paper white reach the display.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'exr.dart' show halfBits;

/// A logo's mask, one value from 0 to 1 a pixel, rows from the top.
class PatternMask {
  PatternMask(this.width, this.height, this.alpha);

  final int width, height;
  final Float32List alpha;

  /// Reads the mask of [region] of [image], whose logo is near black on
  /// black: its green times [gain], at most 1.
  static Future<PatternMask?> of(
    ui.Image image,
    Rect region, {
    double gain = 40,
  }) async {
    final data = await image.toByteData();
    if (data == null) return null;
    final x0 = (region.left * image.width).round();
    final y0 = (region.top * image.height).round();
    final w = (region.width * image.width).round();
    final h = (region.height * image.height).round();
    final alpha = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final g = data.getUint8(((y0 + y) * image.width + x0 + x) * 4 + 1);
        final a = g / 255 * gain;
        alpha[y * w + x] = a > 1 ? 1 : a;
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
        if (a >= 1 && logo == null) logo = at;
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
    final texture = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      width,
      height,
      format: gpu.PixelFormat.r16g16b16a16Float,
    )..overwrite(bytes);
    return texture.asImage();
  }
}

/// Paints [image] over the whole box, texel for texel scaled.
class PatternView extends StatelessWidget {
  const PatternView({super.key, required this.image});

  final ui.Image? image;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PatternPainter(image), size: Size.infinite);
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.image);

  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    final i = image;
    if (i == null) return;
    canvas.drawImageRect(
      i,
      Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_PatternPainter old) => !identical(old.image, image);
}
