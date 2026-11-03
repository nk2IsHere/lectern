import 'package:telltale/telltale.dart';

/// A program chosen for a slice, with the pack that holds it.
class SelectedProgram {
  const SelectedProgram(this.pack, this.index, this.program);

  /// Position of the pack in the list given to [selectS2Programs].
  final int pack;
  final int index;
  final FxProgram program;
}

/// The programs a slice carries (areas/s2.md "The look"): every program of the slice's
/// material CRCs at [quality], with all their static and dynamic feature
/// combinations, and the engine programs whose (effect, static features)
/// are in [frameKeys].
///
/// A CRC's programs come from the first pack that has any (the shared
/// `_mem` pack first); the oracle's treasure-room intro drew only from it
/// [ORACLE2 ep201 Treasure Room Intro]. Which static features a mesh draws
/// with (skinning, lightmap, vertex colour) is traced with the frame (L2);
/// until then every combination the packs hold is kept.
List<SelectedProgram> selectS2Programs(
  List<FxPack> packs,
  Set<int> materialCrcs,
  Iterable<(int, int)> frameKeys, {
  int quality = 0,
}) {
  final out = <SelectedProgram>[];
  final home = <int, int>{};
  for (var p = 0; p < packs.length; p++) {
    for (final prog in packs[p].programs) {
      final crc = prog.key.materialCrc;
      if (crc != s2EngineProgramCrc && materialCrcs.contains(crc)) {
        home.putIfAbsent(crc, () => p);
      }
    }
  }
  final keys = {for (final (e, s) in frameKeys) (e, s)};
  final engineHome = packs.isEmpty ? -1 : 0;
  for (var p = 0; p < packs.length; p++) {
    final programs = packs[p].programs;
    for (var i = 0; i < programs.length; i++) {
      final k = programs[i].key;
      if (k.quality != quality) continue;
      final crc = k.materialCrc;
      final take = crc == s2EngineProgramCrc
          ? p == engineHome && keys.contains((k.effect, k.staticFeatures))
          : home[crc] == p;
      if (take) out.add(SelectedProgram(p, i, programs[i]));
    }
  }
  return out;
}
