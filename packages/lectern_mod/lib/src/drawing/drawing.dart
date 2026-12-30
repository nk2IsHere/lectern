import 'package:prismarine_programs/program.dart' show ProgramArea;

import 'draw_op.dart';
import 'shape.dart';
import 'words.dart';

/// An input of the game's own controls, which stands for the one that the
/// player set in its place.
enum InputDevice { key, mouse, pad }

/// The side to which the lines of a text with a width go.
enum TextSide { left, middle, right }

/// Draws a screen. Lectern gives the same object for each frame, and it is only
/// good inside of the call.
///
/// Places and lengths count in a view of 1080 lines, [width] wide, from the
/// upper left. A colour is a number such as `0xB0FFFFFF`, with the opacity
/// first, and stays for everything after it.
final class Drawing {
  final _to = WordWriter(DrawOp.text + 0.0);
  final _shapes = <Shape, int>{};
  int _depth = 0;
  bool _way = false, _inPixels = false;
  final _missing = <String>{};

  /// The width of the view, 1920 in a window of 16 to 9.
  double get width => pixelWidth / scale;

  /// The size of the view in pixels of the window.
  double pixelWidth = 1920, pixelHeight = 1080;

  /// The pixels of a length of 1.
  double get scale => pixelHeight / 1080;

  /// Whether the player used a pad last.
  bool pad = false;

  /// The clock of the game in seconds, NaN in a scene without one.
  double time = 0;

  bool _again = false;

  /// Asks for the next frame too when no value has changed. A drawing that moves
  /// by itself calls it in each of its frames.
  void again() => _again = true;

  /// Whether the look of the game has no picture [name]. False until Lectern
  /// looked for it, which it does as the drawing first uses it.
  bool lacks(String name) => _missing.contains(name);

  // The colour.

  /// Takes a colour with its opacity in the first two digits.
  void colour(int argb) => mix(
    (argb >> 16 & 0xff) / 255,
    (argb >> 8 & 0xff) / 255,
    (argb & 0xff) / 255,
    (argb >> 24 & 0xff) / 255,
  );

  /// Takes a colour without the first two digits at an [opacity] of 0 to 1.
  void shade(int rgb, double opacity) => mix(
    (rgb >> 16 & 0xff) / 255,
    (rgb >> 8 & 0xff) / 255,
    (rgb & 0xff) / 255,
    opacity,
  );

  /// Takes a colour by its shares of 0 to 1.
  void mix(double red, double green, double blue, [double opacity = 1]) => _to
    ..room(5)
    ..add(DrawOp.colour + 0.0)
    ..add(red)
    ..add(green)
    ..add(blue)
    ..add(opacity);

  // Shapes.

  void rect(
    double left,
    double top,
    double right,
    double bottom, {
    bool smooth = true,
  }) => _to
    ..room(6)
    ..add(DrawOp.rect + 0.0)
    ..add(left)
    ..add(top)
    ..add(right)
    ..add(bottom)
    ..add(smooth ? 1 : 0);

  void line(double x0, double y0, double x1, double y1, double width) => _to
    ..room(6)
    ..add(DrawOp.line + 0.0)
    ..add(x0)
    ..add(y0)
    ..add(x1)
    ..add(y1)
    ..add(width);

  /// A part of a circle of [radius] around the place, from the angle [from] on,
  /// clockwise from the right, by [sweep].
  void arc(
    double x,
    double y,
    double radius,
    double from,
    double sweep,
    double width,
  ) => _to
    ..room(7)
    ..add(DrawOp.arc + 0.0)
    ..add(x)
    ..add(y)
    ..add(radius)
    ..add(from)
    ..add(sweep)
    ..add(width);

  /// Begins a way of lines that is new in this frame. [fill] and [stroke] draw
  /// it, also one after the other. Use a [Shape] for one that stays.
  void begin() {
    _way = true;
    _to
      ..room(1)
      ..add(DrawOp.begin + 0.0);
  }

  void moveTo(double x, double y) => _place(DrawOp.move, x, y);
  void lineTo(double x, double y) => _place(DrawOp.way, x, y);

  void _place(int order, double x, double y) {
    _needsWay();
    _to
      ..room(3)
      ..add(order.toDouble())
      ..add(x)
      ..add(y);
  }

  void close() => _alone(DrawOp.close);

  void fill({bool smooth = true}) {
    _needsWay();
    _to
      ..room(2)
      ..add(DrawOp.fill + 0.0)
      ..add(smooth ? 1 : 0);
  }

  void stroke(
    double width, {
    bool roundEnds = false,
    bool roundCorners = false,
  }) {
    _needsWay();
    _to
      ..room(4)
      ..add(DrawOp.stroke + 0.0)
      ..add(width)
      ..add(roundEnds ? 1 : 0)
      ..add(roundCorners ? 1 : 0);
  }

  void _needsWay() {
    if (!_way) throw StateError('A way begins with begin().');
  }

  void shape(Shape shape, {bool smooth = true}) {
    final n = _numberOf(shape);
    _to
      ..room(3)
      ..add(DrawOp.shape + 0.0)
      ..add(n)
      ..add(smooth ? 1 : 0);
  }

  double _numberOf(Shape s) => (_shapes[s] ?? _define(s)).toDouble();

  // alloc-cold: the first use of a shape
  int _define(Shape s) {
    final cut = s.without == null ? -1.0 : _numberOf(s.without!);
    final n = _shapes[s] = _shapes.length;
    _to
      ..room(4 + s.words.length)
      ..add(DrawOp.define + 0.0)
      ..add(n.toDouble())
      ..add(cut)
      ..add(s.words.length.toDouble());
    s.words.forEach(_to.add);
    return n;
  }

