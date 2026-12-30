// The canvas of a drawing that a mod's program made.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:lectern_mod/host.dart';

import '../theme/ui_assets.dart';

/// Draws the runs of a mod's drawings. It keeps its paints, its ways and the
/// mod's shapes from frame to frame.
final class DrawingBrush {
  DrawingBrush(this.names, {required this.arrived, required this.missing});

  final DrawnNames names;

  /// Called when a picture arrived that was asked for.
  final void Function() arrived;

  /// Called with the name of a picture that the look does not have.
  final void Function(String name) missing;

  UiAssets? _assets;
  final _asked = <String>{};

  /// The pictures come from [a] from now on.
  set assets(UiAssets a) {
    if (identical(a, _assets)) return;
    _assets = a;
    _asked.clear();
  }

  final _fill = Paint();
  final _line = Paint()..style = PaintingStyle.stroke;
  final _image = Paint();
  final _way = Path();
  Color _colour = const Color(0xffffffff);

  final _shapes = <Path>[];
  int _version = -1;

  /// Draws the run [part] of [list], whose lengths are [scale] pixels.
  void draw(Canvas canvas, DrawnList list, DrawnPart part, double scale) {
    final w = list.words;
    var pixels = part.inPixels;
    final c = part.colour;
    _take(c[0], c[1], c[2], c[3]);
    final depth = canvas.getSaveCount();
    if (!pixels) _toLengths(canvas, scale);
    for (var at = part.from; at < part.to; at = DrawnList.after(w, at)) {
      switch (w[at].toInt()) {
        case DrawOp.colour:
          _take(w[at + 1], w[at + 2], w[at + 3], w[at + 4]);
        case DrawOp.rect:
          canvas.drawRect(
            _box(w, at + 1),
            _fill
              ..isAntiAlias = w[at + 5] != 0
              ..color = _colour,
          );
        case DrawOp.line:
          canvas.drawLine(
            Offset(w[at + 1], w[at + 2]),
            Offset(w[at + 3], w[at + 4]),
            _along(w[at + 5]),
          );
        case DrawOp.arc:
          canvas.drawArc(
            Rect.fromCircle(
              center: Offset(w[at + 1], w[at + 2]),
              radius: w[at + 3],
            ),
            w[at + 4],
            w[at + 5],
            false,
            _along(w[at + 6]),
          );
        case DrawOp.begin:
          _way.reset();
        case >= DrawOp.move && <= DrawOp.close:
          _step(_way, w, at);
        case DrawOp.fill:
          canvas.drawPath(
            _way,
            _fill
              ..isAntiAlias = w[at + 1] != 0
              ..color = _colour,
          );
        case DrawOp.stroke:
          canvas.drawPath(
            _way,
            _along(w[at + 1])
              ..strokeCap = w[at + 2] != 0 ? StrokeCap.round : StrokeCap.butt
              ..strokeJoin = w[at + 3] != 0
                  ? StrokeJoin.round
                  : StrokeJoin.miter,
          );
        case DrawOp.shape:
          canvas.drawPath(
            _shape(w[at + 1].toInt()),
            _fill
              ..isAntiAlias = w[at + 2] != 0
              ..color = _colour,
          );
        case DrawOp.picture:
          _picture(canvas, w, at);
        case DrawOp.push:
          canvas.save();
        case DrawOp.shift:
          canvas.translate(w[at + 1], w[at + 2]);
        case DrawOp.turn:
          canvas.rotate(w[at + 1]);
        case DrawOp.scale:
          canvas.scale(w[at + 1]);
        case DrawOp.pop:
          canvas.restore();
        case DrawOp.pixels:
          if (!pixels) canvas.restore();
          pixels = true;
        case DrawOp.lengths:
          if (pixels) _toLengths(canvas, scale);
          pixels = false;
      }
    }
    canvas.restoreToCount(depth);
  }

  static void _toLengths(Canvas canvas, double scale) => canvas
    ..save()
    ..scale(scale);

