/// The orders of a drawing. A drawing is a list of 64-bit floats, an order and
/// its values one after the other. The comments give the values.
abstract final class DrawOp {
  /// The number of the text, the count of its bytes and the bytes in UTF-8, in
  /// whole words. A text has the same number from then on.
  static const text = 1;

  /// The number of the shape, that of the shape that is cut out of it or -1,
  /// the count of the words of its way and the way, as orders from [move] to
  /// [close].
  static const define = 2;

  /// Red, green, blue and opacity from 0 to 1, for the orders after it.
  static const colour = 3;

  /// Left, top, right, bottom, 1 for smooth edges.
  static const rect = 4;

  /// The two ends and the width.
  static const line = 5;

  /// The middle, the radius, the first angle, the way to the last one and the
  /// width.
  static const arc = 6;

  /// Begins a way.
  static const begin = 7;

  /// A place.
  static const move = 8, way = 9;

  /// Left, top, right, bottom of a box of the way.
  static const box = 10;
  static const close = 11;

  /// Fills the way, 1 for smooth edges.
  static const fill = 12;

  /// Draws along the way: the width, 1 for round ends, 1 for round corners.
  static const stroke = 13;

  /// The number of the shape, 1 for smooth edges.
  static const shape = 14;

  /// The text with the name of the picture, left, top, right, bottom, the same
  /// of the part of the picture as shares, 1 for sharp texels, 1 for smooth
  /// edges and the colour in the place of a missing picture.
  static const picture = 15;

  static const push = 16;

  /// To the right and down.
  static const shift = 17;

  /// The angle clockwise in radians.
  static const turn = 18;

  /// The factor.
  static const scale = 19;
  static const pop = 20;

  /// Places and lengths are pixels of the window from here on, or lengths of a
  /// view of 1080 lines again.
  static const pixels = 21, lengths = 22;

  // The orders below are laid out by Lectern as widgets of their own.

  /// The text, that of its font, the place, the shares of the width and of the
  /// height of the text that are before the place, its scale, the height of the
  /// shadow, the opacity over that of the colour, the width that wraps it or 0
  /// and the alignment in it.
  static const words = 23;

  /// The device, the code, 1 for the keys of a fight, the place and the height.
  static const button = 24;

  /// The text, that of the name of the icon or -1, the age, the seconds that
  /// are left, the middle of the note and the share of the game's own way that
  /// it comes from above.
  static const note = 25;

  /// The first order that is a widget.
  static const firstWidget = words;

  /// The count of the values of each order, for [text] and [define] those
  /// before their lists.
  static const counts = [
    0, 2, 3, 4, 5, 5, 6, 0, 2, 2, 4, 0, 1, 3, 2, 12, //
    0, 2, 1, 1, 0, 0, 0, 11, 6, 6,
  ];
}
