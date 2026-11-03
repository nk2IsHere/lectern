import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import '../slice/shader_bundle.dart';
import '../slice/slice_shaders.dart';
import 'info_command.dart';

/// `mcsm shaders`: S2's shader packs as a whole (areas/s2.md "How to check it").
class ShadersCommand extends Command<int> {
  ShadersCommand(StringSink out) {
    addSubcommand(_Compile(out));
    addSubcommand(_Find(out));
    addSubcommand(_Coverage(out));
  }
  @override
  final name = 'shaders';
  @override
  final description =
      "S2's shader packs: compile every distinct shader, or translate the ones a capture names.";
}

/// One distinct shader: its DXBC checksum (DXVK's shader hash) and where it
/// first appears.
class _Distinct {
  _Distinct(this.pack, this.index, this.stage, this.blob);
  final String pack;
  final int index;
  final FxStage stage;
  final FxShaderBlob blob;
  String get id => '${pack}_$index';
}

/// The DXBC container's checksum (bytes 4–19), which DXVK names its shaders
/// by [LOCAL DXVK shader dumps].
String dxbcChecksum(Uint8List dxbc) => [
  for (var i = 4; i < 20; i++) dxbc[i].toRadixString(16).padLeft(2, '0'),
].join();

Map<String, _Distinct> _distinct(GameInstall inst) {
  final vfs = GameVfs.mount(inst);
  final out = <String, _Distinct>{};
  try {
    for (final n in s2ShaderPacks) {
      final f = vfs.resolve(n);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      final short = n
          .replaceFirst('MC2_pc_Shaders', '')
          .replaceFirst('.t3fxpack', '')
          .replaceFirst('_', '');
      for (var i = 0; i < pack.shaders.length; i++) {
        final b = pack.shaderBlob(i);
        out.putIfAbsent(
          dxbcChecksum(b.dxbc),
          () => _Distinct(short, i, pack.shaders[i].stage, b),
        );
      }
    }
  } finally {
    vfs.close();
  }
  return out;
}

/// Shrinks the largest uniform block until the shader's uniform data fits
/// impellerc's cap, so a compile can prove everything else; only for the
/// check, never for a slice.
String _underCap(GlslShader g) {
  final src = g.source;
  final over = g.uniformBytes - 6208;
  if (over <= 0) return src;
  final big = g.blocks.reduce((a, b) => a.rows >= b.rows ? a : b);
  final rows = (big.rows - (over + 15) ~/ 16).clamp(1, big.rows);
  return src.replaceFirst(
    'uniform ${big.name} { uvec4 data[${big.rows}]; }',
    'uniform ${big.name} { uvec4 data[$rows]; }',
  );
}

class _Compile extends Command<int> {
  _Compile(this.out) {
    argParser
      ..addOption(
        'out',
        help:
            'Where to write compile.json (default: \$MCSM_DATA/evidence/shaders).',
      )
      ..addOption('jobs', defaultsTo: '4')
      ..addOption(
        'limit',
        help: 'Only the first N distinct shaders (a quick run).',
      );
  }
  final StringSink out;
  @override
  final name = 'compile';
  @override
  final description =
      'Translate every distinct shader of the five packs and compile it for Metal and Vulkan with impellerc; '
      'lists every failure by cause.';
  @override
  String get invocation => 'mcsm shaders compile <s2 install>';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final imp = findImpellerc(fallbackFlutter: mcsmPath('flutter'));
    if (imp == null) {
      throw UsageException(
        'no impellerc (set IMPELLERC or MCSM_FLUTTER)',
        usage,
      );
    }
    final dir = argResults!['out'] as String? ?? mcsmPath('evidence/shaders');
    Directory(dir).createSync(recursive: true);
    final all = _distinct(inst).entries.toList();
    final limit = int.tryParse(argResults!['limit'] as String? ?? '');
    final todo = limit == null ? all : all.take(limit).toList();
    out.writeln('${all.length} distinct shaders, compiling ${todo.length}');
    final results = <String, Map<String, Object?>>{};
    final tmp = Directory.systemTemp.createTempSync('mcsm_shaders');
    var next = 0, done = 0;
    final sw = Stopwatch()..start();

