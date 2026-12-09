@Tags(['oracle', 'slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Shipped game bytecode run under a recording stub API, in the reference
/// oracle and in mcsm_lua: the traces must be identical. The chunks are the
/// scripts of Ep101's overlay stack in the game folder and the stub API the
/// exe's engine names its manifest holds, both written into a folder of the
/// test's own for the run.
void main() {
  final oracle =
      Platform.environment['MCSM_LUA52F'] ?? mcsmPath('tools/lua52f');
  final ep101 =
      Platform.environment['MCSM_EP101_SLICE'] ?? convertedSlice('ep101_male');
  final manifest = overlayGameFile(ep101, 'manifest.json');
  final skip = !File('$oracle/lua52f').existsSync()
      ? 'no oracle at $oracle'
      : manifest == null
      ? 'no Ep101 slice at $ep101'
      : false;

  // The chunks as `<name>.lua` and the engine names one per line, as the
  // harness reads them.
  final input = Directory.systemTemp.createTempSync('mcsm_trace_in');
  tearDownAll(() => input.deleteSync(recursive: true));
  final chunkDir = '${input.path}/scripts';
  final regTable = '${input.path}/engine_api.tsv';
  setUpAll(() {
    if (skip != false) return;
    Directory(chunkDir).createSync();
    for (final f in sliceFiles(ep101, 'scripts')) {
      if (!f.baseName.endsWith('.luac')) continue;
      final name = f.baseName.substring(0, f.baseName.length - 1);
      File('$chunkDir/$name').writeAsBytesSync(f.bytes());
    }
    final api = (jsonDecode(manifest!.readAsString()) as Map)['engineApi'];
    File(regTable).writeAsStringSync('${(api as List).join('\n')}\n');
  });

  /// Addresses differ between builds (ids here, pointers there).
  String norm(String s) => s.replaceAll(
    RegExp(r'(table|function|thread|userdata): (0x)?[0-9a-fA-F]+'),
    r'$1: ADDR',
  );

  (List<String>, Duration) runOracle(
    String dir,
    String mode,
    List<String> roots,
    Directory tmp,
  ) {
    final out = '${tmp.path}/oracle_$mode.txt';
    final sw = Stopwatch()..start();
    final r = Process.runSync('$oracle/lua52f', [
      'test/support/trace_prelude_oracle.lua',
      dir,
      regTable,
      out,
      mode,
      'test/support/trace_harness.luac',
      ...roots,
    ]);
    sw.stop();
    if (r.exitCode != 0) fail('oracle failed: ${r.stderr}');
    return (File(out).readAsLinesSync(), sw.elapsed);
  }

  (List<String>, Duration) runOurs(
    String dir,
    String mode,
    List<String> roots,
  ) {
    final files = <String, String>{};
    for (final e in Directory(dir).listSync()) {
      final name = e.uri.pathSegments.last;
      if (e is File && name.toLowerCase().endsWith('.lua')) {
        files[name.toLowerCase()] = name;
      }
    }
    final names = [
      for (final line in File(regTable).readAsLinesSync())
        if (line.isNotEmpty) line.split('\t').first,
    ];
    final vm = LuaVm(config: LuaProfile.stock);
    final g = vm.globals;
    final trace = <String>[];
    LuaTable list(Iterable<String> xs) {
      final t = LuaTable();
      var i = 1;
      for (final x in xs) {
        t.setInt(i++, x);
      }
      return t;
    }

    // Same globals, in the same order, as the oracle's lua.c + prelude.
    g.set('arg', LuaTable());
    g.set(
      'host_out',
      LuaNative((L) {
        trace.add(L.checkString(1));
        return 0;
      }),
    );
    g.set(
      'host_read',
      LuaNative((L) {
        final n = L.checkString(1).toLowerCase();
        final real = files[n] ?? files['$n.lua'];
        L.push(
          real == null
              ? null
              : String.fromCharCodes(File('$dir/$real').readAsBytesSync()),
        );
        return 1;
      }),
    );
    g.set(
      'host_engine',
      LuaNative((L) {
        L.push(list(names));
        return 1;
      }),
    );
    g.set(
      'host_list',
      LuaNative((L) {
        L.push(list(files.values.toList()..sort()));
        return 1;
      }),
    );
    g.set('HARNESS_MODE', mode);
    g.set('HARNESS_ROOTS', list(roots));
    final harness = vm.load(
      File('test/support/trace_harness.luac').readAsBytesSync(),
      '@trace_harness.luac',
    );
    final sw = Stopwatch()..start();
    vm.call(harness, const []);
    sw.stop();
    return (trace, sw.elapsed);
  }

  void compare(List<String> want, List<String> got, String what) {
    final n = want.length < got.length ? want.length : got.length;
    for (var i = 0; i < n; i++) {
      if (norm(want[i]) != norm(got[i])) {
        fail(
          '$what differs at line ${i + 1}:\n  oracle: ${want[i]}\n  ours:   ${got[i]}',
        );
      }
    }
    expect(got.length, want.length, reason: '$what line count');
  }

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_trace'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('boot scripts (Ep101 mount) trace identically', () {
    const roots = [
      '_system.lua',
      '_engine.lua',
      'Project.lua',
      'EpisodeSystem.lua',
    ];
    final (want, tw) = runOracle(chunkDir, 'boot', roots, tmp);
    final (got, tg) = runOurs(chunkDir, 'boot', roots);
    print(
      'boot: ${want.length} lines; oracle ${tw.inMilliseconds} ms (process), ours ${tg.inMilliseconds} ms',
    );
    compare(want, got, 'boot trace');
  }, skip: skip);

  test('every S1 main chunk of the game folder traces identically', () {
    final (want, tw) = runOracle(chunkDir, 'each', const [], tmp);
    final (got, tg) = runOurs(chunkDir, 'each', const []);
    print(
      'each: ${want.length} lines; oracle ${tw.inMilliseconds} ms (process), ours ${tg.inMilliseconds} ms',
    );
    compare(want, got, 'each trace');
  }, skip: skip);
}
