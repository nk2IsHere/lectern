// The conversions that a slice's workers run (work_pool.dart). Each one
// takes the bytes of its files and gives the files that the slicer writes,
// as the slicer's own phase would make them.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha1;
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show materialExtension, materialRecord, withSliceMaterials;
import 'package:mcsm_paths/mcsm_paths.dart' show sliceGameFile;
import 'package:prismarine_assets/prismarine_assets.dart' show crc32;
import 'package:telltale/telltale.dart';

import '../convert/glb_check.dart';
import '../util.dart' show safeFileName;
import '../work_pool.dart';
import 'slice_choice_logs.dart' show eventStoreJson, eventStorePages;
import 'slice_job.dart';
import 'slice_reuse.dart';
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
  'estore': _estore,
};

/// One asset of a store's job. It holds its source, its kind, its files and
/// its failure's text, whether it is the file's format and the stack.
typedef StoreAsset = (
  String,
  String,
  List<(String, List<int>)>,
  (String, bool, String)?,
);

/// Writes the records of a shipped choice log, its pages' records and its
/// merged events under `estores/`. The args are the store's name. The value
/// holds each [StoreAsset] in the order that the slicer records them, the
/// last the store's events. A page that does not read ends the store.
PoolOutput _estore(PoolContext c, PoolJob job) {
  final n = job.args! as String;
  final out = <StoreAsset>[];
  (String, bool, String) failure(Object e, StackTrace st) =>
      e is TelltaleFormatError
      ? (e.message, true, '')
      : ('$e', false, '$st'.split('\n').take(8).join('\n'));
  void record(String name, String ext) {
    try {
      final f = c.need(name);
      final bytes = utf8.encode(
        _jsonText(metaFileToJson(f, names: fileSymbolNames(f, c.recordNames))),
      );
      out.add((
        name,
        'record',
        [('json/$ext/${safeFileName(name)}.json', bytes)],
        null,
      ));
    } catch (e, st) {
      out.add((name, 'record', const [], failure(e, st)));
    }
  }

  record(n, 'estore');
  try {
    final f = c.need(n);
    final store = f.root as MetaObject;
    final pages = <MetaFile>[];
    for (final p in eventStorePages(store, c.syms.nameOf)) {
      record(p, 'epage');
      pages.add(c.need(p));
    }
    final bytes = utf8.encode(
      _jsonText(
        eventStoreJson(
          n,
          store,
          [for (final p in pages) p.root as MetaObject],
          CompositeSymbolNames([
            for (final x in [f, ...pages]) fileSymbolNames(x, c.recordNames),
          ]),
        ),
      ),
    );
    out.add((n, 'estore', [('estores/${safeFileName(n)}.json', bytes)], null));
  } catch (e, st) {
    out.add((n, 'estore', const [], failure(e, st)));
  }
  return PoolOutput(const [], out);
}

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
    final rel = 'meshes/${name.replaceFirst(RegExp(r'\.d3dmesh$'), '')}.glb';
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

/// The key of the textures that a slice may take in the workers' memo
/// ([reuseTable]).
const sliceReuse = #reuse;

/// Converts a texture into its PNG with the shipped mips, S2's further
/// layers and its KTX2 file (ConvertedTexture.files). The args are the
/// texture's name and whether to hash its source. The value holds its
/// [TextureFlags], its source's SHA-1 or null, its files with their CRCs and
/// the overlay that already holds them, or null for files of the output.
/// A texture of [sliceReuse] whose files the overlay holds with their sizes
/// and CRCs is not converted again.
PoolOutput _texture(PoolContext c, PoolJob job) {
  final (String t, bool hash) = job.args! as (String, bool);
  final bytes =
      c.input.bytesOf(t) ??
      (throw TelltaleFormatError('missing entry', source: t));
  final f = MetaFile.parse(MemoryByteSource(bytes), c.registry);
  if (f.exeLoadFailure case final why?) {
    throw ExeCannotLoadError(why, source: t);
  }
  final info = TextureInfo.fromMeta(f);
  final flags = TextureFlagsOf.of(info);
  final stem = safeFileName(_stem(t));
  final sha = hash ? sha1.convert(bytes).toString() : null;
  final table = c.memo[sliceReuse] as Map<String, (String, List<TextureFile>)>?;
  final found = sha == null ? null : table?[reuseKey(sha, stem)];
  if (found case (final String o, final List<TextureFile> files)) {
    final held = files.every((x) {
      final g = sliceGameFile(o, x.$1);
      return g != null &&
          g.length == x.$3 &&
          (g.crc ?? crc32(g.bytes())) == x.$2;
    });
    if (held) return PoolOutput(const [], (flags, sha, files, o));
  }
  final out = [
    for (final (rel, b) in convertTexture(info, mips: true).files(stem))
      ('textures/$rel', b),
  ];
  return PoolOutput(out, (
    flags,
    sha,
    [
      if (sha != null)
        for (final (rel, b) in out) (rel, crc32(b), b.length),
    ],
    null,
  ));
}
