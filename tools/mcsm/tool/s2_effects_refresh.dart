// Rewrites an S2 slice's engine effects (every program of the shared pack
// but Mesh's) and its programs of our own (`mcsm/`) as the current slicer
// would, and builds only the changed effects' shards again: an effect change
// reaches a slice without a whole reslice. `--only=<effect>,…` rewrites just
// those effect folders (a trailing `*` matches a prefix). Run it on an APFS
// clone of a slice (cp -c -R), never on a live one, then replace the live
// slice with the clone. Prints what stays translated and every program whose
// sampler set the code misses.
//   dart run tool/s2_effects_refresh.dart <s2 install> <slice clone>
//       [--only=<effect>,…] [--no-bundle]
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show s2EffectFolder, s2ProgramSamplers;
import 'package:mcsm_tool/src/slice/shader_bundle.dart';
import 'package:mcsm_tool/src/slice/shader_bundle_cache.dart';
import 'package:mcsm_tool/src/slice/shader_native_s2.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart';
import 'package:telltale/telltale.dart';

String _hex(int v, int digits) =>
    BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(digits, '0');

Future<void> main(List<String> args) async {
  final dir = args[1];
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final pack = FxPack.open(
    vfs.resolve(s2ShaderPacks.first)!.open(),
    s2ComputeEffects,
  );
  final native = NativeMesh.load([pack]);
  final programs = Directory('$dir/shaders/programs');
  final texts = <int, String?>{};
  final refused = <String>{};
  final folders = <String>{};
  var written = 0;
  final only = [
    for (final a in args)
      if (a.startsWith('--only=')) ...a.substring(7).split(','),
  ];
  bool chosen(String folder) =>
      only.isEmpty ||
      only.any(
        (o) => o.endsWith('*')
            ? folder.startsWith(o.substring(0, o.length - 1))
            : folder == o,
      );
  for (final p in pack.programs) {
    final k = p.key;
    if (k.quality != 0 || k.crcHex != '0000000000000000') continue;
    if (k.effect == NativeMesh.meshEffect) continue;
    final name = s2Effects[k.effect].name ?? '';
    final folder = s2EffectFolder(k.effect);
    if (!chosen(folder)) continue;
    final features = s2FeatureNames(k.staticFeatures, k.dynamicFeatures);
    final samplers = s2ProgramSamplers(name, features);
    if (jsonEncode(samplers) != jsonEncode(p.samplers)) {
      refused.add('sampler set of $folder ${features.join(' ')}');
    }
    final key =
        '${k.crcHex}.q0.s${_hex(k.staticFeatures, 13)}.d${_hex(k.dynamicFeatures, 8)}';
    for (final (i, pass) in p.passes.indexed) {
      for (final index in [pass.vertex, pass.pixel, pass.compute]) {
        if (index < 0) continue;
        final stage = pack.shaders[index].stage;
        final text = texts.putIfAbsent(index, () {
          final blob = pack.shaderBlob(index);
          final String t;
          try {
            t = translateDxbc(blob.dxbc, blob.bindings, exact: false).source;
          } on DxbcError {
            return null;
          }
          final spliced = stage == FxStage.vertex
              ? native.vertex(t, k.effect, name, k.crcHex, features)
              : native.effectFragment(
                  t,
                  name,
                  k.crcHex,
                  features,
                  checked: s2EffectChecked(k.effect, k.staticFeatures),
                  pass: i,
                  folder: folder,
                );
          if (spliced == null) refused.add('${stage.name} $name');
          return spliced ?? t;
        });
        if (text == null) continue;
        final ext = switch (stage) {
          FxStage.vertex => 'vert',
          FxStage.compute => 'comp',
          _ => 'frag',
        };
        final file = '$key.p$i.$ext';
        // The slice keeps it under its shard; it goes back flat to be
        // bundled again.
        final old = Directory('${programs.path}/$folder')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('/$file'));
        if (old.isEmpty) {
          stderr.writeln('not in the slice: $folder/$file');
          continue;
        }
        for (final f in old) {
          f.deleteSync();
        }
        File(
          '${programs.path}/$folder/$file',
        ).writeAsStringSync(s2BodyOnce(dir, folder, text));
        folders.add(folder);
        written++;
      }
    }
  }
  vfs.close();
  // Our own programs: written again, flat, when one differs from the
  // slice's (its shard's copy), and their shard built again.
  final own = s2OwnPrograms();
  final ownDir = Directory('${programs.path}/mcsm');
  final had = {
    if (ownDir.existsSync())
      for (final f in ownDir.listSync(recursive: true).whereType<File>())
        'mcsm/${f.path.split('/').last}': f.readAsStringSync(),
  };
  if (own.entries.any((e) => had[e.key] != e.value)) {
    if (ownDir.existsSync()) ownDir.deleteSync(recursive: true);
    for (final MapEntry(:key, :value) in own.entries) {
      File('${programs.path}/$key')
        ..createSync(recursive: true)
        ..writeAsStringSync(value);
    }
    folders.add('mcsm');
    written += own.length;
  }
  // The old shards' folders, now empty, go.
  for (final folder in folders) {
    for (final d in Directory(
      '${programs.path}/$folder',
    ).listSync().whereType<Directory>()) {
      if (d.path.endsWith('/bodies')) continue;
      if (d.listSync(recursive: true).whereType<File>().isEmpty) {
        d.deleteSync(recursive: true);
      }
    }
  }
  File(
    '$dir/shaders/not_native.txt',
  ).writeAsStringSync(refused.map((r) => '$r\n').join());
  print(
    '$written stage files in ${folders.length} effects, '
    '${refused.length} not native',
  );
  if (args.contains('--no-bundle')) return;
  final impellerc = Platform.environment['MCSM_IMPELLERC']!;
  final r = await buildS2ShaderBundle(
    dir,
    impellerc: impellerc,
    effects: folders,
    cacheDir: defaultShaderShardCache(),
  );
  print('bundled ${r.bundled}, failed ${r.failed.length}');
}
