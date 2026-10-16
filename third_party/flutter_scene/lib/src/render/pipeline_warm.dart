// mcsm P6: warm-up frames that reach every pipeline a scene can use
// (PATCHES.md).
import 'package:flutter_scene/src/material/material.dart';
import 'package:flutter_scene/src/render/render_scene.dart';

/// Switches for a warm-up frame ([Scene.warmUp]): an offscreen frame, thrown
/// away, that builds the pipelines (and their first-draw backend states)
/// before the scene is shown.
abstract final class PipelineWarm {
  /// True while a warm-up frame encodes. Passes that cull by a view or a
  /// light frustum draw every item instead (a pipeline doesn't depend on
  /// where the item is).
  static bool active = false;

  /// While a warm-up frame encodes: other materials the colour pass also
  /// draws [item] with (the variants a look may switch it to later), so
  /// their pipelines build now. Null: none.
  static Iterable<Material> Function(RenderItem item, Material material)?
  alternates;
}
