// Adds to a slice the material programs the slicer's per-key pack
// selection takes and its earlier per-CRC selection missed (a CRC's keys
// spread over the packs: formats/s2/shaders.md "The packs"), as the current
// slicer writes them, bundled as new shards after each effect's last, so
// no existing program, shard or bundle changes. Run it on an APFS clone of a
// slice (cp -c -R), never on a live one; then `mcsm cook <clone> --programs`
// when the slice has a cooked cache, and put the clone in the slice's place.
// `--check` only lists the stage files the slice lacks (none: exit 0).
// `--rewrite=<crc>,…` writes those materials' programs again as the current
// slicer does (a material the slicer now makes native), as new shards; the
// old stage files leave their shards (whose bundles keep the old programs,
// unread), and not_native.txt is the slicer's for them.
//   dart run tool/programs_refresh.dart <game install> <slice clone>
//       [--check] [--rewrite=<crc>,…]
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart' show effectFolder;
import 'package:mcsm_tool/src/slice/shader_bundle.dart';
import 'package:mcsm_tool/src/slice/shader_bundle_cache.dart';
import 'package:mcsm_tool/src/slice/slice_drawable.dart';
import 'package:mcsm_tool/src/slice/slice_programs.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart';
import 'package:telltale/telltale.dart';

String _hex(int v, int digits) =>
    BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(digits, '0');

/// A program's stages' path stem under `programs/`, shard left out:
/// `<effect>/<crc>.q<q>.s<static>.d<dynamic>.`.
String _stem(FxProgramKey k) =>
    '${effectFolder(k.effect)}/${k.crcHex}.q${k.quality}'
    '.s${_hex(k.staticFeatures, 13)}.d${_hex(k.dynamicFeatures, 8)}.';

