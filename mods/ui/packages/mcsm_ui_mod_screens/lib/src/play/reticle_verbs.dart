// S1's reticle in S2's look, drawn from the hidden ui_reticle scene of S1.
// The cursor and the line to the verbs keep S1's own meshes at S1's sizes,
// the cross being S2's picture too. Each verb draws as S2's verb at the
// place of S1's verb button, which the player's cursor must reach to pick
// it [LOCAL S1 Reticle.lua, Reticle_OnMouseLDown]: S2's pill and its icon
// of the verb's preset or text, the text in S2's font beside the icon.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiScreen;

import '../present/mirror_screen.dart';
import 'bound_parts.dart';
import 'play_assets.dart';
import 'scene_screen.dart';

/// S1's verb buttons of the mouse and the pad, by direction
/// [LOCAL S1 Reticle.lua, kDefaultButtonAgentNames].
const _verbs = [
  'ui_reticle_icon1',
  'ui_reticle_icon2',
  'ui_reticle_icon3',
  'ui_reticle_icon4',
];

/// S1's face buttons, the parent of each verb button at its place, which
/// S1's Reticle.lua shows with each verb and gives its mesh on a pad, where
/// the mouse takes the mesh away [LOCAL S1 Reticle.lua,
/// kDefaultReticleAgentNames, setupVerbIcons, OnSetInputMode].
const _faceButtons = [
  'ui_reticle_expandDefaultFacebutton1',
  'ui_reticle_expandDefaultFacebutton2',
  'ui_reticle_expandDefaultFacebutton3',
  'ui_reticle_expandDefaultFacebutton4',
];

/// The S2 icon of an S1 verb preset, the hand for the rest
/// [LOCAL S2 ReticleVerb.lua, the verb presets].
const _icons = {
  'Examine': 'ui_icon_eye',
  'Look At': 'ui_icon_eye',
  'Talk To': 'ui_icon_talk',
  'Kick': 'ui_icon_kick',
  'Punch': 'ui_icon_punch',
};

/// Returns the S2 icon of the S1 verb [verb], its preset or the text of a verb
/// without one, such as `Look at` or `Examine Cauldron`.
@visibleForTesting
String verbIcon(Object? verb) {
  if (_icons[verb] case final icon?) return icon;
  if (verb is! String) return 'ui_icon_hand';
  // alloc: once per text of a verb
  return _textIcons[verb] ??= _textIcon(verb.toLowerCase());
}

final _textIcons = <String, String>{};

// alloc-cold: once per text of a verb
String _textIcon(String text) {
  for (final MapEntry(:key, :value) in _icons.entries) {
    if (text.startsWith(key.toLowerCase())) return value;
  }
  return 'ui_icon_hand';
}

/// The meshes of S1's reticle that keep S1's shape and size: the cross and
/// the line from it to the verbs, and the action cursor with its ring and
/// trigger prompt, which S1's scene picks show in place of the cross.
const _ownMeshes = {
  'ui_reticle_cursordefault',
  'ui_reticle_expand',
  'ui_reticle_cursoraction',
  'ui_reticle_expandaction',
  'ui_reticle_actiontriggerright',
};

/// S1's action reticle in the order that the mirror binding reads its
/// scene, drawn while shown.
const _actionAgents = [
  'ui_reticle_actionTriggerRight',
  'ui_reticle_expandAction',
  'ui_reticle_cursorAction',
];

/// The mesh of S2's verb pill and icon, the verb text's font and scale,
/// the text's start from the icon along the pill and its middle above the
/// icon's, in units [LOCAL S2 ui_reticle.scene, ui_reticle_icon.prop].
const _verbMesh = 'ui_reticle_icon.d3dmesh';
const _verbPill = 'ui_reticle_verbBackingRight';
const _verbFont = 'GameplayBodyMedium';
const _verbScale = 0.85, _verbTextAt = 0.75, _verbTextUp = 0.03;

