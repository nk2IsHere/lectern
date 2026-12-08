// The rewriter of the migration to format 4: an overlay's converted textures
// become their KTX2 files alone (the KTX2-only design in
// docs/superpowers/specs).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_convert/mcsm_convert.dart' show textureImage;
import 'package:mcsm_look/mcsm_look.dart' show readGlbJson, replaceGlbJson;
import 'package:mcsm_paths/mcsm_paths.dart';

import '../cook/cook_schedule.dart' show cookSchedule;

// alloc-cold: once per overlay of a migration.
/// Removes the texture PNGs of the overlay [dir] whose KTX2 file it holds and
/// the font page PNGs whose page texture its view holds, and writes again
/// each of its glTF files that names a texture PNG with the image of the
/// texture's KTX2 file ([ktx2ImageJson]). An episode's `assets.json` loses
/// the PNGs and keeps its time, each `cooked/<scene>/cooked.json` that was
/// current gets the hashes of its rewritten glTF inputs and the preload
/// schedule is cooked again. A packed overlay's archives are written again in
/// [order] with the changed files and without the PNGs, each to
/// `<zip>.pack`, read back and renamed over it. Returns the count of files
/// changed or removed.
int ktx2Images(String dir, List<String> order) {
  for (final f in overlayLooseFiles(dir, step: 'rewrite')) {
    if (f.endsWith(_part)) File('$dir/$f').deleteSync();
  }
  SliceOverlays.forget(dir);
  PackedLayer.forget(dir);
  final drop = <String>{};
  final gltf = <String, GameFile>{};
  for (final e in overlayEntries(dir, '', recursive: true)) {
    final f = e.file;
    if (f == null) continue;
    final rel = e.rel;
    if (_droppedPng(dir, rel)) {
      drop.add(rel);
    } else if (_gltfFolders.any(rel.startsWith) &&
        (rel.endsWith('.glb') || rel.endsWith('.gltf'))) {
      gltf[rel] = f;
    }
  }
  var written = 0;
  // Written beside its path and renamed over it, as a stop in the write
  // would leave a part of it over the archive's entry.
  void put(String rel, Uint8List bytes) {
    final at = File('$dir/$rel$_part')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    if (File('$dir/$rel').existsSync()) File('$dir/$rel').deleteSync();
    at.renameSync('$dir/$rel');
    written++;
  }

  // The cooked records go first. A stop after them leaves records that a
  // rerun finds already right.
  _cookedRecords(dir).forEach(put);
  if (overlayGameFile(dir, 'cooked/schedule.json') != null) {
    put(
      'cooked/schedule.json',
      utf8.encode(const JsonEncoder().convert(cookSchedule(dir))),
    );
  }
  for (final MapEntry(key: rel, value: f) in gltf.entries) {
    if (ktx2ImageFile(rel, f.bytes()) case final b?) put(rel, b);
  }
  if (overlayGameFile(dir, assetsFile) case final a? when drop.isNotEmpty) {
    final made = a.modified;
    put(assetsFile, utf8.encode(_withoutOutputs(a, drop)));
    // The cooked records read no texture's outputs. The list keeps its time,
    // and `game update` does not take the records for stale.
    File('$dir/$assetsFile').setLastModifiedSync(made);
  }
  for (final p in drop) {
    final f = File('$dir/$p');
    if (f.existsSync()) f.deleteSync();
  }
  final packed = PackedLayer.packedAt(dir);
  if (packed && (drop.isNotEmpty || written > 0)) {
    packOverlay(dir, order: order, remove: drop, check: true);
  }
  SliceOverlays.forget(dir);
  PackedLayer.forget(dir);
  return drop.length + written;
}

const _part = '.ktx2-part';

const _gltfFolders = ['meshes/', 'rigs/', 'materials/'];

/// A converted texture's PNG, `<stem>.png`, `<stem>.mip<k>.png`,
/// `<stem>.layer<k>.png` or `<stem>.layer<k>.mip<j>.png`.
final _texturePng = RegExp(r'^textures/(.+?)(\.layer\d+)?(\.mip\d+)?\.png$');

/// A font's page as a PNG, `fonts/<font>/<page>.png`.
final _fontPng = RegExp(r'^fonts/(.+)/(\d+)\.png$');

bool _droppedPng(String dir, String rel) {
  if (_texturePng.firstMatch(rel) case final m?) {
    return overlayGameFile(dir, texturePath(m[1]!)) != null;
  }
  if (_fontPng.firstMatch(rel) case final m?) {
    return sliceGameFile(dir, texturePath('${m[1]}_page${m[2]}')) != null;
  }
  return false;
}

