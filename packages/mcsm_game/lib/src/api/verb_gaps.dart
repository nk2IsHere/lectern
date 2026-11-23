// The player option "keep the selection in verb gaps", off by default (a
// quality-of-life deviation from the exe): the reticle's stacked
// verb icons have strips between their pick boxes, and the exe drops the
// selection while the reticle is in one (docs/quirks/
// Q-ui-s2-reticle-verb-gap.md). With the option on, each strip between two
// shown icons of one column is split between them, so the reticle there keeps
// the selection and a click chooses the nearer verb. Off, picking is the
// exe's.
import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'selectable.dart' show selectableBox;

/// The prefs key the option is stored under (an int: 1 on; absent or 0 off),
/// as the F1 panel's other settings, so the later menus can take it over.
const keepVerbGapsPref = 'Reticle - Keep Selection In Verb Gaps';

final _key = symbolOfLua(keepVerbGapsPref);

/// Whether the player turned the option on.
bool keepVerbGaps(GameSession s) => switch (s.prefs.get(_key)?.value) {
  final num n => n != 0,
  final bool b => b,
  _ => false,
};

/// The reticle's verb icons (Reticle.lua's kDefaultButtonAgentNames).
const _verbIcons = {
  'ui_reticle_icon1',
  'ui_reticle_icon2',
  'ui_reticle_icon3',
  'ui_reticle_icon4',
};

/// Whether [a] is one of the reticle's verb icons.
bool isVerbIcon(GameAgent a) => _verbIcons.contains(a.name);

/// A sliver the split boxes overlap by, so float rounding leaves no line
/// between them that is neither's.
const _overlap = 1e-4;

/// [a]'s pick box [box] grown toward the shown verb icons stacked next to it
/// (local y, the column's axis in ui_reticle.scene) by half the strip
/// between their boxes; a strip no narrower than the icon's own height is
/// not a gap between neighbours. [box] itself when nothing borders it.
(Vec, Vec) verbGapBox(GameSession s, GameAgent a, (Vec, Vec) box) {
  final (lo, hi) = box;
  final (p, q) = a.world;
  final inv = q.conj;
  final height = hi.y - lo.y;
  double? below, above;
  for (final b in a.scene.agents) {
    if (identical(b, a) || !b.alive || b.hidden || !isVerbIcon(b)) continue;
    final bb = selectableBox(s, b);
    if (bb == null) continue;
    final (bp, _) = b.world;
    final d = inv.rotate(bp - p);
    final (blo, bhi) = bb;
    // One column: the boxes share some of their width.
    if (d.x + bhi.x < lo.x || d.x + blo.x > hi.x) continue;
    final up = d.y + blo.y - hi.y, down = lo.y - (d.y + bhi.y);
    if (up > 0 && up < height && (above == null || up < above)) above = up;
    if (down > 0 && down < height && (below == null || down < below)) {
      below = down;
    }
  }
  if (above == null && below == null) return box;
  // The grown box allocates only while the option is on and a gap borders
  // the icon.
  final glo = below == null
      ? lo
      : Vec(lo.x, lo.y - below / 2 - _overlap, lo.z); // alloc: grown box
  final ghi = above == null
      ? hi
      : Vec(hi.x, hi.y + above / 2 + _overlap, hi.z); // alloc: grown box
  return (glo, ghi);
}
