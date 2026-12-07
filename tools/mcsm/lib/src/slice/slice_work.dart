// The conversions that a slice's workers run (work_pool.dart). Each one
// takes the bytes of its files and gives the files that the slicer writes,
// as the slicer's own phase would make them.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show materialExtension, materialRecord, withSliceMaterials;
import 'package:telltale/telltale.dart';

import '../convert/glb_check.dart';
import '../util.dart' show safeFileName;
import '../work_pool.dart';
import 'slice_job.dart';
import 'slice_shaders.dart' show collectMaterialCrcs;

/// The setup of every worker of a slice. It holds the season, the names of
/// the symbols that the converters read and the mount of the slice's boot.
final class SliceSetup {
  SliceSetup(
    this.season,
    this.fileNames,
    this.recordNames, {
    required this.installDir,
    required this.enabledSets,
    this.menuSets,
    this.menuEnabledSets = const {},
  });
  final GameProfile season;

  /// The names of the boot's files, the slicer's `syms`.
  final List<String> fileNames;

  /// The names of every archive entry and of the exe's symbols, the
  /// slicer's `recordNames`.
  final List<String> recordNames;
  final String installDir;

  /// The sets of the episode's boot, or null for the install's whole view.
  final Set<String>? enabledSets;

  /// The main menu's files that the boot lacks, each with its set
  /// ([MenuFiles.sets]). Null when the slice has none.
  final Map<String, String>? menuSets;

  /// The sets of the Menu project's boot.
  final Set<String> menuEnabledSets;
}

