import 'dart:convert';
import 'dart:typed_data';

import '../crypto/blowfish.dart';
import '../errors.dart';
import '../lua/lua52.dart';
import '../lua/lua_eval.dart';
import '../lua/lua_file.dart';

enum EnableMode { constant, bootable, localization }

/// One `RegisterSetDescription` call (docs/formats/lua-and-resdesc.md).
class ArchiveSet {
  const ArchiveSet({
    required this.name,
    String? setName,
    required this.logicalName,
    required this.logicalDestination,
    required this.priority,
    required this.enableMode,
    required this.version,
    required this.descriptionPriority,
    required this.gameDataPriority,
    required this.archives,
    required this.descriptor,
  }) : setName = setName ?? name;

  factory ArchiveSet.fromTable(LuaTable t, {required String descriptor}) {
    Never bad(String what) =>
        throw TelltaleFormatError('resdesc $what', source: descriptor);
    String str(String k, [String? orElse]) => switch (t[k]) {
      final String s => s,
      null when orElse != null => orElse,
      _ => bad('field "$k" missing or not a string'),
    };
    int number(String k, [int? orElse]) => switch (t[k]) {
      final num n => n.toInt(),
      null when orElse != null => orElse,
      _ => bad('field "$k" missing or not a number'),
    };
    // Optional: some sets (e.g. per-episode language sets) have no game data.
    final archives = t['gameDataArchives'] ?? LuaTable();
    if (archives is! LuaTable) bad('field "gameDataArchives" is not a table');
    final modeName = str('enableMode');
    final mode =
        EnableMode.values.where((m) => m.name == modeName).firstOrNull ??
        bad('unknown enableMode "$modeName"');
    final name = str('name');
    return ArchiveSet(
      name: name,
      // The resource set this description joins (the engine's
      // `ResourceSetCreate(set.setName, …)`); patches name the set they patch.
      setName: str('setName', name),
      logicalName: str('logicalName'),
      logicalDestination: str('logicalDestination', '<>'),
      priority: number('priority'),
      enableMode: mode,
      version: str('version', ''),
      descriptionPriority: number('descriptionPriority', 0),
      gameDataPriority: number('gameDataPriority', 0),
      archives: [
        for (final a in archives.toList())
          if (a is String)
            a.substring(a.lastIndexOf(RegExp(r'[/\\]')) + 1)
          else
            bad('archive entry not a string'),
      ],
      descriptor: descriptor,
    );
  }

  final String name, logicalName, logicalDestination, version, descriptor;

  /// The resource set enabled by name (`ResourceSetEnable`): every description
  /// with this setName is applied with it (exe-embedded `AssembleResources`).
  final String setName;
  final int priority, descriptionPriority, gameDataPriority;
  final EnableMode enableMode;
  final List<String> archives;
}

final _token = RegExp(
  r'''\s+|--[^\n]*|"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|(-?\d+(?:\.\d+)?)|([A-Za-z_][A-Za-z0-9_]*)|(\.\.|[=.{}(),;])''',
);

String _unescape(String s) => s.replaceAllMapped(
  RegExp(r'\\(.)'),
  (m) => switch (m[1]!) {
    'n' => '\n',
    't' => '\t',
    'r' => '\r',
    final c => c,
  },
);

