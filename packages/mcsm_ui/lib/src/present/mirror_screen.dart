// A screen that mirrors one whole hidden UI scene: each agent that the
// scene draws, at the place, size, alpha and colour that PrismUI's mirror
// binding reads (UiSceneMirror in mcsm_game), meshes in S2's look and texts
// in S2's bitmap fonts laid out by the game's Text2 layout. The cards,
// credits and the end of episode are such screens.
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../game/ui_layer.dart';
import '../play/bound_parts.dart' show placeAt;
import '../play/play_assets.dart';
import '../play/scene_screen.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';

/// The view height of the UI cameras at depth 0, in UI units
/// (formats/telltale/engine-api/dialog.md).
const _viewUnits = 10.795;

/// The S2 font that draws a font of S1 or of a scene's own, by its file's
/// stem in lower case. S2's own fonts draw as themselves.
const _lookFonts = {
  'mojangbitmap_small': 'GameplayDisplaySmall',
  'mojangbitmap_medium': 'GameplayDisplayMedium',
  'mojangbitmap_large': 'GameplayDisplayLarge',
  'pexico_small': 'GameplayBodySmall',
  'pexico_medium': 'GameplayBodyMedium',
  'pexico_large': 'GameplayBodyLarge',
};

/// The S2 font of the font file [file], such as `GameplayDisplayMedium`.
String lookFontOf(String file) {
  final dot = file.lastIndexOf('.');
  final stem = dot < 0 ? file : file.substring(0, dot);
  return _lookFonts[stem.toLowerCase()] ??
      (stem.startsWith('Gameplay') || stem.startsWith('Menu')
          ? stem
          : 'GameplayBodySmall');
}

/// The screen [c] that mirrors hidden UI scenes, one or more. [spec] gives
/// the meshes that S2 draws in place of the scenes' own, and those drawn as
/// the session's season has them. The item `scene` may hold `season`, the
/// overlay of a scene of S1.
Widget mirrorScreen(UiScreenContext c, SceneScreen spec) {
  final s = c.screen;
  final s2 = c.season;
  final look = PlayAssets.of(s2 == null ? const [] : [s2]);
  final season = c.text('scene', 'season');
  final own = season.isEmpty || s2 == null
      ? look
      : PlayAssets.of(['${s2.substring(0, s2.lastIndexOf('/'))}/$season']);
  final painter = SceneScreenPainter(
    screen: s,
    spec: spec,
    look: look,
    own: own,
  );
  double number(Object? v) => v is double && !v.isNaN ? v : 0;
  final drawn = <(double, double, int, UiItem)>[];
  var order = 0;
  for (final MapEntry(:key, :value) in s.items.entries) {
    final v = value.values;
    if (key == 'scene' || v['shown'] != true) continue;
    // Texts draw after the meshes of their layer: the credits over their
    // black fill, both in layer 0.
    final text = v['font'] is String ? 1 << 20 : 0;
    drawn.add((
      number(v['priority']),
      number(v['layer']),
      text + order++,
      value,
    ));
  }
  // The renderer draws the UI scenes by their priority and a scene's
  // blended agents by Render Layer, in the scene's order within one layer.
  drawn.sort(
    (a, b) => a.$1 != b.$1
        ? a.$1.compareTo(b.$1)
        : a.$2 != b.$2
        ? a.$2.compareTo(b.$2)
        : a.$3 - b.$3,
  );
  final children = <Widget>[];
  var run = <Map<String, Object?>>[];
  void flush() {
    if (run.isEmpty) return;
    children.add(
      Positioned.fill(
        child: CustomPaint(
          painter: _Run(
            painter,
            run,
            Listenable.merge([look.changed, own.changed]),
          ),
        ),
      ),
    );
    run = [];
  }

  for (final (_, _, _, item) in drawn) {
    final v = item.values;
    if (v['mesh'] is String) run.add(v);
    if (v['font'] is String && v['text'] is String) {
      flush();
      if (_text(c.units.screen.size, v) case final w?) children.add(w);
    }
  }
  flush();
  return UiScale(
    px: c.units.screen.height / 1080,
    child: IgnorePointer(child: Stack(children: children)),
  );
}

/// The text agent [v] at its place over a screen of [size], or null while
/// it has nothing to show.
Widget? _text(Size size, Map<String, Object?> v) {
  final text = v['text']! as String;
  double n(String k, double fallback) => switch (v[k]) {
    final double d when !d.isNaN => d,
    _ => fallback,
  };
  final alpha = (n('alpha', 1) * n('matAlpha', 1)).clamp(0.0, 1.0).toDouble();
  final perUnit = n('sy', 0);
  if (text.isEmpty || alpha <= 0 || perUnit <= 0) return null;
  final h = size.height;
  final scale = n('textScale', 1) * perUnit * _viewUnits;
  final align = switch (n('align', 2).toInt()) {
    1 => UiAlign.left,
    3 => UiAlign.right,
    _ => UiAlign.center,
  };
  final width = n('width', 0);
  final at = Offset(
    n('x', 0.5) * size.width + n('ox', 0) * perUnit * h,
    n('y', 0.5) * h - n('oy', 0) * perUnit * h,
  );
  final fy = switch (n('valign', 2).toInt()) {
    1 => 0.0,
    3 => 1.0,
    _ => 0.5,
  };
  return placeAt(
    at,
    align.index / 2,
    fy,
    Opacity(
      opacity: alpha,
      child: UiScale(
        px: h / 1080 * scale,
        child: UiText(
          text,
          style: UiTextStyle(
            font: lookFontOf(v['font']! as String),
            color: Color(n('textColor', 0xFFFFFFFF).toInt()),
          ),
          align: align,
          // The Text2 layout wraps at Text Width × 100 of its pixels.
          width: width > 0 ? width * 100 : null,
        ),
      ),
    ),
  );
}

/// A run of mesh agents drawn one after another.
class _Run extends CustomPainter {
  _Run(this.painter, this.items, Listenable repaint) : super(repaint: repaint);

  final SceneScreenPainter painter;
  final List<Map<String, Object?>> items;

  @override
  void paint(Canvas canvas, Size size) {
    for (final v in items) {
      painter.drawAgent(canvas, size, v);
    }
  }

  @override
  bool shouldRepaint(_Run old) => true;
}
