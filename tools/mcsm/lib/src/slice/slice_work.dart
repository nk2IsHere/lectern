// The conversions that a slice's workers run (work_pool.dart). Each one
// takes the bytes of its files and gives the files that the slicer writes,
// as the slicer's own phase would make them.

import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

import '../work_pool.dart';

/// The setup of every worker of a slice. It holds the season and the names
/// of the symbols that the converters read.
final class SliceSetup {
  SliceSetup(this.season, this.fileNames, this.recordNames);
  final GameProfile season;

  /// The names of the boot's files, the slicer's `syms`.
  final List<String> fileNames;

  /// The names of every archive entry and of the exe's symbols, the
  /// slicer's `recordNames`.
  final List<String> recordNames;
}

extension on PoolContext {
  SliceSetup get slice => setup! as SliceSetup;
  MetaTypeRegistry get registry =>
      (memo[#registry] ??= MetaTypeRegistry.of(slice.season))
          as MetaTypeRegistry;
  MetaFile parse(Uint8List bytes) =>
      MetaFile.parse(MemoryByteSource(bytes), registry);
}

/// The work of a slice's jobs by kind.
const Map<String, PoolWork> sliceWork = {'texture': _texture};

/// Converts a texture into its PNG with the shipped mips, S2's further
/// layers and its KTX2 file (ConvertedTexture.files). The input is the
/// `.d3dtx` file and the args are its stem.
PoolOutput _texture(PoolContext c, PoolJob job) {
  final info = TextureInfo.fromMeta(c.parse(job.inputs.single));
  return PoolOutput([
    for (final (rel, bytes) in convertTexture(
      info,
      mips: true,
    ).files(job.args! as String))
      ('textures/$rel', bytes),
  ]);
}