/// S2's face button, the parent of S2's verb at the verb's place, its
/// button beside the verb's icon [LOCAL S2 ui_reticle.scene,
/// ui_reticle_expandDefaultFacebutton.d3dmesh].
const _faceMesh = 'ui_reticle_expandDefaultFacebutton.d3dmesh';

/// The texture keys of S2's verb mesh's pill and icon.
const _pillKey = 'tex.$_verbPill', _iconKey = 'tex.ui_icon_default';

/// The three looks of S2's verb, its text's colour, its shadow's colour
/// and its pill's colour (the pill material's runtime Diffuse Color). A
/// verb not yet selected keeps the scene's white text on a pill of black
/// at 0.7, a selected one takes black text on a white shadow and a white
/// pill and a deselected one grey text on a black shadow and a black pill
/// [LOCAL S2 ui_reticle_expandDefaultShowMouse.chore,
/// ui_reticle_iconSelect.chore, ui_reticle_iconDeselect.chore,
/// ui_reticle_icon.prop, Ep202 at 157.87 s].
enum _VerbText {
  initial(Color(0xFFFFFFFF), Color(0xB3000000), 0xB3000000),
  selected(Color(0xFF000000), Color(0xFFFFFFFF), 0xFFFFFFFF),
  deselected(Color(0xFF9C9C9C), Color(0xFF000000), 0xFF000000);

  const _VerbText(this.color, this.shadow, this.pill);
  final Color color, shadow;
  final int pill;
}

/// The look of S1's verb button of values [v] in S2's states: S1's select
/// chore turns its text yellow and its deselect chore white, where the
/// scene starts it at 0xFFDEDEE0 [LOCAL S1 ui_reticle_iconSelect.chore,
/// ui_reticle_iconDeselect.chore].
_VerbText _verbText(Map<String, Object?> v) => switch (v['textColor']) {
  final double c when (c.toInt() & 0xFF) < 0xA0 => _VerbText.selected,
  final double c when c.toInt() == 0xFFFFFFFF => _VerbText.deselected,
  _ => _VerbText.initial,
};

/// The textures of S1's reticle in S2's look, for the kit to load.
const reticleVerbTextures = [
  _verbPill,
  'ui_icon_hand',
  'ui_icon_eye',
  'ui_icon_talk',
];

const _spec = SceneScreen('reticle', own: _ownMeshes);
const _s2 = SceneScreen('reticle');

/// The widget of the screen `reticle` for a session of S1. While the
/// noun, the verbs and the scene item hold, the widget of the last build
/// stays and its painter paints the cursor's values that the screen holds
/// now.
Widget reticleOfOwnVerbs(UiScreenContext c) {
  final built = _built[c.screen] ??= _ReticleBuilt(); // alloc: first build
  if (built.holds(c)) {
    built
      ..version = c.screen.version
      ..changed.tick();
    return built.widget!;
  }
  final s2 = c.season;
  final children = <Widget>[];
  if (s2 != null) {
    final look = PlayAssets.of([s2]);
    final season = c.text('scene', 'season');
    final own = PlayAssets.of([
      '${s2.substring(0, s2.lastIndexOf('/'))}/$season',
    ]);
    children.add(
      Positioned.fill(
        child: CustomPaint(
          painter: _ReticlePainter(
            c,
            SceneScreenPainter(
              screen: c.screen,
              spec: _spec,
              look: look,
              own: own,
            ),
            SceneScreenPainter(
              screen: c.screen,
              spec: _s2,
              look: look,
              own: look,
            ),
            Listenable.merge([look.changed, own.changed, built.changed]),
          ),
        ),
      ),
    );
  }
  final noun = BoundAgent(c, 'ui_reticle_textNoun');
  if (noun.shown && noun.text.isNotEmpty) {
    children.add(
      boundText(
        noun,
        font: lookFontOf(noun.font('pexico_medium.font')),
        shadowHeight: 0,
      ),
    );
  }
  for (final name in _verbs) {
    final v = BoundAgent(c, name);
    if (!v.shown || v.text.isEmpty) continue;
    final (dx, dy) = _pillAxis(c, name);
    final view = c.units.screen.size;
    final at =
        v.at +
        Offset(dx, dy) * (_verbTextAt * view.height) -
        Offset(0, _verbTextUp * v.n('sy') * view.height);
    final right = dx >= 0;
    children.add(
      placeAt(
        at,
        right ? 0 : 1,
        0.5,
        Opacity(
          opacity: (v.alpha * v.n('matAlpha', 1) * v.n('textAlpha', 1)).clamp(
            0.0,
            1.0,
          ),
          child: UiScale(
            px: view.height / 1080 * _verbScale * v.n('sy') * viewUnits,
            child: _verbLabel(
              v.text,
              _verbText(c.screen.items[name]?.values ?? const {}),
              right ? UiAlign.left : UiAlign.right,
            ),
          ),
        ),
      ),
    );
  }
  final w = UiScale(
    px: c.units.screen.height / 1080,
    child: IgnorePointer(child: Stack(children: children)),
  );
  built.keep(c, w);
  return w;
}