    Future<String?> compile(String src, String type, int k) async {
      final f = File('${tmp.path}/w$k.$type')..writeAsStringSync(src);
      for (final target in ['--metal-desktop', '--vulkan']) {
        final r = await Process.run(imp, [
          target,
          '--input=${f.path}',
          '--input-type=$type',
          '--sl=${f.path}.out',
          '--spirv=${f.path}.spv',
        ]);
        if (r.exitCode != 0) {
          final msg = '${r.stdout}\n${r.stderr}'
              .split('\n')
              .where(
                (l) =>
                    l.contains('rror') ||
                    l.contains('exceeds') ||
                    l.contains('SIGABRT'),
              )
              .take(2)
              .join(' | ');
          return '$target: ${msg.isEmpty ? 'exit ${r.exitCode}' : msg}';
        }
      }
      return null;
    }

    Future<void> worker(int k) async {
      while (next < todo.length) {
        final MapEntry(key: sum, value: d) = todo[next++];
        final rec = <String, Object?>{'id': d.id, 'stage': d.stage.name};
        try {
          final g = translateDxbc(d.blob.dxbc, d.blob.bindings);
          rec['needs'] = g.engineNeeds.toList()..sort();
          rec['uniformBytes'] = g.uniformBytes;
          final err = await compile(_underCap(g), g.inputType, k);
          rec['state'] = err != null
              ? 'failed'
              : g.uniformBytes > 6208
              ? 'compiles once L0 lifts the uniform cap'
              : 'compiles';
          if (err != null) rec['error'] = err;
        } on DxbcError catch (e) {
          rec['state'] = 'untranslated';
          rec['error'] = e.message;
        }
        results[sum] = rec;
        if (++done % 2000 == 0) out.writeln('$done in ${sw.elapsed}');
      }
    }

    final jobs = int.parse(argResults!['jobs'] as String);
    await Future.wait([for (var k = 0; k < jobs; k++) worker(k)]);
    tmp.deleteSync(recursive: true);
    final byState = <String, int>{};
    final byError = <String, int>{};
    for (final r in results.values) {
      byState[r['state'] as String] = (byState[r['state']] ?? 0) + 1;
      if (r['error'] case final String e) {
        final cause = e.replaceAll(RegExp(r'"[^"]*"|\d+'), '#');
        byError[cause] = (byError[cause] ?? 0) + 1;
      }
    }
    File('$dir/compile.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'distinct': all.length,
        'compiled': todo.length,
        'byState': byState,
        'byCause': byError,
        'shaders': results,
      }),
    );
    out.writeln('$byState in ${sw.elapsed}');
    byError.forEach((k, v) => out.writeln('  $v × $k'));
    return byState['failed'] == null ? 0 : 1;
  }
}

class _Find extends Command<int> {
  _Find(this.out) {
    argParser.addOption(
      'out',
      help: 'Directory for the GLSL, sampler maps and map.json.',
    );
  }
  final StringSink out;
  @override
  final name = 'find';
  @override
  final description =
      'Translate the shaders a list of DXBC checksums names (DXVK shader hashes, one per line) for '
      'research/2026-11-03/s2d2/oracle/rdc_cmp.py.';
  @override
  String get invocation =>
      'mcsm shaders find <s2 install> <checksums.txt> --out=<dir>';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final rest = argResults!.rest;
    if (rest.length < 2) throw UsageException('missing <checksums.txt>', usage);
    final want = File(rest[1])
        .readAsLinesSync()
        .map((l) => l.trim().split('.').last)
        .where((l) => l.isNotEmpty);
    final dir = Directory(argResults!['out'] as String? ?? 'shaders_found')
      ..createSync(recursive: true);
    final all = _distinct(inst);
    final map = <String, String>{};
    var missing = 0;
    for (final sum in want) {
      final d = all[sum];
      if (d == null) {
        missing++;
        continue;
      }
      map[sum] = d.id;
      try {
        if (d.stage == FxStage.geometry) {
          // Checked as a geometry stage on Vulkan; the product fuses it.
          File(
            '${dir.path}/${d.id}.geom',
          ).writeAsStringSync(geometryStageGlsl(d.blob.dxbc, d.blob.bindings));
          continue;
        }
        final g = translateDxbc(d.blob.dxbc, d.blob.bindings);
        File('${dir.path}/${d.id}.${g.inputType}').writeAsStringSync(g.source);
        File('${dir.path}/${d.id}.json').writeAsStringSync(
          jsonEncode({
            'samplers': samplerMembers(d.blob, g),
            'needs': g.engineNeeds.toList(),
          }),
        );
      } on DxbcError catch (e) {
        out.writeln('${d.id}: $e');
      }
    }
    File('${dir.path}/map.json').writeAsStringSync(jsonEncode(map));
    out.writeln('${map.length} found, $missing not in the packs');
    return 0;
  }
}

