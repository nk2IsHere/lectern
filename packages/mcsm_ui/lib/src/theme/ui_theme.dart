// The kit a screen reads through its context. It holds the season's assets,
// the UI sounds and the scale of the 16:9 view the UI lays out in.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'ui_assets.dart';
import 'ui_sounds.dart';

/// The S2 season's assets and the sounds of the UI, which every widget of
/// the theme reads.
final class UiKit {
  UiKit(this.assets, {UiSounds? sounds, this.ownButtons = false})
    : sounds = sounds ?? UiSounds.silent;

  /// A kit without files and without sound.
  UiKit.empty()
    : assets = UiAssets.empty(),
      sounds = UiSounds.silent,
      ownButtons = false;

  final UiAssets assets;
  final UiSounds sounds;

  /// The list buttons are our own kit's, whose stone fills the button's
  /// box. S2's stone has a margin inside it.
  final bool ownButtons;
}

/// Provides [kit] to the widgets below.
class UiTheme extends InheritedWidget {
  const UiTheme({super.key, required this.kit, required super.child});

  final UiKit kit;

  static UiKit of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiTheme>()?.kit ?? _empty;
  static final _empty = UiKit.empty();

  @override
  bool updateShouldNotify(UiTheme old) => old.kit != kit;
}

/// Logical pixels per reference pixel. The S2 UI is measured at 1080 lines
/// of its 16:9 view. [width] and [height] are the view's size in reference
/// pixels.
class UiScale extends InheritedWidget {
  const UiScale({
    super.key,
    required this.px,
    this.width = uiReferenceWidth,
    this.height = uiReferenceHeight,
    required super.child,
  });

  final double px;
  final double width, height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiScale>()?.px ?? 1;

  /// The width of the view in reference pixels.
  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiScale>()?.width ??
      uiReferenceWidth;

  /// The height of the view in reference pixels.
  static double heightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiScale>()?.height ??
      uiReferenceHeight;

  @override
  bool updateShouldNotify(UiScale old) =>
      old.px != px || old.width != width || old.height != height;
}

/// The height of the S2 UI's reference view in pixels.
const uiReferenceHeight = 1080.0;

/// The width of the S2 UI's reference view in pixels.
const uiReferenceWidth = 1920.0;

/// Lays out [child] in the largest 16:9 view centred in the space, as the
/// game letterboxes its view, with [UiScale] set for it. [background] fills
/// the whole space behind it. With [fill] the view is the whole space at the
/// same scale, as wide or as high as the space is.
class UiView extends StatelessWidget {
  const UiView({
    super.key,
    required this.child,
    this.background,
    this.fill = false,
  });

  final Widget child;
  final Widget? background;
  final bool fill;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final s = math.min(w / uiReferenceWidth, h / uiReferenceHeight);
      final vw = fill ? w : uiReferenceWidth * s;
      final vh = fill ? h : uiReferenceHeight * s;
      return Stack(
        children: [
          if (background case final b?) Positioned.fill(child: b),
          Positioned(
            left: (w - vw) / 2,
            top: (h - vh) / 2,
            width: vw,
            height: vh,
            child: UiScale(px: s, width: vw / s, height: vh / s, child: child),
          ),
        ],
      );
    },
  );
}

/// A child placed at [left], [top] (reference pixels) in a [UiView]'s view
/// with its own size.
class UiAt extends StatelessWidget {
  const UiAt({
    super.key,
    this.left,
    this.top,
    this.right,
    this.bottom,
    required this.child,
  });

  final double? left, top, right, bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    // A place on a whole device pixel keeps the texels' edges sharp on a
    // screen of several device pixels per logical pixel. At one, the place
    // stays the layout's own, as the exe places it.
    double? p(double? v) => v == null
        ? null
        : dpr <= 1
        ? v * px
        : (v * px * dpr).round() / dpr;
    return Positioned(
      left: p(left),
      top: p(top),
      right: p(right),
      bottom: p(bottom),
      child: child,
    );
  }
}

/// The menus' spacing in reference pixels: the one margin of every page
/// from the view's left and right edges, and the steps between parts.
abstract final class UiSpace {
  static const margin = 146.0;
  static const small = 8.0, medium = 16.0, large = 24.0, wide = 48.0;
}

/// The menus' shades, each a fade from a dark colour to clear along a
/// smooth curve with soft ends, which shows no edge where the shade ends.
abstract final class UiShade {
  /// The steps of the curve between two stops.
  static const _steps = 10;

  /// The colours of a fade from [dark] to clear, [dark] up to [hold] of the
  /// way. Pair them with [stops] of the same [hold].
  static List<Color> colors(Color dark, {double hold = 0}) => [
    if (hold > 0) dark,
    for (var i = 0; i <= _steps; i++)
      dark.withValues(alpha: dark.a * _falloff(i / _steps)),
  ];

  /// The stops of [colors] from 0 to 1.
  static List<double> stops({double hold = 0}) => [
    if (hold > 0) 0,
    for (var i = 0; i <= _steps; i++) hold + (1 - hold) * i / _steps,
  ];

  /// The colours of a shade that darkens the backdrop under a menu's
  /// texts. It is lighter than [colors] of [dark], at [dimPeak] of its alpha,
  /// held over a fifth of [hold] and fading along a long tail. Pair them with
  /// [dimStops] of the same [hold].
  static List<Color> dim(Color dark, {double hold = 0}) => [
    if (hold > 0) dark.withValues(alpha: dark.a * dimPeak),
    for (var i = 0; i <= _steps; i++)
      dark.withValues(alpha: dark.a * dimPeak * _tail(i / _steps)),
  ];

  /// The stops of [dim] from 0 to 1.
  static List<double> dimStops({double hold = 0}) =>
      stops(hold: hold * _dimHold);

  /// The share of a shade's alpha that [dim] keeps.
  static const dimPeak = 0.65;
  static const _dimHold = 0.2;

  /// The share of the dark colour left at [u] of the fade, 1 at its start
  /// and 0 at its end, with no slope at either end.
  static double _falloff(double u) => 1 - u * u * (3 - 2 * u);

  /// A falloff that leaves the start at once and fades out over a long
  /// tail, with no slope at its end.
  static double _tail(double u) => (1 - u) * (1 - u) * (1 - u * 0.4);
}

/// The UI's motions in time, such as a notification flying in. Captures
/// turn them off: a capture draws only the frames at its times, and a
/// motion that starts at one of them would be caught at its start.
abstract final class UiMotion {
  static bool enabled = true;

  /// [d], or no time while motions are off.
  static Duration of(Duration d) => enabled ? d : Duration.zero;
}
