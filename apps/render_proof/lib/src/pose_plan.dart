/// Where one animation of a converted clip GLB binds (research/2026-10-10/
/// REPORT-flutter-scene-2f.md §4):
/// - the pose layer binds on the character node;
/// - `#root` binds on the root joint's own node, because a node's player divides by
///   the sum of its clips' weights;
/// - additive layers are skipped, since flutter_scene's resolvers are absolute.
enum PoseBinding { character, rootJoint, skip }

PoseBinding bindingOf(String animationName) =>
    animationName.endsWith('additive')
    ? PoseBinding.skip
    : animationName.endsWith('#root')
    ? PoseBinding.rootJoint
    : PoseBinding.character;