/// The widget that [reticleOfOwnVerbs] built last for a screen of the
/// replica, with the inputs of that build.
final class _ReticleBuilt {
  Widget? widget;
  int version = -1;
  Rect screen = Rect.zero;
  String? season;
  Object? post, clock;

  /// Repaints the painter of [widget] with the screen's values now.
  final changed = UiTick();

  bool holds(UiScreenContext c) {
    final s = c.screen;
    if (widget == null ||
        s.itemsVersion > version ||
        c.units.screen != screen ||
        c.season != season ||
        !identical(c.post, post) ||
        !identical(c.clock, clock) ||
        _changed(s, 'scene') ||
        _changed(s, 'ui_reticle_textNoun')) {
      return false;
    }
    for (final name in _verbs) {
      if (_changed(s, name)) return false;
    }
    return true;
  }

  bool _changed(UiScreen s, String item) {
    final i = s.items[item];
    return i != null && i.version > version;
  }

  void keep(UiScreenContext c, Widget w) {
    widget = w;
    version = c.screen.version;
    screen = c.units.screen;
    season = c.season;
    post = c.post;
    clock = c.clock;
  }
}

final _built = Expando<_ReticleBuilt>('reticle build');

/// The screen direction of S1's verb pill of [name], in view heights per
/// unit: the agent's x axis, along which S1's pill runs from its button.
(double, double) _pillAxis(UiScreenContext c, String name) {
  final xx = c.value(name, 'xx'), xy = c.value(name, 'xy');
  if (xx is double && xy is double) return (xx, xy);
  final sx = c.number(name, 'sx');
  final roll = c.number(name, 'roll');
  return roll.abs() > 90 ? (-sx, 0.0) : (sx, 0.0);
}

/// S1's line and cursor as S1 draws them and each verb as S2's.
class _ReticlePainter extends CustomPainter {
  _ReticlePainter(this.c, this.ownPainter, this.lookPainter, Listenable repaint)
    : version = c.screen.version,
      super(repaint: repaint);

  final UiScreenContext c;

  /// The [UiScreen.version] of the screen when the painter was made.
  final int version;
  final SceneScreenPainter ownPainter, lookPainter;

