// The parts that the screens of play draw from agents of the game's hidden
// UI scenes, an agent's selection box, picture and text, each where the
// scene shows the agent. An agent binding of PrismUI (UiAgentReader in
// mcsm_game) gives each agent's keys under the agent's own name: its place
// in shares of the view from its top left, the view heights one of its
// units covers, its selection box in its own units.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiScreen;

/// The view height of the UI cameras at depth 0, in UI units
/// (formats/telltale/engine-api/dialog.md).
const viewUnits = 10.795;

/// The characters of [a]'s text that its reveal shows: the share of the line
/// played times the Playback Speed, as the game's draw shows its quads
/// (formats/telltale/visual/text.md "Playback").
int revealedLength(BoundAgent a) {
  final r = (a.n('reveal', 1) * a.n('speed', 5)).clamp(0.0, 1.0);
  return (a.text.length * r).truncate();
}

/// One bound agent of a screen.
extension type const BoundAgent._((UiScreenContext, String) _a) {
  BoundAgent(UiScreenContext c, String name) : this._((c, name));

  UiScreenContext get c => _a.$1;
  String get name => _a.$2;

  double n(String key, [double fallback = 0]) => switch (c.value(name, key)) {
    final double d when !d.isNaN => d,
    _ => fallback,
  };

  /// Shown and not faded out.
  bool get shown => c.flag(name, 'shown') && alpha > 0;
  double get alpha => n('alpha', 1).clamp(0.0, 1.0);
  bool get rollover => c.flag(name, 'rollover');
  String get text => c.text(name, 'text');

  /// The text's font file, such as `GameplayDisplaySmall.font`, or
  /// [fallback] while none is bound.
  String font(String fallback) => switch (c.value(name, 'font')) {
    final String f when f.isNotEmpty => f,
    _ => fallback,
  };
  String? get texture => switch (c.value(name, 'texture')) {
    final String t => t,
    _ => null,
  };

  /// The text's colour, white when unbound.
  Color get color => Color(n('textColor', 0xFFFFFFFF).toInt());

  Size get _view => c.units.screen.size;

  /// Its place in the screen's pixels.
  Offset get at =>
      Offset(n('x', 0.5) * _view.width, n('y', 0.5) * _view.height);

  /// The screen's pixels that one of its units covers along x and y.
  double get unitX => n('sx') * _view.height;
  double get unitY => n('sy') * _view.height;

  /// Whether the agent has a selection box.
  bool get hasBox => c.value(name, 'bx0') != null;

  /// Its selection box in the screen's pixels, scaled by [sx] and [sy]
  /// about its centre; its place without a box.
  Rect box({double sx = 1, double sy = 1}) {
    final p = at;
    return Rect.fromCenter(
      center: Offset(
        p.dx + (n('bx0') + n('bx1')) / 2 * unitX,
        p.dy - (n('by0') + n('by1')) / 2 * unitY,
      ),
      width: (n('bx1') - n('bx0')) * unitX * sx,
      height: (n('by1') - n('by0')) * unitY * sy,
    );
  }
}

/// The alpha of a black fill that darkens a picture in Flutter as much as a
/// black fill of [alpha] darkens it in the renderer. The renderer blends in
/// linear light, and a value c becomes c (1 - alpha)^(1/2.2) in sRGB.
/// Flutter blends the sRGB values. [LOCAL Ep201 paused text at 164.2 s,
/// the shipped frame against the same frame without its fill]
double darkenAlpha(double alpha) =>
    1 - math.pow(1 - alpha.clamp(0.0, 1.0), 1 / 2.2).toDouble();

/// The alpha a black fill of [alpha] draws with in [c]: [darkenAlpha]
/// where the game's renderer blends its UI in linear light, else [alpha]
/// itself, as S1's renderer blends display values.
double fillAlpha(UiScreenContext c, double alpha) =>
    c.linearBlend ? darkenAlpha(alpha) : alpha.clamp(0.0, 1.0);