  /// Draws the picture [name] of the game's look in the box. [u0] to [v1] are
  /// the part of it, as shares from its upper left. The colour tints it, white
  /// leaves it as it is. With [sharp] its texels stay squares. A picture that
  /// the look does not have leaves the box in the colour [missing].
  void picture(
    String name,
    double left,
    double top,
    double right,
    double bottom, {
    double u0 = 0,
    double v0 = 0,
    double u1 = 1,
    double v1 = 1,
    bool sharp = true,
    bool smooth = false,
    int missing = 0,
  }) {
    final n = _to.numberOf(name);
    _to
      ..room(13)
      ..add(DrawOp.picture + 0.0)
      ..add(n)
      ..add(left)
      ..add(top)
      ..add(right)
      ..add(bottom)
      ..add(u0)
      ..add(v0)
      ..add(u1)
      ..add(v1)
      ..add(sharp ? 1 : 0)
      ..add(smooth ? 1 : 0)
      ..add(missing.toDouble());
  }

  // Groups.

  /// Keeps the place, the turn and the scale until [pop].
  void push() {
    _depth++;
    _alone(DrawOp.push);
  }

  void shift(double x, double y) => _to
    ..room(3)
    ..add(DrawOp.shift + 0.0)
    ..add(x)
    ..add(y);

  /// Turns what comes after it by [angle], clockwise in radians.
  void turn(double angle) => _one(DrawOp.turn, angle);
  void resize(double factor) => _one(DrawOp.scale, factor);

  void pop() {
    if (_depth == 0) throw StateError('A pop without its push.');
    _depth--;
    _alone(DrawOp.pop);
  }

  /// Whether places and lengths are pixels of the window.
  bool get inPixels => _inPixels;
  set inPixels(bool on) {
    if (on == _inPixels) return;
    if (_depth != 0) throw StateError('A change of the lengths in a group.');
    _inPixels = on;
    _alone(on ? DrawOp.pixels : DrawOp.lengths);
  }

  // Texts and buttons.

  /// Writes [text] in the font [font] of the game. [x] and [y] are the place of
  /// the point of the text that is the shares [ax] and [ay] of its size away
  /// from its upper left. A text with a [wrap] breaks its lines at that width.
  /// It cannot be in a group.
  void text(
    String text,
    double x,
    double y, {
    String font = 'GameplayBodyMedium',
    double ax = 0,
    double ay = 0,
    double size = 1,
    double shadow = 0,
    double opacity = 1,
    double wrap = 0,
    TextSide side = TextSide.middle,
  }) {
    _alongside();
    final n = _to.numberOf(text), f = _to.numberOf(font);
    _to
      ..room(12)
      ..add(DrawOp.words + 0.0)
      ..add(n)
      ..add(f)
      ..add(x)
      ..add(y)
      ..add(ax)
      ..add(ay)
      ..add(size)
      ..add(shadow)
      ..add(opacity)
      ..add(wrap)
      ..add(side.index.toDouble());
  }

  /// Draws the input that the player has set for the game's input [code] of
  /// [device], a key, a button of the mouse or of the pad in its own style,
  /// [height] high from the place on. It draws nothing for an input that the
  /// player took away.
  void button(
    InputDevice device,
    int code,
    double x,
    double y, {
    double height = 44,
    bool fight = false,
  }) {
    _alongside();
    _to
      ..room(7)
      ..add(DrawOp.button + 0.0)
      ..add(device.index.toDouble())
      ..add(code.toDouble())
      ..add(fight ? 1 : 0)
      ..add(x)
      ..add(y)
      ..add(height);
  }

  // alloc-cold: a text with the name of an input, which a mod keeps
  /// Returns letters for a text that shows the name of an input as [button]
  /// draws it, such as `Left Click`.
  static String label(InputDevice device, int code, {bool fight = false}) =>
      '\uE000${device.name[0]}${fight ? 'f' : 'g'}$code\uE001';

  /// Draws a note as the game's own are, with [text] and the picture [icon]. It
  /// comes in by its [age] in seconds and goes with the seconds that are [left].
  /// [middle] is the line of its middle, and [way] the share of the way that the
  /// game's notes come from above.
  void note(
    String text, {
    String? icon,
    required double age,
    required double left,
    double middle = 200,
    double way = 1,
  }) {
    _alongside();
    final n = _to.numberOf(text), i = icon == null ? -1.0 : _to.numberOf(icon);
    _to
      ..room(7)
      ..add(DrawOp.note + 0.0)
      ..add(n)
      ..add(i)
      ..add(age)
      ..add(left)
      ..add(middle)
      ..add(way);
  }

  void _alongside() {
    if (_depth != 0) throw StateError('A text or a button in a group.');
    _way = false;
  }

  void _alone(int order) => _to
    ..room(1)
    ..add(order.toDouble());

  void _one(int order, double value) => _to
    ..room(2)
    ..add(order.toDouble())
    ..add(value);
}

// Lectern's side of the call, which the part [Player] does for the mod.

/// Begins [d] in [area]. With [anew] both sides forget the texts and shapes.
void beginDrawing(Drawing d, ProgramArea area, {required bool anew}) {
  if (anew) {
    d._to.forget();
    d._shapes.clear();
  }
  d
    .._depth = 0
    .._way = false
    .._inPixels = false
    .._again = false
    .._to.begin(area)
    .._to.room(1)
    // The flag of [Drawing.again], known at the end.
    .._to.add(0);
}

/// The pictures that the look does not have, which Lectern fills.
Set<String> missingOf(Drawing d) => d._missing;

void endDrawing(Drawing d, ProgramArea area) {
  if (d._depth != 0) throw StateError('A push without its pop.');
  d._to.end();
  area.floats[0] = d._again ? 1 : 0;
}
