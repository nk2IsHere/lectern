// S1's reticle in S2's look, drawn from the hidden ui_reticle scene of S1.
// The cursor and the line to the verbs keep S1's own meshes at S1's sizes,
// the cross being S2's picture too. Each verb draws as S2's verb at the
// place of S1's verb button, which the player's cursor must reach to pick
// it [LOCAL S1 Reticle.lua, Reticle_OnMouseLDown]: S2's pill and its icon
// of the verb's preset, the text in S2's font beside the icon.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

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

/// The S2 icon of an S1 verb preset, the hand for the rest
/// [LOCAL S2 ReticleVerb.lua, the verb presets].
const _icons = {
  'Examine': 'ui_icon_eye',
  'Look At': 'ui_icon_eye',
  'Talk To': 'ui_icon_talk',
  'Kick': 'ui_icon_kick',
  'Punch': 'ui_icon_punch',
};

/// The meshes of S1's reticle that keep S1's shape and size: the cross and
/// the line from it to the verbs.
const _ownMeshes = {'ui_reticle_cursordefault', 'ui_reticle_expand'};

/// S2's verb: the mesh of its pill and icon, its text's font, scale and
/// colour and the text's start from the icon along the pill, in units
/// [LOCAL S2 ui_reticle.scene, ui_reticle_icon1 to 4].
const _verbMesh = 'ui_reticle_icon.d3dmesh';
const _verbPill = 'ui_reticle_verbBackingRight';
const _verbFont = 'GameplayBodyMedium';
const _verbScale = 0.85, _verbTextAt = 0.7;

/// The texture keys of S2's verb mesh's pill and icon.
const _pillKey = 'tex.$_verbPill', _iconKey = 'tex.ui_icon_default';

/// The colour of S2's verb pill, black while the verb is not selected and
/// white while it is [LOCAL S2 ui_reticle_iconSelect.chore,
/// ui_reticle_iconDeselect.chore, ui_reticle.scene].
const _pillSelected = 4294967295.0, _pillDeselected = 4278190080.0;

/// The three looks of S2's verb text, its colour and its shadow's colour.
/// A verb not yet selected keeps the scene's white text, a selected one
/// takes black on a white shadow and a deselected one grey on a black
/// shadow [LOCAL S2 ui_reticle_iconSelect.chore,
/// ui_reticle_iconDeselect.chore, Ep202 at 157.87 s]. The shadow is the
/// font's drop shadow at 204 of 255 (formats/s2/frame.md).
enum _VerbText {
  initial(Color(0xFFFFFFFF), Color(0xCC000000)),
  selected(Color(0xFF000000), Color(0xCCFFFFFF)),
  deselected(Color(0xFF9C9C9C), Color(0xCC000000));

  const _VerbText(this.color, this.shadow);
  final Color color, shadow;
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

/// Whether S1's verb button of values [v] is selected.
bool verbSelected(Map<String, Object?> v) => _verbText(v) == _VerbText.selected;

/// The textures of S1's reticle in S2's look, for the kit to load.
const reticleVerbTextures = [
  _verbPill,
  'ui_icon_hand',
  'ui_icon_eye',
  'ui_icon_talk',
];

const _spec = SceneScreen('reticle', own: _ownMeshes);
const _s2 = SceneScreen('reticle');

/// The widget of the screen `reticle` for a session of S1.
Widget reticleOfOwnVerbs(UiScreenContext c) {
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
            Listenable.merge([look.changed, own.changed]),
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
    final at = v.at + Offset(dx * view.height, dy * view.height) * _verbTextAt;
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
            child: _InkCentred(
              v.text,
              _verbText(c.screen.items[name]?.values ?? const {}),
              align: right ? UiAlign.left : UiAlign.right,
            ),
          ),
        ),
      ),
    );
  }
  return UiScale(
    px: c.units.screen.height / 1080,
    child: IgnorePointer(child: Stack(children: children)),
  );
}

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
    : super(repaint: repaint);

  final UiScreenContext c;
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
        ..['tint'] = verbSelected(v) ? _pillSelected : _pillDeselected;
      lookPainter.drawAgent(canvas, size, look);
      look
        ..[_iconKey] = icon
        ..[_pillKey] = ''
        ..remove('tint');
      lookPainter.drawAgent(canvas, size, look);
    }
    _drawOwn(canvas, size, 'ui_reticle_cursorDefault');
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
      ..[_iconKey] = _icons[preset] ?? 'ui_icon_hand';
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
  bool shouldRepaint(_ReticlePainter old) => !identical(old.c.screen, c.screen);
}

/// A verb's text in S2's font and look, moved so that its glyphs' ink and
/// not its line box is centred where it is placed. The game centres the
/// text on its pill by its glyphs.
class _InkCentred extends StatelessWidget {
  const _InkCentred(this.text, this.look, {required this.align});

  final String text;
  final _VerbText look;
  final UiAlign align;

  @override
  Widget build(BuildContext context) {
    final font = UiTheme.of(context).assets.font(_verbFont)?.font;
    var dy = 0.0;
    if (font != null) {
      var top = double.infinity, bottom = -double.infinity;
      for (final r in text.runes) {
        final g = font.glyph(r);
        if (g == null || g.height <= 0) continue;
        if (g.yOffset < top) top = g.yOffset;
        if (g.yOffset + g.height > bottom) bottom = g.yOffset + g.height;
      }
      if (top.isFinite) dy = font.height / 2 - (top + bottom) / 2;
    }
    return Transform.translate(
      offset: Offset(0, dy * UiScale.of(context)),
      child: UiText(
        text,
        style: UiTextStyle(
          font: _verbFont,
          color: look.color,
          shadowColor: look.shadow,
          shadowHeight: 2,
        ),
        align: align,
      ),
    );
  }
}
