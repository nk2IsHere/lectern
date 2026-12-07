import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';
import 'package:telltale/telltale.dart';

import '../slice/shader_bundle.dart';
import '../slice/slice_shaders.dart';
import 'impellerc.dart';
import 'info_command.dart';
import 'shaders_check.dart';

/// `mcsm shaders`: S2's shader packs as a whole (areas/s2.md "How to check it").
class ShadersCommand extends Command<int> {
  ShadersCommand(StringSink out) {
    addSubcommand(_Compile(out));
    addSubcommand(_Find(out));
    addSubcommand(_Coverage(out));
    addSubcommand(_Sample(out));
    addSubcommand(ShadersCheckCommand(out));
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

  /// The effects and feature bits of the programs that use it.
  final programFeatures = <String>{};

  /// For a geometry stage, the vertex stage a program pairs it with.
  FxShaderBlob? pairedVertex;

  /// The GLSL impellerc compiles: the translation, or for a geometry stage
  /// its fusion with the paired vertex stage.
  GlslShader translate() {
    if (stage != FxStage.geometry) {
      return translateDxbc(blob.dxbc, blob.bindings);
    }
    final vs = pairedVertex;
    if (vs == null) throw DxbcError('a geometry stage no program pairs');
    return fuseVertexGeometry(
      vs.dxbc,
      vs.bindings,
      blob.dxbc,
      blob.bindings,
    ).shader;
  }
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
    for (final n in shaderPacks) {
      final f = vfs.resolve(n);
      if (f == null) continue;
      final pack = FxPack.open(f.open(), s2ComputeEffects);
      final short = n
          .replaceFirst('MC2_pc_Shaders', '')
          .replaceFirst('.t3fxpack', '')
          .replaceFirst('_', '');
      final sums = <String>[];
      for (var i = 0; i < pack.shaders.length; i++) {
        final b = pack.shaderBlob(i);
        sums.add(dxbcChecksum(b.dxbc));
        out.putIfAbsent(
          sums.last,
          () => _Distinct(short, i, pack.shaders[i].stage, b),
        );
      }
      for (final prog in pack.programs) {
        final k = prog.key;
        final feats = [
          'effect ${k.effect}',
          ...s2FeatureNames(k.staticFeatures, k.dynamicFeatures),
        ];
        for (final pass in prog.passes) {
          for (final i in pass.shaders) {
            out[sums[i]]!.programFeatures.addAll(feats);
          }
          if (pass.geometry >= 0 && pass.vertex >= 0) {
            out[sums[pass.geometry]]!.pairedVertex ??= pack.shaderBlob(
              pass.vertex,
            );
          }
        }
      }
    }
  } finally {
    vfs.close();
  }
  return out;
}

class _Compile extends Command<int> {
  _Compile(this.out) {
    argParser
      ..addOption(
        'out',
        help:
            'Where to write compile-<offset>.json (default: \$MCSM_DATA/evidence/shaders).',
      )
      ..addOption('jobs', defaultsTo: '4')
      ..addOption(
        'offset',
        defaultsTo: '0',
        help: 'The first distinct shader (by checksum order).',
      )
      ..addOption('limit', help: 'How many distinct shaders (a bounded chunk).')
      ..addOption(
        'only',
        help:
            'A file of DXBC checksums, one per line, to compile instead of all '
            '(`mcsm shaders sample` writes one).',
      )
      ..addOption(
        'batch',
        defaultsTo: '100',
        help: 'Shaders per impellerc run.',
      );
  }
  final StringSink out;
  @override
  final name = 'compile';
  @override
  final description =
      "Translate distinct shaders of the five packs and compile them for Metal and Vulkan with the patched engine's "
      'impellerc (bundles of --batch entries, a failing batch retried entry by entry), then the MSL with '
      "Apple's Metal compiler on macOS; lists failures by cause.";
  @override
  String get invocation =>
      'mcsm shaders compile <s2 install> [--offset=N --limit=M]';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final imp = mcsmImpellerc();
    if (imp == null) {
      throw UsageException(
        "no patched engine's impellerc (PRISMARINE_IMPELLERC)",
        usage,
      );
    }
    final dir = argResults!['out'] as String? ?? mcsmPath('evidence/shaders');
    Directory(dir).createSync(recursive: true);
    final only = switch (argResults!['only'] as String?) {
      final String f => File(f).readAsLinesSync().map((l) => l.trim()).toSet(),
      null => null,
    };
    final all =
        _distinct(
            inst,
          ).entries.where((e) => only == null || only.contains(e.key)).toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    final offset = int.parse(argResults!['offset'] as String);
    final limit =
        int.tryParse(argResults!['limit'] as String? ?? '') ?? all.length;
    final todo = all.skip(offset).take(limit).toList();
    out.writeln(
      '${all.length} distinct shaders; compiling ${todo.length} from $offset',
    );
    final results = <String, Map<String, Object?>>{};
    final tmp = Directory.systemTemp.createTempSync('mcsm_shaders');
    final sw = Stopwatch()..start();
    final files = <String, (String, String)>{}; // checksum -> (file, stage)
    for (final MapEntry(key: sum, value: d) in todo) {
      final rec = <String, Object?>{'id': d.id, 'stage': d.stage.name};
      results[sum] = rec;
      try {
        if (d.stage == FxStage.geometry) rec['fused'] = true;
        final g = d.translate();
        rec['needs'] = g.engineNeeds.toList()..sort();
        rec['uniformBytes'] = g.uniformBytes;
        final f = '${tmp.path}/$sum.${g.inputType}';
        File(f).writeAsStringSync(g.source);
        files[sum] = (f, g.inputType);
      } on DxbcError catch (e) {
        rec['state'] = 'untranslated';
        rec['error'] = e.message;
      }
    }
    final keys = files.keys.toList();
    final size = int.parse(argResults!['batch'] as String);
    final batches = [
      for (var i = 0; i < keys.length; i += size)
        keys.sublist(i, (i + size).clamp(0, keys.length)),
    ];
    var next = 0;

