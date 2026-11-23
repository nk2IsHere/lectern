import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/ui_passes.dart';
import 'package:test/test.dart';

void main() {
  // The UI views and render list 6 draw blended over the post output,
  // tested against the 3D view's depth, unless the agent's `Render Depth
  // Test` is false: then neither tested nor written, as every mesh
  // submission sets it (ui_dot.prop: the hint dots over a bush's sticks).
  // (formats/s2/shaders.md "Draw states")
  test('the UI state keeps Render Depth Test off', () {
    final tested = uiDrawState(meshDrawState(0, translucent: true), true);
    expect(tested.depthTest, isTrue);
    expect(tested.depthWrite, isTrue);
    expect(tested.depthFunc, 'greaterEqual');
    final untested = uiDrawState(
      meshDrawState(0, translucent: true, depthTest: false),
      true,
    );
    expect(untested.depthTest, isFalse);
    expect(untested.depthWrite, isFalse);
    expect(untested.blends.first.enabled, isTrue);
  });

  // A UI view's blended draw writes depth as the alpha path's effDWA says:
  // a Force As Alpha mesh (the crafting table's confirm item) by Render
  // Depth Write, so its near faces hide its far ones; an opaque draw always.
  test('the UI depth write follows the alpha path', () {
    expect(uiDepthWrite(translucent: false, blendDepthWrite: false), isTrue);
    expect(uiDepthWrite(translucent: true, blendDepthWrite: false), isFalse);
    expect(uiDepthWrite(translucent: true, blendDepthWrite: true), isTrue);
  });
}
