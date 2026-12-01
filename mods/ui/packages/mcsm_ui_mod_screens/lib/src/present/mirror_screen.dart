// A screen that mirrors one whole hidden UI scene: each agent that the
// scene draws, at the place, size, alpha and colour that PrismUI's mirror
// binding reads (UiSceneMirror in mcsm_game), meshes in S2's look and texts
// in S2's bitmap fonts laid out by the game's Text2 layout. The cards,
// credits and the end of episode are such screens.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../play/bound_parts.dart';
import '../play/play_assets.dart';
import '../play/scene_screen.dart';

/// The S2 font that draws a font of S1 or of a scene's own, by its file's
/// stem in lower case. S2's own fonts draw as themselves.
const _lookFonts = {
  'mojangbitmap_small': 'GameplayDisplaySmall',
  'mojangbitmap_medium': 'GameplayDisplayMedium',
  'mojangbitmap_large': 'GameplayDisplayLarge',
  'mojangbitmap_big': 'GameplayDisplayLarge',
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

/// Draws the text of the agent [a] in the S2 font [font], or returns null
/// for the mirror's own text.
typedef MirrorText = Widget? Function(BoundAgent a, String font);

/// The screen [c] that mirrors hidden UI scenes, one or more. [spec] gives
/// the meshes that S2 draws in place of the scenes' own, and those drawn as
/// the session's season has them. The item `scene` may hold `season`, the
/// overlay of a scene of S1. [text] may draw a text agent in its own way,
/// and the meshes of [hide] (stems in lower case) do not draw, nor the
/// items that [skip] gives true for.
Widget mirrorScreen(
  UiScreenContext c,
  SceneScreen spec, {
  MirrorText? text,
  Set<String> hide = const {},
  bool Function(String item, Map<String, Object?> v)? skip,
}) {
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
    linearBlend: c.linearBlend,
  );
  double number(Object? v) => v is double && !v.isNaN ? v : 0;
  // Each agent's mesh and text as entries of their own: (priority, draw
  // list, Render Layer, order, the item, whether the entry is the text).
  final drawn = <(double, double, double, int, UiItem, bool)>[];
  final names = <UiItem, String>{};
  var order = 0;
  for (final MapEntry(:key, :value) in s.items.entries) {
    final v = value.values;
    if (key == 'scene' || v['shown'] != true) continue;
    if (skip != null && skip(key, v)) continue;
    names[value] = key;
    final priority = number(v['priority']), layer = number(v['layer']);
    if (v['mesh'] case final String mesh
        when !hide.contains(PlayAssets.lowerOf(PlayAssets.stemOf(mesh)))) {
      drawn.add((priority, number(v['list']), layer, order++, value, false));
    }
    // Texts draw after the meshes of their layer: the credits over their
    // black fill, both in layer 0.
    if (v['font'] is String && v['text'] is String) {
      drawn.add((
        priority,
        number(v['textList']),
        layer,
        (1 << 20) + order++,
        value,
        true,
      ));
    }
  }
  // The renderer draws the UI scenes by their priority, a scene's view by
  // its draw lists (the blended list, After Post-Effects', After
  // Anti-Aliasing's) and a list's agents by Render Layer, in the scene's
  // order within one layer (formats/s2/frame.md "UI scene views").
  drawn.sort(
    (a, b) => a.$1 != b.$1
        ? a.$1.compareTo(b.$1)
        : a.$2 != b.$2
        ? a.$2.compareTo(b.$2)
        : a.$3 != b.$3
        ? a.$3.compareTo(b.$3)
        : a.$4 - b.$4,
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

  for (final (_, _, _, _, item, isText) in drawn) {
    final v = item.values;
    if (!isText) {
      run.add(v);
      continue;
    }
    flush();
    final a = BoundAgent(c, names[item]!);
    if (a.text.isNotEmpty && a.n('textAlpha', 1) > 0) {
      final f = lookFontOf(v['font']! as String);
      children.add(text?.call(a, f) ?? boundText(a, font: f, shadowHeight: 0));
    }
  }
  flush();
  return UiScale(
    px: c.units.screen.height / 1080,
    child: IgnorePointer(child: Stack(children: children)),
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
