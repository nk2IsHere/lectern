import 'dart:typed_data';

import 'package:prismarine_programs/program.dart' show ProgramArea;

import 'draw_op.dart';
import 'words.dart';

/// The shape with the way in [words], less the shape with the number [without]
/// or -1.
typedef DrawnShape = ({Float64List words, int without});

/// The texts and shapes that the drawings of a mod use by their numbers.
final class DrawnNames {
  final texts = <String>[];
  final shapes = <DrawnShape>[];

  /// Counts the times that both sides forgot them.
  int version = 0;

  void clear() {
    texts.clear();
    shapes.clear();
    version++;
  }
}

/// A part of a drawing: a run of orders for a canvas, or one that is a widget.
/// Lectern keeps the object for the next drawing.
final class DrawnPart {
  /// The first word and the one after the last.
  int from = 0, to = 0;

  bool isWidget = false;

  /// Whether places are pixels where the part begins.
  bool inPixels = false;

  /// The colour where the part begins.
  final colour = Float64List(4);
}

/// Lectern's copy of a drawing, whose memory it keeps from frame to frame.
final class DrawnList {
  Float64List words = Float64List(256);
  int length = 0;
  final _parts = <DrawnPart>[];

  /// The count of the parts in use.
  int count = 0;

  /// Whether the drawing asks for the next frame.
  bool again = false;

  /// Whether the drawing has a shape, a picture or a text and not only their
  /// colours and places.
  bool paints = false;

  DrawnPart operator [](int i) => _parts[i];

  void clear() {
    length = count = 0;
    again = paints = false;
  }

  /// Copies the drawing in [area] and puts its new texts and shapes into
  /// [names]. Throws a [FormatException] for a list that no [names] or order
  /// fits, which only a mod without `Drawing` can send.
  void take(ProgramArea area, DrawnNames names) {
    clear();
    final all = area.used >> 3;
    if (all == 0) return;
    // alloc: a longer drawing than before
    if (words.length < all) words = Float64List(all * 2);
    words.setRange(0, all, area.floats);
    again = words[0] != 0;
    final counts = DrawOp.counts;
    var at = 1, start = 1;
    var pixels = false, red = 0.0, green = 0.0, blue = 0.0, opacity = 1.0;
    var part = _next(1, pixels, red, green, blue, opacity);
    while (at < all) {
      final order = words[at].toInt();
      if (order <= 0 || order >= counts.length) _wrong(order, at);
      final end = at + 1 + counts[order];
      if (end > all) _wrong(order, at);
      switch (order) {
        case DrawOp.text:
          start = end + ((words[at + 2].toInt() + 7) >> 3);
          if (start > all) _wrong(order, at);
          names.texts.add(textAt(words, end, words[at + 2].toInt()));
          at = start;
          continue;
        case DrawOp.define:
          start = end + words[at + 3].toInt();
          if (start > all) _wrong(order, at);
          _shape(names, end, start, words[at + 2].toInt());
          at = start;
          continue;
        case DrawOp.colour:
          red = words[at + 1];
          green = words[at + 2];
          blue = words[at + 3];
          opacity = words[at + 4];
        case DrawOp.pixels:
          pixels = true;
        case DrawOp.lengths:
          pixels = false;
        case DrawOp.rect ||
            DrawOp.line ||
            DrawOp.arc ||
            DrawOp.fill ||
            DrawOp.stroke:
          paints = true;
        case DrawOp.shape:
          _check(words[at + 1], names.shapes.length, order, at);
          paints = true;
        case DrawOp.picture || DrawOp.words || DrawOp.note:
          _check(words[at + 1], names.texts.length, order, at);
          paints = true;
        case DrawOp.button:
          paints = true;
      }
      if (order >= DrawOp.firstWidget) {
        part.to = at;
        part = _next(at, pixels, red, green, blue, opacity)
          ..isWidget = true
          ..to = end;
        part = _next(end, pixels, red, green, blue, opacity);
      }
      at = end;
    }
    part.to = all;
    length = all;
  }

  DrawnPart _next(int at, bool pixels, double r, double g, double b, double a) {
    // alloc: more parts than before
    if (_parts.length == count) _parts.add(DrawnPart());
    return _parts[count++]
      ..from = at
      ..to = at
      ..isWidget = false
      ..inPixels = pixels
      ..colour[0] = r
      ..colour[1] = g
      ..colour[2] = b
      ..colour[3] = a;
  }

  // alloc-cold: the first use of a shape
  void _shape(DrawnNames names, int from, int to, int without) {
    if (without >= names.shapes.length) _wrong(DrawOp.define, from);
    names.shapes.add((
      words: Float64List.sublistView(words, from, to).sublist(0),
      without: without,
    ));
  }

  void _check(double number, int count, int order, int at) {
    if (!(number >= 0 && number < count)) _wrong(order, at);
  }

  // alloc-cold: a broken list
  Never _wrong(int order, int at) {
    clear();
    throw FormatException('The drawing has no order $order at $at.');
  }

  /// The word after the order at [at] with its values.
  static int after(Float64List words, int at) {
    final order = words[at].toInt(), end = at + 1 + DrawOp.counts[order];
    return switch (order) {
      DrawOp.text => end + ((words[at + 2].toInt() + 7) >> 3),
      DrawOp.define => end + words[at + 3].toInt(),
      _ => end,
    };
  }
}
