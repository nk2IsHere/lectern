import '../frame_plan.dart';
import '../frame_source.dart' show SceneAgent;
import '../msvc_sort.dart';
import 'frame_builder.dart';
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
  final items = <(int, DrawPlan)>[];
  // Walked backwards by index when the source gives a list (perf: every
  // agent copied, and a reversed iterator, a frame).
  final all = f.source.agents;
  final agents = all is List<SceneAgent> ? all : all.toList();
  for (var i = agents.length - 1; i >= 0; i--) {
    final a = agents[i];
    // Only Text2 agents carry a text (the frame source's rule).
    if (a.text == null || !a.visible) continue;
    final t = uiTextDraws(f, a, inScene: true);
    if (t == null) continue;
    if (t.box case final b?) {
      items.add((blendedKey(t.layer, t.depth, _textSub), b));
    }
    for (final s in t.shadows) {
      items.add((blendedKey(t.layer, t.depth, _textSub), s));
    }
    for (final g in t.glyphs) {
      items.add((blendedKey(t.layer, t.depth, _textSub + 1), g));
    }
  }
  if (items.isEmpty) return;
  msvcSort(items, (a, b) => a.$1 < b.$1);
  into.draws.addAll([for (final i in items) i.$2]);
}
