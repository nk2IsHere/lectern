import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../msvc_sort.dart';
import 'effect_passes.dart';
import 'mesh_order.dart';
import 'ui_text.dart';

/// A text's sub-index in the blended key, as the UI views key theirs: past
/// every batch's, its glyphs one more.
const _textSub = 0x3fe;

/// The 3D scene's Text2 agents (the opening credits' WorldXYZ texts):
/// Minecraft2.exe draws them in FX_PostColor's render pass, after its
/// full-screen draw, into the graded colour with the scene's depth bound,
/// so they are tested against the scene but neither blurred by the depth
/// of field nor graded, and SMAA runs over them; each text's shadows, then
/// its glyphs, a draw per font page. [ORACLE2 ep201 BeaconTown opening
/// credits, cs_radarTalk_1 4.533 s: pass 68, eid 2863 FX_PostColor, eids
/// 2876–2886 the texts] Several texts sort as a render list by the blended
/// key, as the UI views' do. [INF the order between texts]
void addWorldTexts(BuildFrame f, RenderPassPlan into) {
  // Keys and draws in kept lists, sorted by index (perf: a record per
  // draw, their list, its copy and a closure a frame).
  final keys = _keys..clear(), draws = _draws..clear();
  // Walked backwards by index (perf: a reversed iterator a frame).
  final agents = f.source.agents;
  for (var i = agents.length - 1; i >= 0; i--) {
    final a = agents[i];
    // Only Text2 agents carry a text (the frame source's rule).
    if (a.text == null || !a.visible) continue;
    final t = uiTextDraws(f, a, inScene: true);
    if (t == null) continue;
    if (t.box case final b?) {
      keys.add(blendedKey(t.layer, t.depth, _textSub));
      draws.add(b);
    }
    for (var k = 0; k < t.shadows.length; k++) {
      keys.add(blendedKey(t.layer, t.depth, _textSub));
      draws.add(t.shadows[k]);
    }
    for (var k = 0; k < t.glyphs.length; k++) {
      keys.add(blendedKey(t.layer, t.depth, _textSub + 1));
      draws.add(t.glyphs[k]);
    }
  }
  if (keys.isEmpty) return;
  final order = _order..clear();
  for (var i = 0; i < keys.length; i++) {
    order.add(i);
  }
  msvcSort(order, _keyLess);
  for (var i = 0; i < order.length; i++) {
    into.draws.add(draws[order[i]]);
  }
}

final _keys = KeptList<int>(), _order = KeptList<int>();
final _draws = KeptList<DrawPlan>();

// The same comparisons as the items' by key, over indices.
bool _keyLess(int a, int b) => _keys[a] < _keys[b];