/// The alpha of a light picture, a white text or icon, that shows in
/// Flutter as bright over a dark scene as a picture of [alpha] shows in the
/// renderer. The renderer blends in linear light, where a value c at
/// [alpha] over black becomes c alpha^(1/2.2) in sRGB. A verb's label at
/// 0.19 shows as 0.47 [LOCAL Ep205 captures at 177.87 s without and with
/// the mod].
double lightenAlpha(double alpha) =>
    math.pow(alpha.clamp(0.0, 1.0), 1 / 2.2).toDouble();

/// The alpha a picture of [alpha] in the colour [argb] draws with. Where
/// the game's renderer blends its UI in [linear] light it is [lightenAlpha]
/// for a light colour and [darkenAlpha] for a dark one, else [alpha]
/// itself.
double blendAlpha(bool linear, double alpha, int argb) {
  if (!linear) return alpha.clamp(0.0, 1.0);
  final sum = (argb >> 16 & 0xff) + (argb >> 8 & 0xff) + (argb & 0xff);
  return sum >= 3 * 0x80 ? lightenAlpha(alpha) : darkenAlpha(alpha);
}

/// [image] drawn into [rect] at [alpha], nothing while it loads.
Widget pictureAt(Rect rect, ui.Image? image, {double alpha = 1}) =>
    Positioned.fromRect(
      rect: rect,
      child: Opacity(
        opacity: alpha,
        child: RawImage(image: image, fit: BoxFit.fill),
      ),
    );

/// The text of [a] laid out as its Text keys say, in the S2 font [font].
/// Its width wraps the lines at Text Width × 100 of the layout's pixels,
/// its alignment places them about its place and offset, and its Text Scale
/// and depth size them (formats/telltale/visual/text.md). With [reveal] the
/// first part of it shows, as the game reveals a subtitle. An agent with a
/// selection box anchors its text to the box's middle, top or bottom by its
/// vertical alignment, as both exes place a text (text.md "Placement").
/// [textScale] and [color] stand in for its Text Scale and Text Color, and
/// [lift] moves it that many units along the agent's y axis. The text fades
/// by its Text Alpha Multiply and its colour's alpha alone, the agent's
/// mesh by Render Constant Alpha and its material's (text.md "Visibility").
Widget boundText(
  BoundAgent a, {
  String font = 'GameplayBodySmall',
  int maxLines = 0,
  bool reveal = false,
  Color? color,
  Color shadow = const Color(0xCC000000),
  double shadowHeight = 2,
  bool background = true,
  double? textScale,
  double lift = 0,
}) {
  final ink = color ?? a.color;
  final view = a.c.units.screen.size;
  var text = a.text;
  if (reveal) text = text.substring(0, revealedLength(a));
  // Screen pixels per pixel of the text's reference screen (1080 lines, or
  // 600 for the crafting table's Create), at the text's scale and depth
  // (formats/s2/frame.md, a Screen text).
  final refH = a.n('refH', 1080);
  final px =
      view.height /
      (refH > 0 ? refH : 1080) *
      (textScale ?? a.n('textScale', 1)) *
      a.n('sy', 1 / viewUnits) *
      viewUnits;
  final width = a.n('width', 0) * 100;
  final align = switch (a.n('align', 2).toInt()) {
    1 => UiAlign.left,
    3 => UiAlign.right,
    _ => UiAlign.center,
  };
  final valign = a.n('valign', 2).toInt();
  final at = _textAnchor(a, valign, lift);
  // The text's box has its width about the anchor by the horizontal
  // alignment and its lines about the anchor by the vertical one.
  final w = width > 0 ? width * px : view.width;
  final left = switch (align) {
    UiAlign.left => at.dx,
    UiAlign.right => at.dx - w,
    UiAlign.center => at.dx - w / 2,
  };
  final fy = switch (valign) {
    1 => 0.0,
    3 => 1.0,
    _ => 0.5,
  };
  return Positioned(
    left: left,
    top: 0,
    width: w,
    height: view.height,
    child: CustomSingleChildLayout(
      delegate: _AtY(at.dy, fy, align.index / 2),
      child: Opacity(
        opacity: blendAlpha(
          a.c.linearBlend,
          a.n('textAlpha', 1),
          ink.toARGB32(),
        ),
        child: UiScale(
          px: px,
          child: UiText(
            text,
            style: UiTextStyle(
              font: font,
              color: ink,
              shadowColor: shadow,
              shadowHeight: shadowHeight,
              background: background ? _background(a) : const Color(0x00000000),
              // Min Width and Height are in units of 100 reference pixels.
              backgroundMin: Size(a.n('bgMinW') * 100, a.n('bgMinH') * 100),
              backgroundExtrude: Offset(a.n('bgExX', 2), a.n('bgExY', 2)),
            ),
            align: align,
            width: width > 0 ? width : null,
            maxLines: maxLines,
          ),
        ),
      ),
    ),
  );
}

