// A mask of a texture drawn at two brightness values, which can lie beyond
// white. A texture of half floats in extended sRGB goes into the window's
// surface as it is, and its values above white reach the display.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_look/mcsm_look.dart' show halfBits;

import '../theme/ui_theme.dart';

/// A texture's mask, one value from 0 to 1 a pixel, rows from the top.
class BrightMask {
  BrightMask(this.width, this.height, this.alpha);

  final int width, height;
  final Float32List alpha;

  /// Reads the mask of [region] of [image], each texel's alpha times its
  /// brightest channel scaled to reach 1. A logo's letter faces are then in
  /// the mask and their dark outlines are not.
  static Future<BrightMask?> of(ui.Image image, Rect region) async {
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
    return BrightMask(w, h, alpha);
  }

  /// Returns a pixel inside the mask and one outside, as shares of its width
  /// and height.
  (Offset, Offset) probes() {
    Offset? inside, outside;
    final cx = width ~/ 2, cy = height ~/ 2;
    for (var r = 0; r < width && (inside == null || outside == null); r++) {
      for (final (x, y) in [(cx + r, cy), (cx - r, cy), (cx, cy + r)]) {
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        final a = alpha[y * width + x];
        final at = Offset((x + 0.5) / width, (y + 0.5) / height);
        if (a >= 0.75 && inside == null) inside = at;
        if (a <= 0 && outside == null) outside = at;
      }
    }
    return (
      inside ?? const Offset(0.5, 0.5),
      outside ?? const Offset(0.02, 0.02),
    );
  }

  /// Returns the half floats of the mask at the encoded value [mask] over a
  /// field at [field], four a pixel.
  ByteData halves(double mask, double field) {
    final bytes = ByteData(width * height * 8);
    final one = halfBits(1);
    for (var i = 0; i < alpha.length; i++) {
      final h = halfBits(field + (mask - field) * alpha[i]);
      bytes
        ..setUint16(i * 8, h, Endian.host)
        ..setUint16(i * 8 + 2, h, Endian.host)
        ..setUint16(i * 8 + 4, h, Endian.host)
        ..setUint16(i * 8 + 6, one, Endian.host);
    }
    return bytes;
  }
}

/// Returns the half floats of one pixel of the encoded value [v].
ByteData solidHalves(double v) {
  final h = halfBits(v);
  return ByteData(8)
    ..setUint16(0, h, Endian.host)
    ..setUint16(2, h, Endian.host)
    ..setUint16(4, h, Endian.host)
    ..setUint16(6, halfBits(1), Endian.host);
}

/// Returns the place of a [width] x [height] image in the middle of [box],
/// at the largest whole number of device pixels a texel that fits, or
/// scaled down to fit a box smaller than the image. [ratio] is the device
/// pixels a unit of the box.
Rect maskRect(Size box, double ratio, int width, int height) {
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

/// Draws the mask of [region] of the texture [name] at the brightness [mask]
/// over [field], both encoded as sRGB with 1 for white.
class ModBrightMask extends StatefulWidget {
  const ModBrightMask({
    super.key,
    required this.name,
    required this.region,
    required this.mask,
    required this.field,
  });

  final String name;
  final Rect region;
  final double mask, field;

  /// Makes an image of half floats, four a pixel, for Lectern's window. The
  /// widget draws nothing without it.
  static ui.Image Function(ByteData halves, int width, int height)? makeImage;

  /// Gets a point of the window inside the mask and one outside with their
  /// values, once a mask is on the screen, for checks of the window's surface.
  static void Function(Offset mask, Offset field, double at, double under)?
  onShown;

  @override
  State<ModBrightMask> createState() => _ModBrightMaskState();
}

class _ModBrightMaskState extends State<ModBrightMask> {
  BrightMask? _mask;
  (String, Rect)? _asked;
  ui.Image? _image, _field;
  (double, double)? _drawn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void didUpdateWidget(ModBrightMask old) {
    super.didUpdateWidget(old);
    _read();
  }

  @override
  void dispose() {
    _image?.dispose();
    _field?.dispose();
    super.dispose();
  }

  void _read() {
    final of = (widget.name, widget.region);
    if (_asked == of) return;
    _asked = of;
    UiTheme.of(context).assets.loadImage(widget.name).then((i) async {
      if (i == null) return;
      final m = await BrightMask.of(i, widget.region);
      if (!mounted || _asked != of) return;
      setState(() {
        _mask = m;
        _drawn = null;
      });
    });
  }

  /// Makes the images again when the values change.
  void _make(BrightMask m) {
    final values = (widget.mask, widget.field);
    final make = ModBrightMask.makeImage;
    if (_drawn == values || make == null) return;
    _drawn = values;
    _image?.dispose();
    _field?.dispose();
    _image = make(m.halves(widget.mask, widget.field), m.width, m.height);
    _field = make(solidHalves(widget.field), 1, 1);
    if (ModBrightMask.onShown case final shown?) _showLater(m, shown);
  }

  void _showLater(
    BrightMask m,
    void Function(Offset, Offset, double, double) shown,
  ) {
    final (mask, field) = (widget.mask, widget.field);
    Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final (inside, outside) = m.probes();
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final r = maskRect(box.size, ratio, m.width, m.height);
      Offset at(Offset share) => box.localToGlobal(
        r.topLeft + Offset(share.dx * r.width, share.dy * r.height),
      );
      shown(at(inside), at(outside), mask, field);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_mask case final m?) _make(m);
    return CustomPaint(
      painter: _MaskPainter(
        _image,
        _field,
        MediaQuery.devicePixelRatioOf(context),
      ),
      size: Size.infinite,
    );
  }
}

class _MaskPainter extends CustomPainter {
  _MaskPainter(this.image, this.field, this.ratio);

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
      maskRect(size, ratio, i.width, i.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_MaskPainter old) =>
      !identical(old.image, image) ||
      !identical(old.field, field) ||
      old.ratio != ratio;
}
