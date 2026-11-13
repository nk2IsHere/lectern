// S2a probe: converts S2 meshes for render checks: with --rig=<name> and
// --skeleton=<skl> one character rig (convertT3MeshRig, `<out>/rigs/<name>.glb`),
// otherwise each mesh alone (`<out>/meshes/<stem>.glb`); every texture
// their materials name, and any .d3dtx given, go to `<out>/textures/` with
// their layers.
// dart --packages=<worktree>/.dart_tool/package_config.json make_sample.dart <install> <out> [--sets=<set,...>] [--rig=<name> --skeleton=<skl>] <file>...
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  String? opt(String k) => args
      .where((a) => a.startsWith('--$k='))
      .map((a) => a.substring(k.length + 3))
      .firstOrNull;
  final out = args[1], name = opt('rig');
  final files = args.skip(2).where((a) => !a.startsWith('--')).toList();
  final meshes = files.where((f) => f.endsWith('.d3dmesh')).toList();
  // --sets=<set,...>: mount the constant sets and these (an episode's own
  // copies win, as in the game), not every archive.
  final want = opt('sets')?.split(',').toSet();
  var vfs = GameVfs.mount(inst, tolerant: true);
  if (want != null) {
    final sets = {
      for (final s in vfs.sets)
        if (s.enableMode.name == 'constant' || want.contains(s.setName))
          s.setName,
    };
    vfs.close();
    vfs = GameVfs.mount(
      inst,
      tolerant: true,
      enabledSets: sets,
      includeUnregistered: false,
    );
  }
  final reg = MetaTypeRegistry.of(inst.profile);
  final syms = MapSymbolNames([for (final c in vfs.allCopies()) c.first.name]);
  MetaFile parse(String n) => MetaFile.parse(
    (vfs.resolve(n) ?? (throw StateError('no $n'))).open(),
    reg,
  );
  final wanted = <String>{};
  TextureBinding? bind(int crc) {
    final file = syms.nameOf(crc);
    if (file == null) return null;
    wanted.add(file);
    final stem = file.substring(0, file.lastIndexOf('.'));
    return TextureBinding(
      '../textures/$stem.png',
      nearest: false,
      wrapS: 'repeat',
      wrapT: 'repeat',
    );
  }

  void write(String rel, List<int> bytes) => File('$out/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  String stem(String n) => n.substring(0, n.lastIndexOf('.'));
  if (name != null) {
    final skeleton = SkeletonInfo.fromMeta(parse(opt('skeleton')!));
    write(
      'rigs/$name.glb',
      convertT3MeshRig(
        skeleton,
        [for (final m in meshes) T3RigMesh(stem(m), T3Mesh.fromMeta(parse(m)))],
        name: name,
        textures: bind,
        names: syms,
      ),
    );
  } else {
    for (final m in meshes) {
      final f = parse(m);
      write(
        'meshes/${stem(m)}.glb',
        convertT3Mesh(
          T3Mesh.fromMeta(f),
          textures: bind,
          names: fileSymbolNames(f, syms),
        ),
      );
    }
  }
  wanted.addAll(files.where((f) => f.endsWith('.d3dtx')));
  for (final t in wanted) {
    final c = convertTexture(TextureInfo.fromMeta(parse(t)));
    for (final (rel, bytes) in c.files(stem(t))) {
      write('textures/$rel', bytes);
    }
  }
  print('${meshes.length} meshes, ${wanted.length} textures');
  vfs.close();
}