/// The anchor of [a]'s text in the screen's pixels. The anchor is the
/// agent's place plus its Text Offset and, for a vertical alignment, the
/// snap to the middle, top or bottom of its selection box, both in the
/// agent's units through its axes, as both exes place a text
/// (formats/telltale/visual/text.md "Placement"). The glyphs do not turn
/// or mirror with the agent. S2's verb label, its agent turned half round
/// about y, is right of its icon and 0.03 units above its middle.
Offset _textAnchor(BoundAgent a, int valign, double lift) {
  final half = (a.n('by1') - a.n('by0')) / 2;
  final ox = a.n('ox');
  final oy =
      a.n('oy') +
      lift +
      (a.n('by0') + a.n('by1')) / 2 +
      switch (valign) {
        1 => half,
        3 => -half,
        _ => 0.0,
      };
  final c = a.c, h = c.units.screen.size.height;
  if (c.value(a.name, 'xx') case final double xx) {
    return a.at +
        Offset(ox * xx + oy * a.n('yx'), ox * a.n('xy') + oy * a.n('yy')) * h;
  }
  // An agent without its axes turns its offset with its roll.
  final roll = a.n('roll') * math.pi / 180;
  final x = ox * a.unitX, y = -oy * a.unitY;
  return a.at +
      Offset(
        x * math.cos(roll) + y * math.sin(roll),
        -x * math.sin(roll) + y * math.cos(roll),
      );
}

/// The colour of [a]'s Text Background, transparent without one. The
/// backgrounds are black fills ([fillAlpha]).
Color boundBackground(BoundAgent a) => _background(a);

Color _background(BoundAgent a) {
  final bg = a.n('bg', -1);
  if (bg < 0) return const Color(0x00000000);
  final c = Color(bg.toInt());
  return c.withValues(alpha: fillAlpha(a.c, c.a));
}

/// Places its child with the fraction [f] of its height at [y]. The
/// fraction [fx] of the room beside it goes to its left.
class _AtY extends SingleChildLayoutDelegate {
  const _AtY(this.y, this.f, this.fx);
  final double y, f, fx;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints(maxWidth: c.maxWidth);

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset((size.width - child.width) * fx, y - child.height * f);

  @override
  bool shouldRelayout(_AtY old) => old.y != y || old.f != f || old.fx != fx;
}

/// The children of a screen of play over the game's screen, with the
/// theme's scale set from the screen's height. The screen takes no input,
/// since the game's hidden scene takes the cursor's clicks and the keys.
Widget playStack(UiScreenContext c, List<Widget> children) => UiScale(
  px: c.units.screen.height / 1080,
  child: IgnorePointer(child: Stack(children: children)),
);

/// [child] at its own size with its point ([fx], [fy]) of its width and
/// height at [at], over the whole screen.
Widget placeAt(Offset at, double fx, double fy, Widget child) =>
    Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _PlaceAt(at, fx, fy),
        child: child,
      ),
    );

class _PlaceAt extends SingleChildLayoutDelegate {
  const _PlaceAt(this.at, this.fx, this.fy);
  final Offset at;
  final double fx, fy;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      at - Offset(child.width * fx, child.height * fy);

  @override
  bool shouldRelayout(_PlaceAt old) =>
      old.at != at || old.fx != fx || old.fy != fy;
}

/// Whether an item of [screen] shows. A menu or a popup that shows takes
/// the platform's pointer in place of the game's cursor, as the main menu
/// does.
bool anyShown(UiScreen screen) {
  for (final i in screen.items.values) {
    if (i.values['shown'] == true) return true;
  }
  return false;
}
