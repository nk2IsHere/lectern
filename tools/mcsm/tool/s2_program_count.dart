// Counts the programs and shaders selectS2DrawablePrograms keeps for a slice
// (its programs.json, material mirrors, mesh streams and lightmap entries).
// dart run tool/s2_program_count.dart <slice dir>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart' show SelectedProgram;
import 'package:mcsm_look/mcsm_look.dart' show s2Hex64;
import 'package:mcsm_tool/src/slice/slice_programs_s2.dart';
import 'package:telltale/telltale.dart';

int _signed(String hex) =>
    BigInt.parse(s2Hex64(hex), radix: 16).toSigned(64).toInt();

void main(List<String> args) {
  final dir = args.first;
  final pj =
      jsonDecode(File('$dir/shaders/programs.json').readAsStringSync()) as Map;
  final selected = <SelectedProgram>[];
  final shadersOf = <SelectedProgram, List<String>>{};
  for (final p in (pj['programs'] as List).cast<Map>()) {
    final key = FxProgramKey(
      p['effect'] as int,
      int.parse(p['static'] as String, radix: 16),
      int.parse(p['dynamic'] as String, radix: 16),
      _signed(p['crc'] as String),
      p['quality'] as int,
    );
    final s = SelectedProgram(
      0,
      p['record'] as int,
      FxProgram(key, const [], const []),
    );
    selected.add(s);
    shadersOf[s] = [
      for (final pass in (p['passes'] as List).cast<Map>())
        for (final st in ['vertex', 'pixel', 'geometry', 'compute'])
          if (pass[st] case final String id) id,
    ];
  }
  final manifest =
      jsonDecode(File('$dir/manifest.json').readAsStringSync()) as Map;
  final lightmapped = <String>{};
  void walk(Object? x) {
    if (x is Map) {
      if (x[r'$type'] == 'MeshSceneLightmapData') {
        for (final e in (x['mEntries'] as List).cast<Map>()) {
          lightmapped.add((e['mMeshName'] as Map)['name'] as String);
        }
        return;
      }
      x.values.forEach(walk);
    } else if (x is List) {
      x.forEach(walk);
    }
  }

  walk(manifest);
  final passes = <S2DrawablePass>[];
  for (final f in Directory('$dir/meshes').listSync().whereType<File>()) {
    if (!f.path.endsWith('.s2vtx')) continue;
    final b = f.readAsBytesSync();
    final n = ByteData.sublistView(b).getUint32(8, Endian.little);
    final h = jsonDecode(utf8.decode(b.sublist(12, 12 + n))) as Map;
    final stem = f.uri.pathSegments.last.replaceAll('.s2vtx', '');
    final mf = File('$dir/materials/$stem.d3dmesh.json');
    if (!mf.existsSync()) continue;
    final skinned = (h['bones'] as List).isNotEmpty;
    final lm = lightmapped.contains('$stem.d3dmesh');
    for (final m
        in ((jsonDecode(mf.readAsStringSync()) as Map)['materials'] as List)
            .cast<Map>()) {
      final md = (m['material'] as Map)['material'] as Map;
      for (final c in ((md[r'$extra'] as Map)['compiled'] as List)) {
        final data = (c is List ? c[1] : (c as Map)['data']) as Map;
        for (final p in (data['mPasses'] as List).cast<Map>()) {
          passes.add(
            S2DrawablePass(
              p['mPassType'] as int,
              _signed((p['mMaterialCrc'] as Map)[r'$u64'] as String),
              skinned,
              lm,
            ),
          );
        }
      }
    }
  }
  void report(String what, Iterable<SelectedProgram> ps) {
    final ids = {for (final p in ps) ...shadersOf[p]!};
    final material = ps.where(
      (p) => p.program.key.materialCrc != s2EngineProgramCrc,
    );
    final mids = {for (final p in material) ...shadersOf[p]!};
    stdout.writeln(
      '$what: ${ps.length} programs (${material.length} material), '
      '${ids.length} shaders (${mids.length} from material programs)',
    );
  }

  report('slice now', selected);
  report('drawable, HBAO on', selectS2DrawablePrograms(selected, passes));
  report(
    'drawable, HBAO on or off',
    selectS2DrawablePrograms(selected, passes, hbao: const {true, false}),
  );
}
