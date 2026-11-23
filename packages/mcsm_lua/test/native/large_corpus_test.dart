@Tags(['oracle', 'gamedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The native compiler against the reference oracle's luac on large corpora
/// (read from the drive, never committed).
void main() {
  final oracle =
      Platform.environment['MCSM_LUA52F'] ?? mcsmPath('tools/lua52f');
  final suite = mcsmPath('reference/lua-5.2.2-tests');
  final snippets = mcsmPath('research/2026-10-12/sp4/dlog_snippets.rec');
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
    skip: File('$oracle/luac52f').existsSync() && Directory(suite).existsSync()
        ? false
        : 'no oracle or test suite',
  );

  test(
    'all S1 dialog snippets compile to the oracle\'s bytes',
    () {
      final out = '${tmp.path}/snippets.dumps';
      final r = Process.runSync('$oracle/lua52f', [
        compileSnippets,
        snippets,
        out,
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect('${r.stdout}', contains('2811 snippets, 0 failed'));
      final rec = File(snippets).readAsBytesSync();
      final dumps = File(out).readAsBytesSync();
      var ri = 0, di = 0, n = 0;
      (String, int) header(Uint8List b, int at) {
        final nl = b.indexOf(10, at);
        return (String.fromCharCodes(b, at, nl), nl + 1);
      }

      while (ri < rec.length) {
        final (h, next) = header(rec, ri);
        final len = int.parse(h.split(' ').last);
        final text = String.fromCharCodes(rec, next, next + len);
        ri = next + len;
        final (dh, dnext) = header(dumps, di);
        final dlen = int.parse(dh.split(' ').last);
        final want = Uint8List.sublistView(dumps, dnext, dnext + dlen);
        di = dnext + dlen;
        final ours = dumpChunk(compiler.compile(text, '=snippet'));
        expect(same(ours, want), isTrue, reason: 'snippet $n: $text');
        n++;
      }
      expect(n, 2811);
      print('snippets: $n byte-identical');
    },
    skip: File('$oracle/lua52f').existsSync() && File(snippets).existsSync()
        ? false
        : 'no oracle or snippets',
  );
}
