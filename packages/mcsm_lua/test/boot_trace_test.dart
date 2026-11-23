@Tags(['oracle', 'gamedata'])
library;

import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// Shipped game bytecode run under a recording stub API, in the reference
/// oracle and in mcsm_lua: the traces must be identical. Inputs (decrypted
/// chunks, the exe's registration table) and the traces stay off-repo.
void main() {
  final oracle =
      Platform.environment['MCSM_LUA52F'] ?? mcsmPath('tools/lua52f');
  final sp4 = mcsmPath('research/2026-10-12/sp4');
  final regTable = '$sp4/s1_lua_reg_table.tsv';
  final bootDir = '$sp4/lua101';
  final eachDir = mcsmPath('research/2026-10-10/narrative/lua-s1');
  final skip = !File('$oracle/lua52f').existsSync()
      ? 'no oracle at $oracle'
      : !File(regTable).existsSync() || !Directory(bootDir).existsSync()
      ? 'no game chunks'
      : false;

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
    final (want, tw) = runOracle(bootDir, 'boot', roots, tmp);
    final (got, tg) = runOurs(bootDir, 'boot', roots);
    print(
      'boot: ${want.length} lines; oracle ${tw.inMilliseconds} ms (process), ours ${tg.inMilliseconds} ms',
    );
    compare(want, got, 'boot trace');
  }, skip: skip);

  test('every S1 winner main chunk traces identically', () {
    final (want, tw) = runOracle(eachDir, 'each', const [], tmp);
    final (got, tg) = runOurs(eachDir, 'each', const []);
    print(
      'each: ${want.length} lines; oracle ${tw.inMilliseconds} ms (process), ours ${tg.inMilliseconds} ms',
    );
    compare(want, got, 'each trace');
  }, skip: skip);
}
