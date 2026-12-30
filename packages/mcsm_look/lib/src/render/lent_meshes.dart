// The cooked sets of the meshes that mods borrow for an episode of S1. The
// renderer draws a mesh of S1 from a cooked set alone, and a borrowed one is in
// none of the episode's. The player cooks it once and keeps it beside the mod's
// prepared textures. S2's renderer reads a mesh from its file and needs no set.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import '../frame/fscene_pools.dart';

/// A cooked set of a mod's borrowed meshes: its name among the sets of the
/// episode and its folder.
typedef LentSet = ({String name, String dir});

/// The path of a borrowed mesh.
bool _isMesh(String rel) => rel.startsWith('meshes/') && rel.endsWith('.glb');

// alloc-cold: once per session.
/// Cooks the meshes that the player's mods borrow for [slice], one set per mod,
/// unless the set of the same files is there. Tells [log] what it did. A mesh
/// that the game folder lacks is left out, and a mod whose set cannot be made
/// has none. Empty without such a mod.
Future<List<LentSet>> prepareLentMeshes(
  String slice, {
  required void Function(String) log,
}) async {
  if (sliceEngine(slice) == TracedExe.minecraft2) return const [];
  final out = <LentSet>[];
  final names = SliceOverlays.of(slice).stackNames;
  for (final (mod, borrows) in PlayerMods.borrowsByMod(names)) {
    final files = <String, GameFile>{};
    for (final b in borrows) {
      for (final rel in b.files.where(_isMesh)) {
        // A draw names the mesh as the game folder spells its file.
        final f = sliceGameFile(slice, rel), as = sliceSpelling(slice, rel);
        if (f == null || as == null) {
          log('mod ${mod.id}: no $rel in the game folder for ${b.from}');
          continue;
        }
        files[as.substring('meshes/'.length, as.length - 4)] = f;
      }
    }
    if (files.isEmpty) continue;
    final dir = '${mod.prepared}/meshes/${baseNameOf(slice)}';
    try {
      final (fresh, bad) = await Isolate.run(() => _cook(files, dir));
      for (final MapEntry(key: stem, value: why) in bad.entries) {
        log('mod ${mod.id}: the mesh $stem has no cooked form: $why');
      }
      final count = files.length - bad.length;
      log(
        'mod ${mod.id}: ${fresh ? 'has' : 'cooked'} $count borrowed '
        '${count == 1 ? 'mesh' : 'meshes'}',
      );
      out.add((name: 'mod_${mod.id}', dir: dir));
    } on Exception catch (e) {
      log('mod ${mod.id}: its borrowed meshes were not cooked: $e');
    }
  }
  return out;
}

// alloc-cold: once per session with such a mod, on an isolate of its own.
/// Cooks [meshes] by their stem into the folder [dir]. Returns whether the set
/// was there already, and the reasons of the meshes that it lacks.
(bool, Map<String, String>) _cook(Map<String, GameFile> meshes, String dir) {
  final bytes = {
    for (final stem in meshes.keys.toList()..sort())
      stem: meshes[stem]!.bytes(),
  };
  final inputs = {
    for (final MapEntry(:key, :value) in bytes.entries)
      'meshes/$key.glb': sha1.convert(value).toString(),
  };
  final had = _lacking(dir, inputs);
  if (had != null) return (true, had);
  final pools = GeometryPools(generator: 'mcsm_convert');
  final batches = <String, List<CookedBatch>>{};
  final bad = <String, String>{};
  for (final MapEntry(key: stem, value: glb) in bytes.entries) {
    try {
      final own = <String, List<CookedBatch>>{};
      addFsceneMeshes(pools, own, readGlb(glb), stem);
      batches.addAll(own);
      if (own.isEmpty) bad[stem] = 'it has no mesh';
    } on Object catch (e) {
      // A file of a player's own making can have any mistake.
      bad[stem] = '$e'.split('\n').first;
    }
  }
  // Another run of the player reads the whole set or none.
  final part = Directory('$dir.part');
  if (part.existsSync()) part.deleteSync(recursive: true);
  part.createSync(recursive: true);
  final scene = CookedScene(
    scene: baseNameOf(dir),
    inputs: inputs,
    arrays: const [],
    pools: pools.write(part.path),
    meshes: batches,
  );
  File(
    '${part.path}/cooked.json',
  ).writeAsStringSync(jsonEncode({...scene.toJson(), 'lacks': bad}));
  final old = Directory(dir);
  if (old.existsSync()) old.deleteSync(recursive: true);
  part.renameSync(dir);
  return (false, bad);
}

/// What the set in [dir] lacks when it was cooked from [inputs] by this version
/// of the cook, else null.
Map<String, String>? _lacking(String dir, Map<String, String> inputs) {
  final f = File('$dir/cooked.json');
  if (!f.existsSync()) return null;
  try {
    final j = jsonDecode(f.readAsStringSync()) as Map;
    final had = j['inputs'] as Map;
    if (j['version'] != cookVersion || had.length != inputs.length) return null;
    for (final MapEntry(:key, :value) in inputs.entries) {
      if (had[key] != value) return null;
    }
    for (final p in j['pools'] as List) {
      if (!File('$dir/${(p as Map)['file']}').existsSync()) return null;
    }
    return (j['lacks'] as Map).cast();
  } on Object {
    return null;
  }
}

/// The cooked cache [cooked] of an episode with the [sets] of the mods as
/// further folders.
FileSource withLentMeshes(FileSource cooked, List<LentSet> sets) =>
    sets.isEmpty ? cooked : _LentSource(cooked, sets);

final class _LentSource implements FileSource {
  const _LentSource(this._cooked, this._sets);
  final FileSource _cooked;
  final List<LentSet> _sets;

  /// The source of [rel] and its path there.
  (FileSource, String) _of(String rel) {
    for (final s in _sets) {
      if (rel == s.name) return (FolderSource(s.dir), '');
      if (rel.startsWith('${s.name}/')) {
        return (FolderSource(s.dir), rel.substring(s.name.length + 1));
      }
    }
    return (_cooked, rel);
  }

  @override
  String get label => _cooked.label;

  @override
  bool exists(String rel) => switch (_of(rel)) {
    (final s, final r) => s.exists(r),
  };

  @override
  Uint8List read(String rel) => switch (_of(rel)) {
    (final s, final r) => s.read(r),
  };

  @override
  Future<Uint8List> readAsync(String rel) => switch (_of(rel)) {
    (final s, final r) => s.readAsync(r),
  };

  @override
  Uint8List Function() reader(String rel) => switch (_of(rel)) {
    (final s, final r) => s.reader(r),
  };

  @override
  List<String> folders(String rel) => switch (_of(rel)) {
    (final s, final r) => [
      ...s.folders(r),
      if (rel.isEmpty)
        for (final m in _sets) m.name,
    ],
  };

  @override
  List<String> files(String rel) => switch (_of(rel)) {
    (final s, final r) => [
      ...s.files(r),
      if (rel.isEmpty)
        for (final m in _sets)
          for (final f in FolderSource(m.dir).files('')) '${m.name}/$f',
    ],
  };

  @override
  FileSource at(String rel) => switch (_of(rel)) {
    (final s, '') when !identical(s, _cooked) => s,
    (final s, final r) => s.at(r),
  };
}
