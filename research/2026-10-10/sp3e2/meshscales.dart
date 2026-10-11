// Print the D3DMesh UV-scale members (mDiffuseScale, mLightMapScale, mShadowMapScale, mDetailScale,
// mScaledUVScale) for a list of S1 .d3dmesh names, read from the game archives.
// Usage (repo root): dart run --packages=.dart_tool/package_config.json \
//   research/2026-10-10/sp3e2/meshscales.dart s1 <names.txt>
import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final reg = MetaTypeRegistry.s1;
  const keys = ['mDiffuseScale', 'mLightMapScale', 'mShadowMapScale', 'mDetailScale', 'mScaledUVScale'];
  for (final n in File(args[1]).readAsLinesSync().where((l) => l.trim().isNotEmpty)) {
    final c = vfs.resolve(n.trim());
    if (c == null) { stdout.writeln('$n\tMISSING'); continue; }
    try {
      final f = MetaFile.parse(c.open(), reg);
      final j = metaFileToJson(f) as Map;
      final r = j['root'] as Map;
      stdout.writeln('$n\t${keys.map((k) => '$k=${r[k]}').join('\t')}');
    } catch (e) {
      stdout.writeln('$n\tERROR $e');
    }
  }
  vfs.close();
}