  /// The values that draw each verb as S2's, kept between frames.
  static final _verbValues = [
    for (var i = 0; i < _verbs.length; i++) <String, Object?>{},
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = c.screen;
    if (!s.open) return;
    _drawOwn(canvas, size, 'ui_reticle_expandDefault');
    for (var i = 0; i < _verbs.length; i++) {
      final v = s.items[_verbs[i]]?.values;
      if (v == null || v['shown'] != true) continue;
      if (v['text'] is! String || (v['text']! as String).isEmpty) continue;
      // The pill in the colour of the verb's state, then the icon as its
      // texture draws it.
      final look = _asLookVerb(_verbValues[i], v, i);
      final icon = look[_iconKey];
      look
        ..[_iconKey] = ''
        ..['tint'] = _verbText(v).pill.toDouble();
      lookPainter.drawAgent(canvas, size, look);
      look
        ..[_iconKey] = icon
        ..[_pillKey] = ''
        ..remove('tint');
      lookPainter.drawAgent(canvas, size, look);
      // On a pad, the verb's face button as S2's beside the icon. The
      // prompt art gives it the look of the pad in use.
      final f = s.items[_faceButtons[i]]?.values;
      if (f == null || f['shown'] != true || f['mesh'] is! String) continue;
      if ((f['mesh']! as String).isEmpty) continue;
      look
        ..remove(_iconKey)
        ..remove(_pillKey)
        ..['mesh'] = _faceMesh
        ..['texture'] = f['texture']
        ..['alpha'] = f['alpha']
        ..['matAlpha'] = f['matAlpha'];
      for (final MapEntry(:key, :value) in f.entries) {
        if (key.startsWith('tex.')) look[key] = value;
      }
      lookPainter.drawAgent(canvas, size, look);
    }
    _drawOwn(canvas, size, 'ui_reticle_cursorDefault');
    for (var i = 0; i < _actionAgents.length; i++) {
      _drawOwn(canvas, size, _actionAgents[i]);
    }
  }

  void _drawOwn(Canvas canvas, Size size, String name) {
    final v = c.screen.items[name]?.values;
    if (v != null && v['shown'] == true) ownPainter.drawAgent(canvas, size, v);
  }

  /// Fills [out] with S1's verb button [v] as S2's verb [i], S2's mesh at
  /// its own size. S2's pill runs along its mesh's -x and S1's along +x, so
  /// the mesh is mirrored along x and kept upright, as S2 turns its verbs on
  /// the left half round about y [LOCAL S2
  /// ui_reticle_expandDefaultShowMouseQ2.chore, ui_reticle_iconParent].
  Map<String, Object?> _asLookVerb(
    Map<String, Object?> out,
    Map<String, Object?> v,
    int i,
  ) {
    double neg(Object? d) => d is double ? -d : 0;
    final preset = c.value('verbs', _verbs[i]);
    out
      ..clear()
      ..['x'] = v['x']
      ..['y'] = v['y']
      ..['sx'] = v['sx']
      ..['sy'] = v['sy']
      ..['roll'] = (v['roll'] is double ? v['roll']! as double : 0.0) + 180
      ..['alpha'] = v['alpha']
      ..['matAlpha'] = v['matAlpha']
      ..['uvV'] = v['uvV']
      ..['mesh'] = _verbMesh
      ..['texture'] = _verbPill
      ..[_iconKey] = verbIcon(preset);
    if (v['xx'] is double) {
      // The view's y grows downwards: an upright agent's y axis has a
      // negative yy.
      final upright = v['yy'] is double && (v['yy']! as double) <= 0;
      out
        ..['roll'] = v['roll']
        ..['xx'] = neg(v['xx'])
        ..['xy'] = neg(v['xy'])
        ..['yx'] = upright ? v['yx'] : neg(v['yx'])
        ..['yy'] = upright ? v['yy'] : neg(v['yy']);
    }
    return out;
  }

  @override
  bool shouldRepaint(_ReticlePainter old) =>
      !identical(old.c.screen, c.screen) || old.version != version;
}

/// The verb's Text Shadow Height in font pixels [LOCAL S2
/// ui_reticle_icon.prop].
const _verbShadowHeight = 6.0;

/// A verb's text in S2's font and [look].
Widget _verbLabel(String text, _VerbText look, UiAlign align) => UiText(
  text,
  style: UiTextStyle(
    font: _verbFont,
    color: look.color,
    shadowColor: look.shadow,
    shadowHeight: _verbShadowHeight,
  ),
  align: align,
);

/// The label of S2's own verb [a] in [font], its text with the game's drop
/// shadow in its Text Shadow Color and Height. Null for another text of the
/// reticle.
Widget? verbLabelOf(BoundAgent a, String font) {
  if (!_verbs.contains(a.name)) return null;
  final shadow = a.c.value(a.name, 'textShadow');
  return boundText(
    a,
    font: font,
    shadow: shadow is double ? Color(shadow.toInt()) : _VerbText.initial.shadow,
    shadowHeight: _verbShadowHeight,
  );
}
