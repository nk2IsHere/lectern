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
///
/// A screen whose meshes alone changed since the last build, such as a
/// card that a chore fades, keeps the widget of that build, and its
/// painters paint the values that the screen holds now.
Widget mirrorScreen(
  UiScreenContext c,
  SceneScreen spec, {
  MirrorText? text,
  Set<String> hide = const {},
  bool Function(String item, Map<String, Object?> v)? skip,
}) {
  final s = c.screen;
  final built = _built[s] ??= _MirrorBuilt(); // alloc: a screen's first build
  final shape = _shapeOf(s, built.version, hide, skip);
  if (built.holds(c, spec, shape)) {
    built
      ..version = s.version
      ..changed.tick();
    return built.widget!;
  }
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
            Listenable.merge([look.changed, own.changed, built.changed]),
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
  final w = UiScale(
    px: c.units.screen.height / 1080,
    child: IgnorePointer(child: Stack(children: children)),
  );
  built.keep(c, spec, shape, w);
  return w;
}

/// The widget that [mirrorScreen] built last for a screen of the replica,
/// with the inputs of that build.
final class _MirrorBuilt {
  Widget? widget;
  int version = -1, items = -1, shape = 0;
  Rect screen = Rect.zero;
  String? season;
  bool linear = false;
  SceneScreen? spec;
  Object? post, clock;

  /// Repaints the painters of [widget] with the screen's values now.
  final changed = UiTick();

  /// Whether [widget] draws [c]'s screen of [shape] as a build would.
  bool holds(UiScreenContext c, SceneScreen spec, int? shape) =>
      widget != null &&
      shape == this.shape &&
      c.screen.itemsVersion <= version &&
      c.units.screen == screen &&
      c.season == season &&
      c.linearBlend == linear &&
      identical(c.post, post) &&
      identical(c.clock, clock) &&
      _sameSpec(spec, this.spec!);

  void keep(UiScreenContext c, SceneScreen spec, int? shape, Widget w) {
    widget = w;
    version = c.screen.version;
    this.shape = shape ?? 0;
    screen = c.units.screen;
    season = c.season;
    linear = c.linearBlend;
    this.spec = spec;
    post = c.post;
    clock = c.clock;
  }

  static bool _sameSpec(SceneScreen a, SceneScreen b) =>
      identical(a, b) ||
      (a.name == b.name &&
          identical(a.meshes, b.meshes) &&
          identical(a.own, b.own) &&
          a.minLayer == b.minLayer &&
          a.maxLayer == b.maxLayer &&
          identical(a.rows, b.rows) &&
          identical(a.textures, b.textures) &&
          identical(a.ownParts, b.ownParts));
}

final _built = Expando<_MirrorBuilt>('mirror build');

/// A hash of what the build of [s] reads besides the meshes' values: the
/// items drawn, their draw order and mesh and which of them are texts. Null
/// when an item with a text changed since [since], which the build lays
/// out.
int? _shapeOf(
  UiScreen s,
  int since,
  Set<String> hide,
  bool Function(String item, Map<String, Object?> v)? skip,
) {
  var h = 17;
  for (final MapEntry(:key, :value) in s.items.entries) {
    final v = value.values;
    if (key == 'scene' || v['shown'] != true) continue;
    if (skip != null && skip(key, v)) continue;
    final isText = v['font'] is String && v['text'] is String;
    if (isText && value.version > since) return null;
    final mesh = v['mesh'];
    final drawn =
        mesh is String &&
        (hide.isEmpty ||
            !hide.contains(PlayAssets.lowerOf(PlayAssets.stemOf(mesh))));
    h = _mix(h, key.hashCode);
    h = _mix(h, drawn ? mesh.hashCode : 1);
    h = _mix(h, isText ? 3 : 2);
    h = _mix(h, v['priority'].hashCode);
    h = _mix(h, v['list'].hashCode);
    h = _mix(h, v['layer'].hashCode);
    h = _mix(h, v['textList'].hashCode);
  }
  return h;
}

int _mix(int h, int v) => (h * 31 + v) & 0x3fffffffffffffff;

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