extension on PoolContext {
  SliceSetup get slice => setup! as SliceSetup;
  MetaTypeRegistry get registry =>
      (memo[#registry] ??= MetaTypeRegistry.of(slice.season))
          as MetaTypeRegistry;
  MapSymbolNames get syms =>
      (memo[#syms] ??= MapSymbolNames(slice.fileNames)) as MapSymbolNames;
  MapSymbolNames get recordNames =>
      (memo[#recordNames] ??= MapSymbolNames(slice.recordNames))
          as MapSymbolNames;

  /// The boot mounted on this worker as the slicer mounts it.
  VfsSliceInput get input =>
      (memo[#input] ??= () {
            final s = slice;
            final inst = GameInstall.open(s.installDir, season: s.season);
            GameVfs mount(Set<String>? sets) => sets == null
                ? GameVfs.mount(inst, tolerant: true)
                : GameVfs.mount(
                    inst,
                    enabledSets: sets,
                    tolerant: true,
                    includeUnregistered: false,
                  );
            final vfs = mount(s.enabledSets);
            closers.add(vfs.close);
            MenuFiles? menu;
            if (s.menuSets case final sets?) {
              final m = mount(s.menuEnabledSets);
              closers.add(m.close);
              menu = MenuFiles(
                m,
                MapSymbolNames([for (final c in m.allCopies()) c.first.name]),
                sets,
                s.menuEnabledSets,
              );
            }
            return VfsSliceInput(vfs, syms, gated: menu, registry: registry);
          }())
          as VfsSliceInput;

  /// The file [name] of the boot, parsed as the slicer's `need` does.
  MetaFile need(String name) =>
      input.file(name) ??
      (throw TelltaleFormatError('missing entry', source: name));
}

/// The work of a slice's jobs by kind.
const Map<String, PoolWork> sliceWork = {
  'texture': _texture,
  'record': _record,
  'material': _material,
  'clip': _clip,
  'propClip': _propClip,
  'mesh': _mesh,
};

/// The key of the slice's texture table in the workers' memo. The table
/// holds each texture's lower-cased name with its [TextureFlags].
const sliceTextures = #textures;

/// Converts a rigid mesh into its glb with S2's vertex streams. The args are
/// the mesh's name. Needs [sliceTextures].
PoolOutput _mesh(PoolContext c, PoolJob job) {
  final m = job.args! as String;
  final textures = c.memo[sliceTextures]! as Map<String, TextureFlags>;
  TextureBinding? bind(int crc) {
    final file = c.syms.nameOf(crc);
    if (file == null) return null;
    final uri = '../textures/${safeFileName(_stem(file))}.png';
    final t = textures[file.toLowerCase()];
    return TextureBinding(
      uri,
      nearest: t?.pointSampled ?? false,
      wrapS: (t?.wrapU ?? 1) == 1 ? 'repeat' : 'clamp',
      wrapT: (t?.wrapV ?? 1) == 1 ? 'repeat' : 'clamp',
    );
  }

  final chain =
      (c.memo[#chain] ??= PropChain((crc) {
            final n = c.syms.nameOf(crc);
            final r = n == null ? null : c.input.root(n);
            return r is MetaPropertySet ? r : null;
          }))
          as PropChain;
  int? blendMode(MetaPropertySet material) =>
      switch (chain.lookup(material, 'Material - Blend Mode')?.value) {
        final MetaObject e => e['mVal'] as int?,
        final int v => v,
        _ => null,
      };

  final f = c.need(m);
  final t3 = (f.root as MetaObject).extra.containsKey('meshData');
  var glb = t3
      ? convertT3Mesh(
          T3Mesh.fromMeta(f),
          textures: bind,
          names: fileSymbolNames(f, c.syms),
          blendMode: blendMode,
        )
      : convertD3dMesh(D3dMesh.fromMeta(f), textures: bind, names: c.syms);
  checkGlb(glb);
  // S2's vertex states as shipped, for S2's own shaders.
  if (t3) glb = withMeshStreams(glb, T3Mesh.fromMeta(f));
  return PoolOutput([('meshes/${safeFileName(_stem(m))}.glb', glb)]);
}

String _jsonText(Object? v) => const JsonEncoder.withIndent(' ').convert(v);

/// Writes the typed-JSON record of a file. The args are its name and the
/// record's path. The value holds the record's [recordSymbols].
PoolOutput _record(PoolContext c, PoolJob job) {
  final (String name, String rel) = job.args! as (String, String);
  final f = c.need(name);
  final bytes = utf8.encode(
    _jsonText(metaFileToJson(f, names: fileSymbolNames(f, c.recordNames))),
  );
  return PoolOutput([(rel, bytes)], [recordSymbols(bytes)]);
}

/// Writes the material records of a prop or mesh into the mesh's glb when
/// each of its materials is there, else into a materials-only glTF. The
/// args are its name and the slice's folder. The value holds its material
/// CRCs, or is null for a file that does not read or has no materials.
PoolOutput _material(PoolContext c, PoolJob job) {
  final (String n, String dir) = job.args! as (String, String);
  final MetaFile f;
  try {
    f = c.need(n);
  } on TelltaleFormatError {
    return PoolOutput(const []);
  }
  final found = materialValues(f.root);
  if (found.isEmpty) return PoolOutput(const []);
  final symbols = fileSymbolNames(f, c.recordNames);
  final mirror = {
    'source': n,
    'materials': <Map<String, Object?>>[
      for (final (where, key, value) in found)
        {
          'resource': ?where,
          'resourceName': ?(where == null
              ? null
              : symbols.nameOf(hexToInt(where))),
          'key': symbols.nameOf(key) ?? hex64(key),
          'material': materialToJson(value, names: symbols),
        },
    ],
  };
  final crcs = <int>{};
  collectMaterialCrcs(mirror, crcs);
  final own = [
    for (final m in mirror['materials'] as List<Map<String, Object?>>)
      materialRecord(m),
  ];
  final name = safeFileName(n);
  if (name.endsWith('.d3dmesh')) {
    final rel = 'meshes/${name.replaceFirst(RegExp(r'\.d3dmesh\$'), '')}.glb';
    final glb = File('$dir/$rel');
    if (glb.existsSync()) {
      final merged = withSliceMaterials(glb.readAsBytesSync(), own);
      if (merged != null) return PoolOutput([(rel, merged)], crcs.toList());
    }
  }
  final file = {
    'asset': {'version': '2.0'},
    'extensionsUsed': [materialExtension],
    'materials': [
      for (final m in own)
        {
          'extensions': {materialExtension: m},
        },
    ],
  };
  return PoolOutput([
    ('materials/$name.gltf', utf8.encode(_jsonText(file))),
  ], crcs.toList());
}

/// Converts a clip of an animation on a skeleton into its glb and sidecar.
/// The args are the animation's name and the skeleton's.
PoolOutput _clip(PoolContext c, PoolJob job) {
  final (String anm, String skl) = job.args! as (String, String);
  final conv = convertAnimation(
    AnimationData.fromMeta(c.need(anm)),
    skeleton: SkeletonInfo.fromMeta(c.need(skl)),
    name: _stem(anm),
    skeletonName: skl,
    names: c.syms,
  );
  checkGlb(conv.glb);
  final stem = safeFileName(_stem(anm)), sklStem = safeFileName(_stem(skl));
  return PoolOutput([
    ('animations/$sklStem/$stem.glb', conv.glb),
    ('animations/$sklStem/$stem.json', utf8.encode(_jsonText(conv.sidecar))),
  ]);
}

/// Converts the clip of an animation that no skeleton plays into its
/// sidecar. The args are the animation's name.
PoolOutput _propClip(PoolContext c, PoolJob job) {
  final anm = job.args! as String;
  final sidecar = convertPropAnimation(
    AnimationData.fromMeta(c.need(anm)),
    name: _stem(anm),
    names: c.syms,
  );
  return PoolOutput([
    (
      'animations/_props/${safeFileName(_stem(anm))}.json',
      utf8.encode(_jsonText(sidecar)),
    ),
  ]);
}

String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// The values of a texture that the slice's meshes and materials read.
typedef TextureFlags = ({bool pointSampled, int wrapU, int wrapV, int sampler});

extension TextureFlagsOf on TextureFlags {
  static TextureFlags of(TextureInfo t) => (
    pointSampled: t.pointSampled,
    wrapU: t.wrapU,
    wrapV: t.wrapV,
    sampler: t.sampler,
  );
}

/// Converts a texture into its PNG with the shipped mips, S2's further
/// layers and its KTX2 file (ConvertedTexture.files). The args are the
/// texture's name. The value holds its [TextureFlags].
PoolOutput _texture(PoolContext c, PoolJob job) {
  final t = job.args! as String;
  final info = TextureInfo.fromMeta(c.need(t));
  return PoolOutput([
    for (final (rel, bytes) in convertTexture(
      info,
      mips: true,
    ).files(safeFileName(_stem(t))))
      ('textures/$rel', bytes),
  ], TextureFlagsOf.of(info));
}
