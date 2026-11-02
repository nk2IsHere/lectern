// setpref.dart <in prefs.prop> <out prefs.prop> <Render Quality 1-9> [--season=s1|s2]:
// a copy of the game's prefs.prop with the int32 key "Render Quality" set (the
// VM's is C:\Users\mcsm\Documents\Telltale Games\s1\prefs.prop; --season
// picks the type registry, default s1). Run from the repo root:
// dart --packages=.dart_tool/package_config.json tools/oracle/setpref.dart …
import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final a = args.where((x) => !x.startsWith('--')).toList();
  final season =
      args
          .where((x) => x.startsWith('--season='))
          .map((x) => GameProfile.bySeason(x.substring(9)))
          .firstOrNull ??
      GameProfile.defaultSeason;
  final reg = MetaTypeRegistry.of(season);
  final bytes = File(a[0]).readAsBytesSync();
  final f = MetaFile.parse(MemoryByteSource(Uint8List.fromList(bytes)), reg);
  final root = f.root as MetaPropertySet;
  final key = crc64OfName('Render Quality');
  for (final g in root.groups) {
    g.entries.removeWhere((e) => e.$1 == key);
  }
  final v = int.parse(a[2]);
  var g = root.groups.where((g) => g.typeName == 'int32').firstOrNull;
  if (g == null) {
    g = MetaPropGroup('int32', <(int, Object?)>[]);
    root.groups.add(g);
  }
  g.entries.add((key, v));
  final out = f.toBytes();
  File(a[1]).writeAsBytesSync(out);
  final back =
      MetaFile.parse(MemoryByteSource(out), reg).root as MetaPropertySet;
  for (final g in back.groups) {
    for (final e in g.entries) {
      if (e.$1 == key) print('check ${g.typeName} ${e.$2}');
    }
  }
}
