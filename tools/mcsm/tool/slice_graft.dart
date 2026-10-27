// Grafts files a fresh reslice added into an existing slice, without a full
// reslice: the files of <fresh> whose slice-relative path matches the
// pattern are copied into <slice>, the manifest records that made them
// (assets by source and kind, the per-extension file lists) are merged in,
// and symbols.json takes the fresh slice's names it lacked.
//
//   dart run tool/slice_graft.dart <fresh slice> <slice> <path regex>
//
// fix-ep108: the closing-credits dialogs (ui_credits1NN.dlog: flow, record,
// English landb, ui_closingCredits103.chore) that the slicer missed in
// every live slice. Run it on an APFS clone of a live slice (cp -c -R), then
// swap the clone in; it never touches <fresh>.
import 'dart:convert';
import 'dart:io';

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
  final fm =
      jsonDecode(File('$fresh/manifest.json').readAsStringSync()) as Map;
  final mf = File('$slice/manifest.json');
  final m = jsonDecode(mf.readAsStringSync()) as Map;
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
  mf.writeAsStringSync(enc.convert(m));
  final fs = File('$fresh/symbols.json'), ss = File('$slice/symbols.json');
  if (fs.existsSync() && ss.existsSync()) {
    final f = jsonDecode(fs.readAsStringSync()) as Map;
    final s = jsonDecode(ss.readAsStringSync()) as Map;
    var added = 0;
    for (final MapEntry(:key, :value) in f.entries) {
      if (s.containsKey(key)) continue;
      s[key] = value;
      added++;
    }
    if (added > 0) ss.writeAsStringSync(enc.convert(s));
    print('symbols: +$added');
  }
  print('grafted ${copied.length} files, ${sources.length} manifest sources');
}
