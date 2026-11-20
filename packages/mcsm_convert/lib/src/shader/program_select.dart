import 'package:telltale/telltale.dart';

/// A program chosen for a slice, with the pack that holds it.
class SelectedProgram {
  const SelectedProgram(this.pack, this.index, this.program);

  /// Position of the pack in the list given to [selectEffectPrograms].
  final int pack;
  final int index;
  final FxProgram program;
}

/// The programs a slice carries (areas/s2.md "The look"): every program of
/// the slice's material CRCs at [quality], in all their feature
/// combinations, and every engine program (no material) of the shared pack,
/// since a scene's camera picks its post features.
///
/// A material program comes from the first pack that holds its key: a CRC's
/// keys can be spread over the packs, as the golem face's skinned forms are
/// (formats/s2/shaders.md "The packs").
List<SelectedProgram> selectEffectPrograms(
  List<FxPack> packs,
  Set<int> materialCrcs, {
  int quality = 0,
}) {
  final out = <SelectedProgram>[];
  final taken = <FxProgramKey>{};
  final engineHome = packs.isEmpty ? -1 : 0;
  for (var p = 0; p < packs.length; p++) {
    final programs = packs[p].programs;
    for (var i = 0; i < programs.length; i++) {
      final k = programs[i].key;
      if (k.quality != quality) continue;
      final crc = k.materialCrc;
      final take = crc == engineProgramCrc
          ? p == engineHome
          : materialCrcs.contains(crc) && taken.add(k);
      if (take) out.add(SelectedProgram(p, i, programs[i]));
    }
  }
  return out;
}
