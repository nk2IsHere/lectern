@Tags(['oracle', 'slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The native compiler against the reference oracle's luac on the Lua 5.2.2
/// test suite, which research/2026-10-12/sp4/fetch_lua_tests.sh puts beside
/// the oracle, and on the Lua snippets of S1's dialogs in the game folder.
void main() {
  final oracle =
      Platform.environment['MCSM_LUA52F'] ?? mcsmPath('tools/lua52f');
  final suite = '$oracle/lua-5.2.2-tests';
  const compileSnippets = '../../research/2026-10-12/sp4/compile_snippets.lua';
  const compiler = NativeLuaCompiler(mode: LuaNumberMode.float32);
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_luac'));
  tearDown(() => tmp.deleteSync(recursive: true));

  bool same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  test(
    'the Lua 5.2.2 test suite compiles to luac\'s bytes',
    () {
      final files = Directory(suite)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.lua'))
          .toList();
      expect(files.length, 27);
      for (final f in files) {
        final out = '${tmp.path}/x.luac';
        final r = Process.runSync('$oracle/luac52f', ['-o', out, f.path]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        // luaL_loadfilex drops a first line starting with '#' (keeping its newline).
        var text = String.fromCharCodes(f.readAsBytesSync());
        if (text.startsWith('#')) {
          text = '\n${text.substring(text.indexOf('\n') + 1)}';
        }
        final ours = dumpChunk(compiler.compile(text, '@${f.path}'));
        expect(same(ours, File(out).readAsBytesSync()), isTrue, reason: f.path);
      }
      print('suite: ${files.length} files byte-identical');
    },
    skip: !File('$oracle/luac52f').existsSync()
        ? 'no oracle at $oracle'
        : !Directory(suite).existsSync()
        ? 'no Lua 5.2.2 test suite at $suite'
        : false,
  );

  test(
    'all S1 dialog snippets compile to the oracle\'s bytes',
    () {
      final texts = s1DialogSnippets();
      final rec = '${tmp.path}/snippets.rec';
      final records = BytesBuilder();
      for (final t in texts) {
        final b = utf8.encode(t);
        records
          ..add(utf8.encode('snippet ${b.length}\n'))
          ..add(b);
      }
      File(rec).writeAsBytesSync(records.takeBytes());
      final out = '${tmp.path}/snippets.dumps';
      final r = Process.runSync('$oracle/lua52f', [compileSnippets, rec, out]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect('${r.stdout}', contains('${texts.length} snippets, 0 failed'));
      final dumps = File(out).readAsBytesSync();
      var di = 0;
      (String, int) header(Uint8List b, int at) {
        final nl = b.indexOf(10, at);
        return (String.fromCharCodes(b, at, nl), nl + 1);
      }

      for (final (n, text) in texts.indexed) {
        final (dh, dnext) = header(dumps, di);
        final dlen = int.parse(dh.split(' ').last);
        final want = Uint8List.sublistView(dumps, dnext, dnext + dlen);
        di = dnext + dlen;
        final ours = dumpChunk(compiler.compile(text, '=snippet'));
        expect(same(ours, want), isTrue, reason: 'snippet $n: $text');
      }
      // Each S1 dialog's scripts and visibility conditions, distinct.
      expect(texts.length, greaterThan(1500));
      print('snippets: ${texts.length} byte-identical');
    },
    skip: !File('$oracle/lua52f').existsSync()
        ? 'no oracle at $oracle'
        : !Directory('${gameDir()}/s1/flows').existsSync()
        ? 'no S1 flows in ${gameDir()}'
        : false,
  );
}

/// The Lua of every S1 dialog in the game folder's S1 overlays, distinct and
/// in order: script nodes as they are, visibility conditions with the
/// engine's `return ` prefix unless they hold one [EXE 0x9e2ea0].
List<String> s1DialogSnippets() {
  final out = <String>{};
  void walk(Object? o, bool visibility) {
    if (o is Map) {
      for (final MapEntry(:key, :value) in o.entries) {
        if (key == 'script' && value is String) {
          final t = value.trim();
          if (t.isEmpty) continue;
          out.add(
            visibility && !value.contains('return ') ? 'return $t' : value,
          );
        } else {
          walk(value, key == 'visibility');
        }
      }
    } else if (o is List) {
      for (final v in o) {
        walk(v, visibility);
      }
    }
  }

  final overlays = [
    for (final d in Directory(gameDir()).listSync().whereType<Directory>())
      if (RegExp(
        r'^(s1|ep10\d)$',
      ).hasMatch(d.uri.pathSegments.lastWhere((s) => s.isNotEmpty)))
        d.path,
  ]..sort();
  for (final o in overlays) {
    final flows = Directory('$o/flows');
    if (!flows.existsSync()) continue;
    final files = flows.listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      if (f.path.endsWith('.flow.json')) {
        walk(jsonDecode(f.readAsStringSync()), false);
      }
    }
  }
  return out.toList();
}
