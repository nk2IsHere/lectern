import 'package:mcsm_convert/mcsm_convert.dart' show SelectedProgram;
import 'package:mcsm_look/mcsm_look.dart'
    show s2NormalizeDynamic, s2NormalizeStatic, s2PassEffect, s2StaticRequest;
import 'package:telltale/telltale.dart' show s2EngineProgramCrc;

/// One material pass a slice's meshes can draw: the pass type, the CRC its
/// programs are filed under and what the mesh asks of the static features.
class S2DrawablePass {
  const S2DrawablePass(this.passType, this.crc, this.skinned, this.lightmapped);
  final int passType;

  /// `mMaterialCrc` as Dart's signed 64-bit int (FxProgramKey's form).
  final int crc;
  final bool skinned, lightmapped;
}

/// The material programs of [selected] a slice can draw (formats/s2/
/// shaders.md "How a draw picks its program"), with engine programs kept as
/// they are. A material program stays when some pass of [passes] draws its
/// (effect, CRC); its static bits are what one of those meshes asks for
/// once the effect's rules trim it ([hbao]: the HBAO preference values to
/// cover); and its dynamic bits are a set the exe's lookup can produce,
/// that is, one the rules leave unchanged. Every request a draw can make
/// trims to such a set, so the exact program a draw looks up is always
/// shipped when the packs hold it: nothing a frame asks for can miss.
List<SelectedProgram> selectS2DrawablePrograms(
  List<SelectedProgram> selected,
  Iterable<S2DrawablePass> passes, {
  int quality = 0,
  Set<bool> hbao = const {true},
}) {
  final statics = <(int, int), Set<int>>{};
  for (final p in passes) {
    final effect = s2PassEffect(p.passType);
    if (effect == null) continue;
    final set = statics[(effect, p.crc)] ??= {};
    for (final h in hbao) {
      set.add(
        s2NormalizeStatic(
          effect,
          s2StaticRequest(
            skinned: p.skinned,
            lightmapped: p.lightmapped,
            hbao: h,
          ),
          quality: quality,
        ),
      );
    }
  }
  return [
    for (final s in selected)
      if (s.program.key.materialCrc == s2EngineProgramCrc ||
          _drawable(s, statics, quality))
        s,
  ];
}

bool _drawable(
  SelectedProgram s,
  Map<(int, int), Set<int>> statics,
  int quality,
) {
  final k = s.program.key;
  if (k.quality != quality) return false;
  final allowed = statics[(k.effect, k.materialCrc)];
  if (allowed == null || !allowed.contains(k.staticFeatures)) return false;
  return s2NormalizeDynamic(
        k.effect,
        k.staticFeatures,
        k.dynamicFeatures,
        quality: quality,
      ) ==
      k.dynamicFeatures;
}