/// Each combined sampler with the push-constant member DXVK indexes its
/// sampler by: DXVK numbers a shader's samplers in slot order
/// [LOCAL DXVK shader dumps]; a load-only texture takes the first.
List<Map<String, Object?>> samplerMembers(FxShaderBlob blob, GlslShader g) {
  final declared = [
    for (final ins in DxProgram.decode(blob.dxbc).instructions)
      if (ins.op == DxOp.dclSampler) ins.operands[0].reg,
  ]..sort();
  return [
    for (final s in g.samplers)
      () {
        final own = blob.bindings
            .where((b) => !b.isConstantBuffer && b.slot == s.texture)
            .firstOrNull
            ?.samplerSlot;
        final slot = s.sampler >= 0 ? s.sampler : own;
        final k = slot == null ? -1 : declared.indexOf(slot);
        return {
          ...s.toJson(),
          'member': k >= 0 ? k : (declared.isEmpty ? null : 0),
        };
      }(),
  ];
}

/// The opcodes (and texture dimensions) of [p], as names.
Set<String> _features(DxProgram p) => {
  for (final ins in p.instructions)
    if (ins.op == DxOp.dclResource)
      'texture dim ${ins.control & 0x1f}'
    else if (!dxOpName(ins.op).startsWith('dcl'))
      dxOpName(ins.op),
};

class _Coverage extends Command<int> {
  _Coverage(this.out) {
    argParser
      ..addOption(
        'min-pixels',
        defaultsTo: '64',
        help: 'Covered pixels a check needs to count.',
      )
      ..addOption('out', help: 'Where to write coverage.json.');
  }
  final StringSink out;
  @override
  final name = 'coverage';
  @override
  final description =
      'Which opcodes the oracle checks (rdc_cmp.py cmp.json files) prove: an opcode counts once a shader '
      'holding it gives the exe\'s pixels on enough covered pixels.';
  @override
  String get invocation => 'mcsm shaders coverage <s2 install> <cmp.json>…';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final files = argResults!.rest.skip(1).toList();
    final minPx = int.parse(argResults!['min-pixels'] as String);
    final all = _distinct(inst);
    final byId = {for (final d in all.values) d.id: d};
    final proven = <String, Map<String, Object?>>{};
    for (final f in files) {
      for (final r
          in (jsonDecode(File(f).readAsStringSync()) as List)
              .cast<Map<String, Object?>>()) {
        // Earlier checks named _mem shaders by pack index alone.
        final id =
            r['id'] as String? ??
            (r['pack'] == null ? null : 'mem_${r['pack']}');
        final ts = ((r['targets'] as List?) ?? const [])
            .cast<Map<String, Object?>>();
        if (id == null || ts.isEmpty) continue;
        final covered = ts.fold<int>(
          0,
          (a, t) => a + ((t['covered'] as int?) ?? 0),
        );
        final diff = ts.fold<int>(0, (a, t) => a + (t['differing'] as int));
        final worst = ts.fold<int>(
          0,
          (a, t) => (t['max'] as int) > a ? t['max'] as int : a,
        );
        final prev = proven[id];
        if (covered >= minPx &&
            (prev == null || (prev['covered'] as int) < covered)) {
          proven[id] = {
            'covered': covered,
            'differing': diff,
            'max': worst,
            'from': f,
          };
        }
      }
    }
    final everywhere = <String, int>{};
    for (final d in all.values) {
      if (d.stage == FxStage.geometry) continue;
      for (final o in _features(DxProgram.decode(d.blob.dxbc))) {
        everywhere[o] = (everywhere[o] ?? 0) + 1;
      }
    }
    final seen = <String, List<String>>{};
    for (final id in proven.keys) {
      final d = byId[id];
      if (d == null) continue;
      for (final o in _features(DxProgram.decode(d.blob.dxbc))) {
        (seen[o] ??= []).add(id);
      }
    }
    final missing = everywhere.keys.where((o) => !seen.containsKey(o)).toList()
      ..sort();
    final report = {
      'minPixels': minPx,
      'proven': proven,
      'opcodes': {
        for (final o in everywhere.keys.toList()..sort())
          o: {'shaders': everywhere[o], 'provenBy': seen[o]?.take(5).toList()},
      },
      'unproven': missing,
    };
    final path = argResults!['out'] as String? ?? 'coverage.json';
    File(
      path,
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
    out.writeln(
      '${proven.length} shaders proven; ${everywhere.length - missing.length} of ${everywhere.length} '
      'opcodes and texture kinds proven; unproven: ${missing.map((o) => '$o (${everywhere[o]})').join(', ')}',
    );
    return 0;
  }
}