  void _take(double r, double g, double b, double a) =>
      // alloc: Flutter takes a colour as an object
      _colour = Color.from(alpha: a, red: r, green: g, blue: b);

  // alloc: Flutter takes a box as an object
  static Rect _box(Float64List w, int at) =>
      Rect.fromLTRB(w[at], w[at + 1], w[at + 2], w[at + 3]);

  Paint _along(double width) => _line
    ..strokeCap = StrokeCap.butt
    ..strokeJoin = StrokeJoin.miter
    ..strokeWidth = width
    ..color = _colour;

  static void _step(Path to, Float64List w, int at) {
    switch (w[at].toInt()) {
      case DrawOp.move:
        to.moveTo(w[at + 1], w[at + 2]);
      case DrawOp.way:
        to.lineTo(w[at + 1], w[at + 2]);
      case DrawOp.box:
        to.addRect(_box(w, at + 1));
      case DrawOp.close:
        to.close();
    }
  }

  Path _shape(int n) {
    if (_version != names.version) {
      _version = names.version;
      _shapes.clear();
    }
    while (_shapes.length <= n) {
      _shapes.add(_made(names.shapes[_shapes.length]));
    }
    return _shapes[n];
  }

  // alloc-cold: the first use of a shape
  Path _made(DrawnShape s) {
    final path = Path();
    for (var at = 0; at < s.words.length; at = DrawnList.after(s.words, at)) {
      _step(path, s.words, at);
    }
    return s.without < 0
        ? path
        : Path.combine(PathOperation.difference, path, _shape(s.without));
  }

  void _picture(Canvas canvas, Float64List w, int at) {
    final name = names.texts[w[at + 1].toInt()];
    final image = _assets?.image(name);
    if (image == null) {
      if (_asked.add(name)) _load(name);
      final instead = w[at + 12].toInt();
      if (instead == 0) return;
      canvas.drawRect(
        _box(w, at + 2),
        _fill
          ..isAntiAlias = true
          // alloc: a picture that is not there
          ..color = Color(instead),
      );
      return;
    }
    final wide = image.width.toDouble(), high = image.height.toDouble();
    final c = _colour, white = c.r == 1 && c.g == 1 && c.b == 1;
    canvas.drawImageRect(
      image,
      // alloc: Flutter takes a box as an object
      Rect.fromLTRB(
        w[at + 6] * wide,
        w[at + 7] * high,
        wide * w[at + 8],
        w[at + 9] * high,
      ),
      _box(w, at + 2),
      _image
        ..filterQuality = w[at + 10] != 0
            ? FilterQuality.none
            : FilterQuality.medium
        ..isAntiAlias = w[at + 11] != 0
        ..color = white ? c : const Color(0xffffffff)
        ..colorFilter = white ? null : _tint(c),
    );
  }

  Color? _tinted;
  late ColorFilter _filter;

  ColorFilter _tint(Color c) {
    if (c == _tinted) return _filter;
    _tinted = c;
    // alloc: a tint that changes
    return _filter = ColorFilter.mode(c, BlendMode.modulate);
  }

  // alloc-cold: the first use of a picture
  void _load(String name) {
    final from = _assets;
    from?.loadImage(name).then((ui.Image? i) {
      if (!identical(from, _assets)) return;
      i == null ? missing(name) : arrived();
    });
  }
}

/// Draws one run of a drawing. The object stays while the drawing changes, and
/// [repaint] draws it again.
final class DrawingPainter extends CustomPainter {
  DrawingPainter(this.brush, this.list, this.index, {super.repaint});

  final DrawingBrush brush;
  final DrawnList list;

  /// The place of the run in [list].
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || index >= list.count) return;
    brush.draw(canvas, list, list[index], size.height / 1080);
  }

  @override
  bool shouldRepaint(DrawingPainter old) =>
      old.brush != brush || old.list != list || old.index != index;
}
