// S2a probe: decodes every winning S2 mesh's vertex attributes with T3Mesh
// (read only) and checks the format reading against the data: normal and
// tangent lengths and w, texture-coordinate ranges per set and format (after
// the UV transform), blend weight sums, blend indices against the palette.
// dart --packages=<worktree>/.dart_tool/package_config.json s2_mesh_stats.dart <install> [--glob=substr]
import 'dart:math';

import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final glob = args
      .firstWhere((a) => a.startsWith('--glob='), orElse: () => '--glob=')
      .substring(7)
      .toLowerCase();
  final reg = MetaTypeRegistry.of(inst.profile);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final stat = <String, List<double>>{}; // key -> [n, min, max, sum]
  final count = <String, int>{};
  final example = <String, String>{};
  void add(String k, double v) {
    final s = stat.putIfAbsent(
      k,
      () => [0, double.infinity, -double.infinity, 0],
    );
    s[0]++;
    s[1] = min(s[1], v);
    s[2] = max(s[2], v);
    s[3] += v;
  }

  void inc(String k, String n) {
    count[k] = (count[k] ?? 0) + 1;
    example.putIfAbsent(k, () => n);
  }

  var meshes = 0, fail = 0;
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    final low = c.name.toLowerCase();
    if (!low.endsWith('.d3dmesh') || (glob.isNotEmpty && !low.contains(glob))) {
      continue;
    }
    try {
      final m = T3Mesh.fromMeta(MetaFile.parse(c.open(), reg));
      meshes++;
      for (final a in m.attributes) {
        final d = m.decode(a);
        final n = a.format.count;
        final key = '${a.semantic.name}${a.set} ${a.format.name}';
        for (var v = 0; v < m.vertexCount; v++) {
          switch (a.semantic) {
            case T3VertexSemantic.normal || T3VertexSemantic.tangent:
              final x = d[v * n], y = d[v * n + 1], z = d[v * n + 2];
              add('$key |xyz|', sqrt(x * x + y * y + z * z));
              add('$key w', d[v * n + 3]);
            case T3VertexSemantic.texCoord:
              add('$key u', d[v * 2]);
              add('$key v', d[v * 2 + 1]);
            case T3VertexSemantic.blendWeight:
              add(
                '$key sum',
                d[v * 4] + d[v * 4 + 1] + d[v * 4 + 2] + d[v * 4 + 3],
              );
              add('$key w0', d[v * 4]);
            case T3VertexSemantic.blendIndex:
              final mx = [for (var k = 0; k < 4; k++) d[v * 4 + k]].reduce(max);
              add('$key max-index minus palette', mx - m.bones.length);
            case T3VertexSemantic.color:
              add('$key a', d[v * 4 + 3]);
            case T3VertexSemantic.position:
              break;
          }
        }
        if (a.semantic == T3VertexSemantic.texCoord) {
          inc('$key transform ${m.uvTransform(a.set) != null}', c.name);
        }
      }
      if (m.skinned) {
        final w = m.attribute(T3VertexSemantic.blendWeight);
        inc('skinned weights ${w != null}', c.name);
      }
    } catch (e) {
      fail++;
      inc('error ${'$e'.split('\n').first}', c.name);
    }
  }
  vfs.close();
  print('meshes $meshes failed $fail');
  for (final k in stat.keys.toList()..sort()) {
    final s = stat[k]!;
    print(
      '${k.padRight(40)} n ${s[0].toInt()} min ${s[1].toStringAsFixed(4)} max ${s[2].toStringAsFixed(4)} mean ${(s[3] / s[0]).toStringAsFixed(4)}',
    );
  }
  for (final k in count.keys.toList()..sort()) {
    print('${count[k].toString().padLeft(6)}  $k  e.g. ${example[k]}');
  }
}