/// [rel] (a stage's path under `programs/`) as its [_stem], or null.
String? _stemOf(String rel) {
  final name = rel.substring(rel.lastIndexOf('/') + 1);
  final p = name.indexOf('.p');
  return p < 0
      ? null
      : '${rel.substring(0, rel.indexOf('/'))}/${name.substring(0, p + 1)}';
}

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln(
      'usage: programs_refresh.dart <game install> <slice clone> [--check]',
    );
    exit(2);
  }
  final dir = args[1];
  final rewrite = {
    for (final a in args)
      if (a.startsWith('--rewrite=')) ...a.substring(10).split(','),
  };
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final packs = openShaderPacks(vfs);
  final drawable = drawablePasses(dir);
  final crcs = {for (final p in drawable) p.crc};
  // What the slice's programs folder holds, by file-name stem.
  final programs = Directory('$dir/shaders/programs');
  final have = <String>{};
  for (final f in programs.listSync(recursive: true).whereType<File>()) {
    if (_stemOf(f.path.substring(programs.path.length + 1)) case final s?) {
      have.add(s);
    }
  }
  final wanted = selectDrawablePrograms(
    selectEffectPrograms(packs, crcs),
    drawable,
    hbao: const {true, false},
  );
  // The earlier selection: a CRC's programs from the first pack with any.
  // Only the keys it left out count (the slicer also leaves out programs
  // that the renderer's stand-in replaces with the same code).
  final home = <int, FxPack>{};
  for (final pack in packs) {
    for (final p in pack.programs) {
      home.putIfAbsent(p.key.materialCrc, () => pack);
    }
  }
  final earlier = {
    for (final MapEntry(key: crc, value: pack) in home.entries)
      for (final p in pack.programs)
        if (p.key.materialCrc == crc) p.key,
  };
  final missing = [
    for (final s in wanted)
      if (s.program.key.materialCrc != engineProgramCrc &&
          (rewrite.contains(s.program.key.crcHex) ||
              !earlier.contains(s.program.key) &&
                  !have.contains(_stem(s.program.key))))
        s,
  ];
  if (missing.isEmpty) {
    vfs.close();
    print('nothing to add');
    return;
  }
  // The missing CRCs' programs as the slicer writes them, in a scratch slice
  // beside the clone (on its volume: the shards move into it) that reads
  // the clone's materials and meshes. Of the missing keys, the ones the
  // slicer keeps are added (it leaves out a program the renderer's stand-in
  // replaces with the same code).
  final tmp = Directory(
    Directory(dir).absolute.parent.path,
  ).createTempSync('programs_refresh');
  final mini = Directory('${tmp.path}/mini');
  try {
    final scratch = Directory('${tmp.path}/write')..createSync();
    for (final d in const ['materials', 'meshes']) {
      Link('${scratch.path}/$d').createSync(File('$dir/$d').absolute.path);
    }
    writeEffectShaders(
      vfs: vfs,
      dir: scratch.path,
      materialCrcs: {for (final s in missing) s.program.key.materialCrc},
      drawable: drawable,
      nativeMesh: true,
    );
    vfs.close();
    // Those programs' stages and the bodies they include, flat, in a slice
    // of their own to bundle.
    final folders = <String>{};
    final stems = {for (final s in missing) _stem(s.program.key)};
    final added = <String, Set<String>>{};
    final include = RegExp(r'#include "([^"]+/bodies/[^"]+)"');
    var files = 0;
    for (final f in Directory(
      '${scratch.path}/shaders/programs',
    ).listSync(recursive: true).whereType<File>()) {
      final rel = f.path.substring(scratch.path.length + 18);
      final stem = rel.contains('/bodies/') ? null : _stemOf(rel);
      if (stem == null || !stems.contains(stem)) continue;
      final crc = stem.substring(0, stem.indexOf('.q'));
      (added[crc] ??= {}).add(
        stem.substring(stem.indexOf('.s') + 1, stem.indexOf('.d')),
      );
      final text = f.readAsStringSync();
      File('${mini.path}/shaders/programs/$rel')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      folders.add(rel.substring(0, rel.indexOf('/')));
      files++;
      for (final m in include.allMatches(text)) {
        final body = File('${scratch.path}/shaders/programs/${m[1]}');
        body.copySync(
          (File(
            '${mini.path}/shaders/programs/${m[1]}',
          )..parent.createSync(recursive: true)).path,
        );
      }
    }
    for (final MapEntry(:key, :value) in added.entries) {
      print('missing $key: ${(value.toList()..sort()).join(' ')}');
    }
    print('$files stage files missing over ${added.length} CRCs');
    if (args.contains('--check') || files == 0) {
      exitCode = files == 0 ? 0 : 1;
      return;
    }
    File(
      '${scratch.path}/shaders/buffers.glsl',
    ).copySync('${mini.path}/shaders/buffers.glsl');
    Directory('${mini.path}/shaders/bundle').createSync();
    final r = await buildEffectShaderBundle(
      mini.path,
      impellerc: Platform.environment['MCSM_IMPELLERC']!,
      effects: folders,
      cacheDir: defaultShaderShardCache(),
    );
    if (r.failed.isNotEmpty || r.bundled != files) {
      for (final MapEntry(:key, :value) in r.failed.entries) {
        stderr.writeln('failed $key: $value');
      }
      stderr.writeln('bundled ${r.bundled} of $files: the clone is untouched');
      exitCode = 1;
      return;
    }
    // A rewritten material's old stage files leave their shards.
    if (rewrite.isNotEmpty) {
      for (final f in programs.listSync(recursive: true).whereType<File>()) {
        final rel = f.path.substring(programs.path.length + 1);
        if (rel.contains('/bodies/')) continue;
        if (_stemOf(rel) case final stem? when stems.contains(stem)) {
          f.deleteSync();
        }
      }
      final notNative = File('$dir/shaders/not_native.txt');
      final fresh = File('${scratch.path}/shaders/not_native.txt');
      final kept = [
        if (notNative.existsSync())
          for (final l in notNative.readAsLinesSync())
            if (!rewrite.any(l.contains)) l,
        if (fresh.existsSync())
          for (final l in fresh.readAsLinesSync())
            if (rewrite.any(l.contains)) l,
      ];
      notNative.writeAsStringSync(kept.map((l) => '$l\n').join());
    }
    // Each new shard goes after the effect's last, sources and bundles.
    final bundle = Directory('$dir/shaders/bundle');
    for (final folder in folders) {
      var last = -1;
      for (final d in Directory('${programs.path}/$folder').listSync()) {
        last = [
          last,
          int.tryParse(d.path.split('/').last) ?? -1,
        ].reduce((a, b) => a > b ? a : b);
      }
      final from = Directory('${mini.path}/shaders/programs/$folder');
      for (final d in from.listSync().whereType<Directory>()) {
        final k = int.tryParse(d.path.split('/').last);
        if (k == null) {
          // The bodies: named by their text, so one already there is the same.
          for (final b in d.listSync().whereType<File>()) {
            final to = File(
              '${programs.path}/$folder/bodies/${b.uri.pathSegments.last}',
            );
            if (!to.existsSync()) b.copySync(to.path);
          }
          continue;
        }
        final n = last + 1 + k;
        d.renameSync('${programs.path}/$folder/$n');
        for (final b in bundleBackends.values) {
          File(
            '${mini.path}/shaders/bundle/$b/$folder.$k.shaderbundle.gz',
          ).renameSync('${bundle.path}/$b/$folder.$n.shaderbundle.gz');
        }
        print('added shard $folder.$n');
      }
    }
    print('added $files stage files, failed 0');
  } finally {
    tmp.deleteSync(recursive: true);
  }
}