/// Evaluates the restricted Lua of `_resdesc_*.lua` source files and returns
/// the tables passed to `RegisterSetDescription`.
List<LuaTable> evalResdescSource(String src, {String source = '?'}) {
  final toks = <(String kind, Object value, int line)>[];
  var pos = 0, line = 1;
  while (pos < src.length) {
    final m = _token.matchAsPrefix(src, pos);
    if (m == null) {
      throw TelltaleFormatError(
        'unexpected character on line $line',
        source: source,
        offset: pos,
      );
    }
    final text = m[0]!;
    if (m[1] != null || m[2] != null) {
      toks.add(('str', _unescape(m[1] ?? m[2]!), line));
    } else if (m[3] != null) {
      toks.add((
        'num',
        m[3]!.contains('.') ? double.parse(m[3]!) : int.parse(m[3]!),
        line,
      ));
    } else if (m[4] != null) {
      toks.add(('name', m[4]!, line));
    } else if (m[5] != null) {
      toks.add(('sym', m[5]!, line));
    }
    line += '\n'.allMatches(text).length;
    pos = m.end;
  }

  var i = 0;
  Never fail(String msg) => throw TelltaleFormatError(
    '$msg on line ${i < toks.length ? toks[i].$3 : line}',
    source: source,
  );
  bool isSym(String s) =>
      i < toks.length && toks[i].$1 == 'sym' && toks[i].$2 == s;
  void expectSym(String s) => isSym(s) ? i++ : fail('expected "$s"');
  String name() => i < toks.length && toks[i].$1 == 'name'
      ? toks[i++].$2 as String
      : fail('expected a name');

  final vars = <String, Object?>{'_currentDirectory': ''};
  final registered = <LuaTable>[];
  String show(Object? v) =>
      v is double && v == v.truncateToDouble() ? '${v.toInt()}' : '$v';
  late final Object? Function() expr;

  Object? term() {
    if (i >= toks.length) fail('unexpected end');
    final (kind, value, _) = toks[i];
    if (kind == 'str' || kind == 'num') {
      i++;
      return value;
    }
    if (isSym('{')) {
      i++;
      final t = LuaTable();
      var n = 0;
      while (!isSym('}')) {
        t[++n] = expr();
        if (!isSym('}')) expectSym(',');
      }
      i++;
      return t;
    }
    final id = name();
    return switch (id) {
      'true' => true,
      'false' => false,
      'nil' => null,
      _ when vars.containsKey(id) => vars[id],
      _ => fail('unknown variable "$id"'),
    };
  }

  expr = () {
    var v = term();
    while (isSym('..')) {
      i++;
      v = '${show(v)}${show(term())}';
    }
    return v;
  };

  while (i < toks.length) {
    if (isSym(';')) {
      i++;
      continue;
    }
    final id = name();
    if (id == 'local') {
      final v = name();
      expectSym('=');
      vars[v] = expr();
    } else if (isSym('.')) {
      i++;
      final field = name();
      expectSym('=');
      final target = vars[id];
      if (target is! LuaTable) fail('"$id" is not a table');
      target[field] = expr();
    } else if (isSym('(')) {
      i++;
      final arg = vars[name()];
      expectSym(')');
      if (id != 'RegisterSetDescription' || arg is! LuaTable) {
        fail('unsupported call "$id"');
      }
      registered.add(arg);
    } else {
      fail('unsupported statement starting with "$id"');
    }
  }
  return registered;
}

/// Reads one resource descriptor file (encrypted or plain; source or bytecode).
List<ArchiveSet> readResdesc(
  Uint8List file,
  Blowfish cipher, {
  required String descriptor,
}) {
  final d = decodeLua(file, cipher, source: descriptor);
  final List<LuaTable> tables;
  if (d.form == LuaForm.source) {
    tables = evalResdescSource(
      utf8.decode(d.bytes, allowMalformed: true),
      source: descriptor,
    );
  } else {
    tables = [];
    final env = LuaTable()
      ..['_currentDirectory'] = ''
      ..['RegisterSetDescription'] = (List<Object?> args) {
        final t = args.isEmpty ? null : args.first;
        if (t is! LuaTable) {
          throw TelltaleFormatError(
            'RegisterSetDescription without a table',
            source: descriptor,
          );
        }
        tables.add(t);
        return const <Object?>[];
      };
    runStraightLine(
      LuaChunk.parse(d.bytes, source: descriptor).main,
      env,
      source: descriptor,
    );
  }
  return [
    for (final t in tables) ArchiveSet.fromTable(t, descriptor: descriptor),
  ];
}
