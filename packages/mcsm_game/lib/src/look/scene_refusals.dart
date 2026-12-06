import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import 'slice_frame_source.dart';

/// The draws of an overlay's scenes that no effect draws ([sceneRefusals]):
/// the draws listed per scene and each refused class
/// (`<pass type>\t<CRC>\t<reason>`) with its count and the label of its
/// first draw.
typedef SceneRefusals = ({
  Map<String, int> scenes,
  Map<String, (int, String)> classes,
});

// alloc-cold: a census run, not a frame.
/// Lists every scene of the S2 overlay [dir]'s manifest whole as the slice
/// gives it, every agent with meshes, hidden ones and the UI scenes' too,
/// through the player's warm-up with the FX_PostColor draws, and counts the
/// draws that no effect draws (sliceProgramCensus). [only] keeps the scenes
/// whose name it passes.
SceneRefusals sceneRefusals(String dir, {bool Function(String)? only}) {
  final slice = SliceIndex(dir);
  final index = ShaderIndex.load(dir)!;
  final classes = <String, (int, String)>{};
  final before = sliceProgramCensus;
  sliceProgramCensus = (passType, label, key, reason) {
    final k = '$passType\t${key.crc}\t$reason';
    final (n, first) = classes[k] ?? (0, label);
    classes[k] = (n + 1, first);
  };
  final scenes = <String, int>{};
  try {
    final builder = EffectPasses(index);
    for (final s in slice.sceneList) {
      if (only != null && !only(s.name)) continue;
      final warm = builder.warmScene(
        SliceFrameSource(slice, s.name),
        own: true,
        post: true,
      );
      var draws = 0;
      while (warm != null && !warm.done) {
        draws += warm.next().length;
      }
      scenes[s.name] = draws;
    }
  } finally {
    sliceProgramCensus = before;
  }
  return (scenes: scenes, classes: classes);
}
