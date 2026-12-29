// The mouths of a mod for voice lines without one (docs/modding.md, "Mouths").
import 'package:mcsm_paths/mcsm_paths.dart';

import 'clip.dart';

// alloc-cold: once per slice.
/// Returns the mouths that the player's mods give the voice lines of [slice]
/// by the line's number, the highest mod's where two have one. A `mouths.yml`
/// with a mistake counts as absent and goes to [log].
Map<int, ModMouth> mouthsOf(String slice, void Function(String line) log) {
  final out = <int, ModMouth>{};
  for (final m in PlayerMods.active(slice)) {
    final f = m.file(slice, PlayerMods.mouthsFile);
    if (f == null) continue;
    try {
      for (final x in readModMouths(f.readAsStringSync())) {
        out[x.line] = x;
      }
    } on Exception catch (e) {
      log('mod ${m.id}: $e');
    }
  }
  return out;
}

/// The property `Speaker - Mouth Shape`, whose text `Mouth.lua` shows.
const _mouthShape = 'adabdb16901a7989';

// alloc-cold: a clip's load.
/// The clip of [mouth] in the form of the game's own ones, which have the
/// shapes alone.
Clip mouthClip(ModMouth mouth) => Clip.sidecarOnly('${mouth.line}', {
  'length': mouth.length,
  'values': [
    {
      'name': _mouthShape,
      'kind': 'property',
      'value': {
        r'$type': 'KeyframedValue<String>',
        'Baseclass_AnimatedValueInterface<T>': {
          'Baseclass_AnimationValueInterfaceBase': {
            'mName': {r'$sym': _mouthShape},
            'mFlags': 0x5080000,
          },
        },
        'mSamples': [
          for (final (at, shape) in mouth.shapes)
            {'mTime': at, 'mTangentMode': 1, 'mValue': shape},
        ],
      },
    },
  ],
});
