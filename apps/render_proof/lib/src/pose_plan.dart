/// Which animations of a converted clip GLB pose a character
/// (research/2026-10-10/sp3/REPORT-chores.md §10):
/// - the pose layer binds on the character node;
/// - `#root` is skipped: the engine's full skeleton update reads joint 0 from the
///   pose layer only (GameApp.exe 0x692470); `#root` feeds a root-only path;
/// - additive layers are skipped, since flutter_scene's resolvers are absolute.
enum PoseBinding { character, skip }

PoseBinding bindingOf(String animationName) =>
    animationName.endsWith('additive') || animationName.endsWith('#root')
    ? PoseBinding.skip
    : PoseBinding.character;
