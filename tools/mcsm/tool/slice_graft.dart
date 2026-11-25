// Grafts files a fresh reslice added into an existing slice, without a full
// reslice: the files of <fresh> whose slice-relative path matches the
// pattern are copied into <slice>, the manifest records that made them
// (assets by source and kind, the per-extension file lists) are merged in,
// and the manifest's symbols take the fresh slice's names it lacked (an
// episode's copy: its assets.json takes the grafted assets; its cooked
// symbols are made again when it is taken back).
//
//   dart run tool/slice_graft.dart <fresh slice> <slice> <path regex>
//
// For files a slicer fix adds (the closing-credits dialogs: flow, record,
// English landb and chore). Run it on an episode's copy (mcsm game copy),
// then put it back (mcsm game take); it never touches <fresh>.
import 'dart:convert';
import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/slice/slice_records_fold.dart';

void main(List<String> args) {
  if (args.length != 3) {
    stderr.writeln(
      'usage: slice_graft.dart <fresh slice> <slice> <path regex>',
    );
    exit(64);
  }
  final fresh = args[0], slice = args[1];
  final pattern = RegExp(args[2]);
  final copied = <String>{};
  for (final e in Directory(fresh).listSync(recursive: true)) {
    if (e is! File) continue;
    final rel = e.path.substring(fresh.length + 1);
    if (!pattern.hasMatch(rel)) continue;
    final to = File('$slice/$rel');
    if (to.existsSync()) continue;
    to.parent.createSync(recursive: true);
    e.copySync(to.path);
    copied.add(rel);
    print('+ $rel');
  }
  if (copied.isEmpty) {
    print('nothing to graft');
    return;
  }
  const enc = JsonEncoder.withIndent(' ');
  final fm = jsonDecode(File('$fresh/manifest.json').readAsStringSync()) as Map;
  final mf = File('$slice/manifest.json');
  final m = jsonDecode(mf.readAsStringSync()) as Map;
  // A game folder episode's copy lists its assets in assets.json: the
  // grafted ones join it there.
  final listed = File('$slice/$assetsFile');
  if (listed.existsSync()) {
    final entries = sliceAssets(slice);
    final have = {for (final a in entries) '${a['source']}|${a['kind']}'};
    final add = [
      for (final a in assetEntries(fm))
        if ((a['outputs'] as List? ?? const []).cast<String>() case final outs
            when outs.isNotEmpty &&
                outs.every(copied.contains) &&
                have.add('${a['source']}|${a['kind']}'))
          a,
    ];
    listed.writeAsStringSync(assetsJson([...entries, ...add]));
    print('grafted ${copied.length} files, ${add.length} assets');
    return;
  }
  final assets = (m['assets'] as List).cast<Map>();
  final have = {for (final a in assets) '${a['source']}|${a['kind']}'};
  final sources = <String>{};
  for (final a in (fm['assets'] as List).cast<Map>()) {
    final outs = (a['outputs'] as List? ?? const []).cast<String>();
    if (outs.isEmpty || !outs.every(copied.contains)) continue;
    if (!have.add('${a['source']}|${a['kind']}')) continue;
    assets.add(a);
    sources.add('${a['source']}');
  }
  final files = m['files'] as Map;
  for (final MapEntry(key: ext, value: list) in (fm['files'] as Map).entries) {
    for (final n in (list as List).cast<String>()) {
      if (!sources.contains(n)) continue;
      final to = (files[ext] ??= <Object?>[]) as List;
      if (!to.contains(n)) {
        to.add(n);
        to.sort((a, b) => '$a'.compareTo('$b'));
      }
    }
  }
  // The symbols' names (the manifest's record) take the fresh slice's
  // names the slice lacked.
  final out = foldManifestRecords(m.cast<String, Object?>(), slice);
  if ((out['symbols'], sliceRecord(fresh, 'symbols')) case (
    final Map s,
    final Map f,
  )) {
    var added = 0;
    for (final MapEntry(:key, :value) in f.entries) {
      if (s.containsKey(key)) continue;
      s[key] = value;
      added++;
    }
    print('symbols: +$added');
  }
  mf.writeAsStringSync(enc.convert(out));
  for (final file in manifestRecords.keys) {
    if (File('$slice/$file').existsSync()) File('$slice/$file').deleteSync();
  }
  print('grafted ${copied.length} files, ${sources.length} manifest sources');
}
