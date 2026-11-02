// S2 survey probe: undump every decrypted script in <dir> with mcsm_lua,
// re-dump and compare bytes, and list the _ENV globals each script reads
// (GETTABUP _ENV "<name>") and writes (SETTABUP _ENV "<name>").
// dart --packages=<worktree>/.dart_tool/package_config.json lua_scan.dart <dir> <out.json>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';

void main(List<String> args) {
  final dir = Directory(args[0]);
  var ok = 0, exact = 0;
  final fails = <String, String>{};
  final reads = <String, Map<String, int>>{}; // name -> file -> count
  final writes = <String, Set<String>>{};
  for (final f in dir.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final bytes = f.readAsBytesSync();
    LuaProto p;
    try {
      p = undumpChunk(bytes, '@$name');
      ok++;
    } catch (e) {
      fails[name] = '$e';
      continue;
    }
    final re = dumpChunk(p);
    if (_eq(re, bytes)) exact++;
    void walk(LuaProto q) {
      final env = [
        for (var i = 0; i < q.upvalues.length; i++)
          if (q.upvalues[i].name == '_ENV') i,
      ];
      for (final ins in q.code) {
        final op = ins & 0x3F;
        if (op == Op.GETTABUP && env.contains(argB(ins))) {
          final c = argC(ins);
          if (c & 0x100 != 0) {
            final k = q.constants[c & 0xFF];
            if (k is String) {
              (reads[k] ??= {})[name] = ((reads[k] ??= {})[name] ?? 0) + 1;
            }
          }
        } else if (op == Op.SETTABUP && env.contains((ins >> 6) & 0xFF)) {
          final b = argB(ins);
          if (b & 0x100 != 0) {
            final k = q.constants[b & 0xFF];
            if (k is String) (writes[k] ??= {}).add(name);
          }
        }
      }
      q.protos.forEach(walk);
    }

    walk(p);
  }
  File(args[1]).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
    'files': ok + fails.length,
    'undumped': ok,
    'redump_exact': exact,
    'fails': fails,
    'reads': reads,
    'writes': {for (final e in writes.entries) e.key: e.value.toList()},
  }));
  print('files ${ok + fails.length} undumped $ok redump-exact $exact '
      'fails ${fails.length} reads ${reads.length} writes ${writes.length}');
}

bool _eq(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