/// A texture PNG's path in a glTF file, `../textures/<stem>.png`.
final _imagePng = RegExp(r'^\.\./textures/(.+)\.png$');

// alloc-cold: once per glTF file of a migration.
/// The glTF file [bytes] at [rel] (a GLB, or a `.gltf` with an indent of
/// one space) with each texture PNG path it holds replaced by the texture's
/// KTX2 file and each image of one by [textureImage], its JSON encoded as
/// the slicer encodes it. Null when it names no texture PNG.
Uint8List? ktx2ImageFile(String rel, Uint8List bytes) {
  final glb = rel.endsWith('.glb');
  final json = glb
      ? readGlbJson(bytes)
      : (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
  if (!ktx2ImageJson(json)) return null;
  return glb
      ? replaceGlbJson(bytes, json)
      : utf8.encode(const JsonEncoder.withIndent(' ').convert(json));
}

/// Replaces in the glTF JSON [json] each texture PNG path with its KTX2
/// file's and each image of one with [textureImage]. Returns whether it
/// changed anything.
bool ktx2ImageJson(Map<String, Object?> json) {
  var changed = false;
  for (final i in (json['images'] as List? ?? const []).cast<Map>()) {
    if (i['uri'] case final String uri) {
      if (_imagePng.firstMatch(uri) case final m?) {
        i.addAll(textureImage('../textures/${m[1]}.ktx2'));
        changed = true;
      }
    }
  }
  Object? walk(Object? v) {
    switch (v) {
      case final String s:
        if (_imagePng.firstMatch(s) case final m?) {
          changed = true;
          return '../textures/${m[1]}.ktx2';
        }
      case final Map m:
        for (final k in m.keys.toList()) {
          if (k != 'images') m[k] = walk(m[k]);
        }
      case final List l:
        for (var i = 0; i < l.length; i++) {
          l[i] = walk(l[i]);
        }
    }
    return v;
  }

  walk(json);
  return changed;
}

/// The text of the asset list [file] without the outputs in [drop].
String _withoutOutputs(GameFile file, Set<String> drop) {
  final lower = {for (final p in drop) p.toLowerCase()};
  final entries = [
    for (final a in jsonDecode(file.readAsString()) as List)
      (a as Map).cast<String, Object?>(),
  ];
  for (final a in entries) {
    if (a['outputs'] case final List outputs) {
      a['outputs'] = [
        for (final o in outputs)
          if (!lower.contains('$o'.toLowerCase())) o,
      ];
    }
  }
  return assetsJson(entries);
}

/// The SHA-1 of each glTF file of an overlay's view before and after its
/// rewrite, by its archive entry, as several episodes read their season's.
final _hashes = <String, (String, String)>{};

// alloc-cold: once per overlay of a migration.
/// The cooked scene records of [dir] whose recorded hash of a glTF input is
/// the hash of that file now and whose rewrite changes it, each with the
/// hash of the rewritten file, by path.
Map<String, Uint8List> _cookedRecords(String dir) {
  final out = <String, Uint8List>{};
  for (final e in overlayEntries(dir, 'cooked', recursive: true)) {
    final f = e.file;
    if (f == null || !e.rel.endsWith('/cooked.json')) continue;
    final j = jsonDecode(f.readAsString()) as Map<String, Object?>;
    final inputs = (j['inputs'] as Map?)?.cast<String, Object?>();
    if (inputs == null) continue;
    var changed = false;
    for (final MapEntry(key: rel, :value) in inputs.entries.toList()) {
      if (!rel.endsWith('.glb') && !rel.endsWith('.gltf')) continue;
      final input = sliceGameFile(dir, rel);
      if (input == null) continue;
      final (before, after) = _hashesOf(rel, input);
      if (value == before && after != before) {
        inputs[rel] = after;
        changed = true;
      }
    }
    if (changed) out[e.rel] = utf8.encode(jsonEncode(j));
  }
  return out;
}

(String, String) _hashesOf(String rel, GameFile f) {
  (String, String) make() {
    final bytes = f.bytes();
    final before = sha1.convert(bytes).toString();
    final made = ktx2ImageFile(rel, bytes);
    return (before, made == null ? before : sha1.convert(made).toString());
  }

  if (!f.packed) return make();
  return _hashes['${f.path}|${f.entry}|${f.length}|${f.crc}'] ??= make();
}
