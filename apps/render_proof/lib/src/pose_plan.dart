/// Which animations of a converted clip GLB pose a character:
/// - the pose layer binds on the character node;
/// - - `#root` is skipped: the engine's full skeleton update reads joint 0 from
///   the pose layer only (see formats/telltale/visual/animation.md, "Joint 0
///   comes from the pose layer"); `#root` feeds a root-only path;
/// - additive layers are skipped, since flutter_scene's resolvers are absolute.
enum PoseBinding { character, skip }

PoseBinding bindingOf(String animationName) =>
    animationName.endsWith('additive') || animationName.endsWith('#root')
    ? PoseBinding.skip
    : PoseBinding.character;
