import 'draw_op.dart';

/// A way of lines that a drawing fills again and again. Make it once and keep
/// it, as Lectern keeps its own form of it from the first use on.
final class Shape {
  Shape() : without = null;

  // alloc-setup: a shape is made once
  /// [other] less the places that are in [without].
  Shape.without(Shape other, Shape this.without) {
    words.addAll(other.words);
  }

  final Shape? without;

  /// The orders of the way.
  final words = <double>[];

  void moveTo(double x, double y) => words.addAll([DrawOp.move + 0.0, x, y]);
  void lineTo(double x, double y) => words.addAll([DrawOp.way + 0.0, x, y]);
  void rect(double left, double top, double right, double bottom) =>
      words.addAll([DrawOp.box + 0.0, left, top, right, bottom]);
  void close() => words.add(DrawOp.close + 0.0);
}