    Future<String?> build(List<String> sums, int k) async {
      final spec = {
        for (final sm in sums)
          'g$sm': bundleEntry(files[sm]!.$1, files[sm]!.$2),
      };
      final r = await Process.run(imp, [
        '--sl=${tmp.path}/b$k.shaderbundle',
        '--shader-bundle=${jsonEncode(spec)}',
        ...impellercArgs,
      ]);
      if (r.exitCode == 0) return null;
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
      return msg.isEmpty ? 'impellerc exit ${r.exitCode}' : msg;
    }

    final metal = MetalCompiler.find();

    // The engine compiles the MSL at run time; Apple's compiler checks it.
    Future<void> checkMetal(int k) async {
      if (metal == null) return;
      final f = File('${tmp.path}/b$k.shaderbundle');
      for (final MapEntry(key: e, value: msl) in metalSources(
        f.readAsBytesSync(),
      ).entries) {
        final err = await metal.check(
          msl,
          '${tmp.path}/m$k.metal',
          metalCompileFlags(bundleEntryOptions),
        );
        final rec = results[e.substring(1)]!;
        if (err != null) {
          rec['state'] = 'failed';
          rec['error'] = 'metal: $err';
        }
      }
    }

    Future<void> worker(int k) async {
      while (next < batches.length) {
        final ids = batches[next++];
        if (await build(ids, k) == null) {
          for (final sm in ids) {
            results[sm]!['state'] = 'compiles';
          }
          await checkMetal(k);
          continue;
        }
        for (final sm in ids) {
          final err = await build([sm], k);
          results[sm]!['state'] = err == null ? 'compiles' : 'failed';
          if (err != null) {
            results[sm]!['error'] = err;
          } else {
            await checkMetal(k);
          }
        }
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
    File('$dir/compile-$offset.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'impellerc': imp,
        'options': bundleEntryOptions,
        'metalChecked': metal != null,
        'distinct': all.length,
        'offset': offset,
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
    argParser.addFlag(
      'float-controls',
      defaultsTo: false,
      help:
          "Vulkan's SignedZeroInfNanPreserve in the GLSL (for a backend check).",
    );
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
        final g = translateDxbc(
          d.blob.dxbc,
          d.blob.bindings,
          floatControls: argResults!['float-controls'] as bool,
        );
        File('${dir.path}/${d.id}.${g.inputType}').writeAsStringSync(g.source);
        File('${dir.path}/${d.id}.json').writeAsStringSync(
          jsonEncode({
            'textures': [for (final t in g.textures) t.toJson()],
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

/// Each sampler object with the push-constant member DXVK indexes its
/// sampler by: DXVK numbers a shader's samplers in slot order
/// [LOCAL DXVK shader dumps].
List<Map<String, Object?>> samplerMembers(FxShaderBlob blob, GlslShader g) {
  final declared = [
    for (final ins in DxProgram.decode(blob.dxbc).instructions)
      if (ins.op == DxOp.dclSampler) ins.operands[0].reg,
  ]..sort();
  return [
    for (final s in g.samplers)
      {...s.toJson(), 'member': declared.indexOf(s.slot)},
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
        // Exact, or off on at most a thousandth of what it covers (the RTX
        // driver's own mul+add fusion in DXVK's SPIR-V).
        final exactEnough =
            diff <= (covered ~/ 1000 > 10 ? covered ~/ 1000 : 10);
        if (covered >= minPx &&
            exactEnough &&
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

/// A sample of the distinct shaders for the compile check: every shader the
/// captures name, then, rarest kind first, shaders until each kind seen in
/// the packs appears [--per] times (each effect once). A kind is a stage, an
/// opcode, a texture or sampler type, an engine need, a program feature bit,
/// or a fused geometry stage.
class _Sample extends Command<int> {
  _Sample(this.out) {
    argParser
      ..addOption(
        'lists',
        help: 'Comma-separated list.txt files of captures (DXVK hashes).',
      )
      ..addOption('per', defaultsTo: '3')
      ..addOption('out', help: 'The checksum file to write (and <out>.json).');
  }
  final StringSink out;
  @override
  final name = 'sample';
  @override
  final description =
      'Choose a coverage sample of the distinct shaders for `compile --only`.';
  @override
  String get invocation => 'mcsm shaders sample <s2 install> --out=<file>';

  @override
  Future<int> run() async {
    final inst = openInstall(this);
    final all = _distinct(inst);
    final per = int.parse(argResults!['per'] as String);
    final kinds = <String, Set<String>>{}; // checksum -> kinds
    for (final MapEntry(key: sum, value: d) in all.entries) {
      final k = <String>{
        'stage ${d.stage.name}',
        for (final f in d.programFeatures) 'program $f',
        for (final i in DxProgram.decode(d.blob.dxbc).instructions)
          'op ${dxOpName(i.op)}',
      };
      try {
        final g = d.translate();
        k.addAll([
          for (final t in g.textures) 'texture ${t.type}',
          for (final sm in g.samplers)
            sm.comparison ? 'sampler comparison' : 'sampler',
          for (final n in g.engineNeeds) 'need $n',
          if (d.stage == FxStage.geometry) 'fused geometry',
        ]);
      } on DxbcError {
        k.add('untranslated');
      }
      kinds[sum] = k;
    }
    final picked = <String>{};
    final lists = (argResults!['lists'] as String? ?? '').split(',');
    for (final l in lists.where((l) => l.isNotEmpty)) {
      for (final h in File(l).readAsLinesSync()) {
        final sum = h.split('.').last.trim();
        if (all.containsKey(sum)) picked.add(sum);
      }
    }
    final fromCaptures = picked.length;
    final count = <String, int>{};
    void take(String sum) {
      if (!picked.add(sum)) return;
      for (final k in kinds[sum]!) {
        count[k] = (count[k] ?? 0) + 1;
      }
    }

    for (final sum in picked.toList()) {
      picked.remove(sum);
      take(sum);
    }
    final holders = <String, List<String>>{};
    for (final MapEntry(key: sum, value: ks) in kinds.entries) {
      for (final k in ks) {
        (holders[k] ??= []).add(sum);
      }
    }
    int want(String k) => k.startsWith('program effect') ? 1 : per;
    final order = holders.keys.toList()
      ..sort((a, b) {
        final c = holders[a]!.length.compareTo(holders[b]!.length);
        return c != 0 ? c : a.compareTo(b);
      });
    for (final k in order) {
      final cands = holders[k]!..sort();
      while ((count[k] ?? 0) < want(k) && (count[k] ?? 0) < cands.length) {
        // The candidate that helps the most kinds still short of their count.
        String? best;
        var bestGain = -1;
        for (final c in cands) {
          if (picked.contains(c)) continue;
          final gain = kinds[c]!.where((x) => (count[x] ?? 0) < want(x)).length;
          if (gain > bestGain) {
            best = c;
            bestGain = gain;
          }
        }
        if (best == null) break;
        take(best);
      }
    }
    final file = argResults!['out'] as String;
    File(file).writeAsStringSync('${(picked.toList()..sort()).join('\n')}\n');
    File('$file.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'distinct': all.length,
        'fromCaptures': fromCaptures,
        'picked': picked.length,
        'per': per,
        'kinds': {
          for (final k in order) k: [count[k] ?? 0, holders[k]!.length],
        },
      }),
    );
    out.writeln(
      '${picked.length} of ${all.length} shaders ($fromCaptures from the '
      'captures) cover ${holders.length} kinds',
    );
    return 0;
  }
}
