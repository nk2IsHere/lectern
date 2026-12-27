part of 'look_passes.dart';

// The shafts of sunlight of the corrections of the original games. A shaft is a
// folded ribbon of faces that adds its light. The game draws every face, thus
// its light is twice as bright where two lie over each other, in a thin seam or
// a wide band. A stencil test lets a shaft light each pixel once here.

/// The start of the names of the textures of S1's shafts of sunlight.
const _shaftTextures = 'tile_sunBeam';

/// The numbers of the shafts in the stencil, by the agent and the set.
final _shafts = Expando<Map<String, int>>('shafts of sunlight');

/// The draw states of the shafts by those of the game.
final _shaftStates = Expando<DrawState>('states of shafts');

extension _TtShafts on LookPasses {
  /// Whether a set with the texture [diffuse] and the blend [kind] is a shaft of
  /// sunlight.
  static bool _isShaft(TextureRef diffuse, DrawBlend kind) =>
      (kind == DrawBlend.add || kind == DrawBlend.blend) &&
      diffuse is FileTexture &&
      diffuse.stem.startsWith(_shaftTextures);

  // alloc-cold: a shaft made anew.
  /// The number from 1 to 255 of the shaft [set] of [agent]. A pixel holds that
  /// of the last shaft that lit it.
  int _shaftNumber(String agent, String set) {
    final numbers = _shafts[this] ??= {};
    return numbers['$agent $set'] ??= numbers.length % 255 + 1;
  }

  // alloc-cold: once per state of a shaft.
  /// The state [s] of a shaft that lights a pixel without its number alone and
  /// leaves the number there.
  DrawState _shaftState(DrawState s) => _shaftStates[s] ??= DrawState(
    cull: s.cull,
    frontCounterClockwise: s.frontCounterClockwise,
    depthTest: s.depthTest,
    depthWrite: s.depthWrite,
    depthFunc: s.depthFunc,
    blends: s.blends,
    stencil: const Stencil(func: 'notEqual', passOp: 'replace'),
  );
}
