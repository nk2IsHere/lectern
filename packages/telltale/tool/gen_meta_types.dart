// Generates lib/src/meta/types/generated/<prefix>_types.g.dart from a local clone of
// iMrShadow/TelltaleToolKit (MIT): data/versiondb/global.vdb.json + a per-game list.
// Usage (from packages/telltale):
//   dart run tool/gen_meta_types.dart <ttk-dir> <ttk-commit> minecraft-story-mode-2015.vdb.json s1
//   dart run tool/gen_meta_types.dart <ttk-dir> <ttk-commit> minecraft-story-mode-season-2-2017.vdb.json s2 \
//     --fallback=minecraft-story-mode-2015.vdb.json --picks=tool/s2_picks.txt
// --picks: `Type=crchex` lines (or `;`-separated) that choose a version over the
// season list (the versions the game's own class tables hold, where TTK's
// season list is wrong or silent). --fallback: another season's list, for
// ambiguous types this season's list doesn't name (nested ::Sample, Entry...).
// Data only — no TTK code is used. See docs/superpowers/specs/2026-10-10-slice-converters-design.md (R1).
import 'dart:convert';
import 'dart:io';

List<String> splitArgs(String s) {
  final out = <String>[];
  var depth = 0, cur = StringBuffer();
  for (final ch in s.split('')) {
    if (ch == '<') depth++;
    if (ch == '>') depth--;
    if (ch == ',' && depth == 0) {
      out.add(cur.toString());
      cur = StringBuffer();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString());
  return out;
}

(String, List<String>)? templ(String t) {
  final m = RegExp(r'^([A-Za-z_:0-9]+)<(.*)>$').firstMatch(t);
  return m == null ? null : (m[1]!, splitArgs(m[2]!));
}

const intrinsics = {
  'int8',
  'uint8',
  'char',
  'unsignedchar',
  'int16',
  'short',
  'uint16',
  'unsignedshort',
  'ushort',
  'int',
  'int32',
  'long',
  'uint32',
  'unsignedint',
  'unsignedlong',
  'int64',
  '__int64',
  'uint64',
  'unsigned__int64',
  'float',
  'double',
  'bool',
  'String',
  'Symbol',
  'Flags',
};
const containers = {
  'DCArray',
  'List',
  'Deque',
  'Set',
  'StdList',
  'StdVector',
  'Queue',
  'Map',
  'StdMap',
  'SArray',
};

void main(List<String> args) {
  final a = args.where((x) => !x.startsWith('--')).toList();
  String? opt(String name) {
    for (final x in args) {
      if (x.startsWith('--$name=')) return x.substring(name.length + 3);
    }
    return null;
  }

  final ttk = a[0], commit = a[1], seasonFile = a[2], prefix = a[3];
  final fallbackFile = opt('fallback'), picksFile = opt('picks');
  Map<String, int> vdb(String file) =>
      (jsonDecode(File('$ttk/data/versiondb/$file').readAsStringSync()) as Map)
          .map((k, v) => MapEntry((k as String).replaceAll(' ', ''), v as int));
  final fallback = fallbackFile == null ? <String, int>{} : vdb(fallbackFile);
  final picks = <String, int>{
    if (picksFile != null)
      for (final kv
          in File(picksFile)
              .readAsStringSync()
              .split(RegExp(r'[;\n]'))
              .map((e) => e.trim())
              .where((e) => e.contains('=') && !e.startsWith('#')))
        kv.split('=')[0].replaceAll(' ', ''): int.parse(
          kv.split('=')[1],
          radix: 16,
        ),
  };
  final global =
      jsonDecode(File('$ttk/data/versiondb/global.vdb.json').readAsStringSync())
          as List;
  final season =
      (jsonDecode(File('$ttk/data/versiondb/$seasonFile').readAsStringSync())
              as Map)
          .map((k, v) => MapEntry((k as String).replaceAll(' ', ''), v as int));
  final byType = <String, Map<int, List<Map<String, dynamic>>>>{};
  for (final e in global.cast<Map<String, dynamic>>()) {
    byType.putIfAbsent(
      (e['type'] as String).replaceAll(' ', ''),
      () => {},
    )[e['crc32'] as int] = (e['members'] as List)
        .cast<Map<String, dynamic>>();
  }
  String sig(List<Map<String, dynamic>> ms) => ms
      .map(
        (m) =>
            '${m['name']}:${(m['type'] as String).replaceAll(' ', '')}:${(m['flags'] as int) & 1}',
      )
      .join('|');

  final chosen = <String, (int, List<Map<String, dynamic>>)>{};
  final missing = <String>{};
  final allNames = <String>{...season.keys};
  void want(String type) {
    final t = type.replaceAll(' ', '');
    allNames.add(t);
    if (chosen.containsKey(t) ||
        missing.contains(t) ||
        intrinsics.contains(t)) {
      return;
    }
    final tp = templ(t);
    if (tp != null &&
        (containers.contains(tp.$1) ||
            tp.$1 == 'Handle' ||
            tp.$1 == 'HandleLock' ||
            tp.$1 == 'Ptr')) {
      if (tp.$1 == 'Ptr' || tp.$1 == 'Handle' || tp.$1 == 'HandleLock') return;
      final args = tp.$1 == 'SArray'
          ? [tp.$2.first]
          : tp.$2.where((x) => !x.startsWith('less<'));
      args.forEach(want);
      return;
    }
    final versions = byType[t];
    if (versions == null) {
      missing.add(t);
      return;
    }
    int crc;
    if (picks.containsKey(t) && versions.containsKey(picks[t])) {
      crc = picks[t]!;
    } else if (season.containsKey(t)) {
      crc = season[t]!;
    } else if (versions.length == 1 ||
        versions.values.map(sig).toSet().length == 1) {
      crc = versions.keys.first;
    } else if (fallback.containsKey(t) && versions.containsKey(fallback[t])) {
      crc = fallback[t]!;
    } else {
      missing.add('$t (ambiguous: ${versions.length} versions)');
      return;
    }
    final members = versions[crc];
    if (members == null) {
      missing.add('$t@${crc.toRadixString(16)}');
      return;
    }
    chosen[t] = (crc, members);
    for (final m in members) {
      want(m['type'] as String);
    }
    if (tp != null) {
      tp.$2.where((x) => !RegExp(r'^\d+$').hasMatch(x)).forEach(want);
    }
  }

  season.keys.forEach(want);
  picks.keys.forEach(want);
  // Type names are resolved from CRC64 (PropertySet value types, polymorphic classes),
  // so include every spelling the source data knows, not only this season's closure.
  for (final e in global.cast<Map<String, dynamic>>()) {
    allNames.add((e['type'] as String).replaceAll(' ', ''));
    for (final m in (e['members'] as List).cast<Map<String, dynamic>>()) {
      allNames.add((m['type'] as String).replaceAll(' ', ''));
    }
  }
  final names = chosen.keys.toList()..sort();
  String q(String s) => "'${s.replaceAll(r'$', r'\$').replaceAll("'", r"\'")}'";
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_meta_types.dart — do not edit.')
    ..writeln('// Source data: iMrShadow/TelltaleToolKit @$commit')
    ..writeln(
      '//   data/versiondb/global.vdb.json + data/versiondb/$seasonFile',
    );
  if (fallbackFile != null) {
    b.writeln(
      '//   ambiguous types this list lacks: data/versiondb/$fallbackFile',
    );
  }
  if (picksFile != null) {
    b.writeln(
      '//   versions from the game\'s class tables: packages/telltale/$picksFile',
    );
  }
  b
    ..writeln(
      '// TelltaleToolKit is MIT licensed, Copyright (c) 2025-2026 Ivan Panayotov;',
    )
    ..writeln('// full license text: packages/telltale/THIRD_PARTY_NOTICES.md.')
    ..writeln('// ignore_for_file: lines_longer_than_80_chars')
    ..writeln()
    ..writeln("import '../member.dart';")
    ..writeln()
    ..writeln('const ${prefix}TypeVersions = <String, int>{');
  for (final n in names) {
    b.writeln(
      '  ${q(n)}: 0x${chosen[n]!.$1.toRadixString(16).padLeft(8, '0')},',
    );
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('const ${prefix}TypeMembers = <String, List<MemberDesc>>{');
  for (final n in names) {
    b.writeln('  ${q(n)}: [');
    for (final m in chosen[n]!.$2) {
      b.writeln(
        '    MemberDesc(${q(m['name'] as String)}, ${q((m['type'] as String).replaceAll(' ', ''))}, '
        '0x${(m['flags'] as int).toRadixString(16)}),',
      );
    }
    b.writeln('  ],');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('const ${prefix}TypeNames = <String>[');
  for (final n in (allNames.toList()..sort())) {
    b.writeln('  ${q(n)},');
  }
  b.writeln('];');
  File(
    'lib/src/meta/types/generated/${prefix}_types.g.dart',
  ).writeAsStringSync(b.toString());
  stderr.writeln(
    'generated ${names.length} types; missing ${missing.length}: ${missing.toList()..sort()}',
  );
}
