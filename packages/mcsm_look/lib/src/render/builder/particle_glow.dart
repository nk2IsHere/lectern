// The lift of S2's glowing particles in the extended range, a choice of the
// port with no source in the exe. Minecraft2.exe's flames, sparks and glows
// are at or below white in its data, beside light sources that the extended
// range takes far above it. Their colour is multiplied by
// RenderPrefs.particleGain while the extended range is on. S1's particle
// colours reach 2 in display values and its flames pass white without it.

/// The words of a sprite name that mark a glowing particle.
const _glowWords = [
  'fire',
  'flame',
  'ember',
  'spark',
  'glow',
  'lightning',
  'electric',
  'lava',
  'enchant',
  'portal',
  'flash',
  'spell',
  'teleport',
];

/// The words that keep a name out, the smoke and dust of a fire.
const _dullWords = ['smoke', 'puff', 'dust'];

/// Returns true when the particles of the sprite [name] glow, as
/// those of `fx_fireTorchEmitter.sprite` or `fx_embersEmitter` do and those
/// of `fx_torchSmokeMobile` do not.
bool glowingParticle(String? name) =>
    name != null && (_glowing[name] ??= _glows(name));

// alloc: once per sprite name
final _glowing = <String, bool>{};

// alloc-cold: once per sprite name.
bool _glows(String name) {
  final n = name.toLowerCase();
  return _glowWords.any(n.contains) && !_dullWords.any(n.contains);
}
