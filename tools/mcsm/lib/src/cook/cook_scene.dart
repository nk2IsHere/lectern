import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_look/mcsm_look.dart' show ktx2LevelRgba8;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import '../work_pool.dart';
import 'cook_geometry.dart';

/// The meshes a scene's agents list (`telltale.agent` components' mesh
/// lists name `<stem>.d3dmesh`; the slice has `meshes/<stem>.glb`).
Set<String> sceneMeshStems(Map<String, Object?> fscene) {
  final out = <String>{};
  for (final node in ((fscene['nodes'] as Map?) ?? const {}).values) {
    for (final c in ((node as Map)['components'] as List?) ?? const []) {
      if ((c as Map)['type'] != 'telltale.agent') continue;
      final list = ((c['properties'] as Map)['meshes'] as Map?)?['list'];
      for (final e in (list as List?) ?? const []) {
        final s = (e as Map)['s'];
        if (s is String && s.endsWith('.d3dmesh')) {
          out.add(s.substring(0, s.length - '.d3dmesh'.length));
        }
      }
    }
  }
  return out;
}

/// The texture stems [glb]'s glTF images name (`../textures/<stem>.…`),
/// and with [materials] those its materials' `extras.textures` name (S1's
/// lightmap, emissive, normal, environment and detail maps).
Set<String> meshTextureStems(GameFile glb, {bool materials = false}) {
  final j = readGlb(glb.bytes()).json;
  String stem(String uri) => uri.split('/').last.split('.').first;
  return {
    for (final img in (j['images'] as List?) ?? const [])
      if ((img as Map)['uri'] case final String uri) stem(uri),
    if (materials)
      for (final m in (j['materials'] as List?) ?? const [])
        for (final t
            in ((((m as Map)['extras'] as Map?)?['textures'] as Map?) ??
                    const {})
                .values)
          if (t is String) stem(t),
  };
}

String _sceneKey(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'\.scene$'), '');

/// Mesh stem → slice-relative rig GLB by scene, for the agents that have one
/// (manifest.json's agents, `outputs.rig`).
Map<String, Map<String, String>> _rigsByScene(String slice) {
  final m =
      jsonDecode(_file(slice, 'manifest.json').readAsString())
          as Map<String, Object?>;
  // A one-scene slice's agents name no scene: they are the manifest's.
  final main = m['scene'] is String ? _sceneKey(m['scene']! as String) : null;
  final out = <String, Map<String, String>>{};
  for (final a in (sliceRecord(slice, 'agents') as List?) ?? const []) {
    a as Map;
    final own = a['scene'] is String ? _sceneKey(a['scene']! as String) : main;
    if (own == null) continue;
    final rig = (a['outputs'] as Map?)?['rig'];
    if (rig is! String) continue;
    for (final e in (a['meshes'] as List?) ?? const []) {
      final name = (e as Map)['mesh'];
      if (name is String && name.endsWith('.d3dmesh')) {
        (out[own] ??= {})[name.substring(0, name.length - 8)] = rig;
      }
    }
  }
  return out;
}

/// The values that the cook of a slice shares with its workers. They are
/// the hashes of its manifest and its cooked agents by path and the rigs by
/// scene.
typedef CookShared = ({
  Map<String, String> hashes,
  Map<String, Map<String, String>> rigs,
});

/// The reads that the cook of a slice's scenes repeats, each done once. It
/// keeps the hashes of the input files and the rigs of the scenes. One value
/// serves one cook of one slice, which does not change these files.
class CookReads {
  CookReads();

  /// The reads of a worker, which starts with the values of [shared].
  CookReads.shared(CookShared shared)
    : _seeds = shared.hashes,
      _rigs = shared.rigs;

  final _hashes = <String, String>{};
  Map<String, String> _seeds = const {};
  Map<String, Map<String, String>>? _rigs;

  /// The SHA-1 of [f] in hex.
  String hash(GameFile f) =>
      _hashes['${f.path}|${f.entry}'] ??= sha1.convert(f.bytes()).toString();

  /// The SHA-1 of [f], the file [rel] of the slice, in hex.
  String hashOf(GameFile f, String rel) => _seeds[rel] ?? hash(f);

  /// Mesh stem → rig GLB of the agents of the scene [sceneFile]
  /// (`<name>.fscene`) of [slice].
  Map<String, String> rigsOf(String slice, String sceneFile) =>
      (_rigs ??= _rigsByScene(slice))[_sceneKey(
        sceneFile.substring(0, sceneFile.length - 7),
      )] ??
      const {};

  /// The values for the workers that cook [slice]'s scenes.
  CookShared share(String slice) => (
    hashes: {
      'manifest.json': hash(_file(slice, 'manifest.json')),
      if (overlayGameFile(slice, 'cooked/agents.json') case final a?)
        'cooked/agents.json': hash(a),
    },
    rigs: _rigs ??= _rigsByScene(slice),
  );
}

/// The file that holds [slice]'s asset list: an episode of the game folder
/// has its [assetsFile], a fresh slice (a remake's) only its manifest.
String _assetList(String slice) =>
    overlayGameFile(slice, assetsFile) != null ? assetsFile : 'manifest.json';

/// The file [rel] of the overlay [slice] itself, which must hold it.
GameFile _file(String slice, String rel) =>
    overlayGameFile(slice, rel) ??
    (throw FileSystemException('the slice has no such file', '$slice/$rel'));

/// Whether `<out>/cooked.json` was cooked from exactly the inputs it lists
/// as they are now. [out] may be a folder of a packed overlay's cooked
/// archive.
bool cookFresh(String slice, String out, [CookReads? reads]) {
  reads ??= CookReads();
  final f = diskGameFile('$out/cooked.json');
  if (f == null) return false;
  final j = jsonDecode(f.readAsString()) as Map<String, Object?>;
  if (j['version'] != cookVersion) return false;
  for (final MapEntry(:key, :value) in (j['inputs']! as Map).entries) {
    final input = sliceGameFile(slice, key);
    if (input == null || reads.hashOf(input, key) != value) return false;
  }
  return true;
}

/// Cooks scene [sceneFile] (`scenes/<name>.fscene`) of [slice] into [out]:
/// its static meshes' pools and its material textures' arrays, with
/// `cooked.json` describing them. Returns the cooked scene and the meshes
/// left for later (no editable form yet). [fsceneFrame] cooks an S1 slice's
/// meshes as S1's old look imported them ([cookGeometry]).
({CookedScene scene, List<String> skipped}) cookScene(
  String slice,
  String sceneFile,
  String out, {
  bool fsceneFrame = false,
  bool storedTexels = false,
  CookReads? reads,
}) {
  reads ??= CookReads();
  final file = _file(slice, 'scenes/$sceneFile');
  final fscene = jsonDecode(file.readAsString()) as Map<String, Object?>;
  return _cookMeshes(
    slice,
    sceneFile,
    sceneMeshStems(fscene),
    out,
    {'scenes/$sceneFile': reads.hash(file)},
    reads,
    rigOf: reads.rigsOf(slice, sceneFile),
    fsceneFrame: fsceneFrame,
    storedTexels: storedTexels,
  );
}

/// The cooked set of the meshes that no scene lists: `cooked/runtime`.
const runtimeSet = 'runtime';

/// The meshes of [slice]'s asset list ([sliceAssets], `meshes/<stem>.glb`)
/// that none of its [scenes] lists: the meshes of the agents the game's Lua
/// creates from a prop, such as the settings menu's legend buttons, the
/// action prompts and the crafting items. Empty without an asset list.
Set<String> runtimeMeshStems(String slice, Iterable<String> scenes) {
  final assets = sliceAssets(slice);
  if (assets.isEmpty) return {};
  final listed = <String>{
    for (final s in scenes)
      ...sceneMeshStems(
        jsonDecode(_file(slice, 'scenes/$s').readAsString())
            as Map<String, Object?>,
      ),
  };
  return {
    for (final a in assets)
      if (a['kind'] == 'mesh')
        for (final o in (a['outputs'] as List?) ?? const [])
          if (o is String && o.startsWith('meshes/') && o.endsWith('.glb'))
            o.substring(7, o.length - 4),
  }..removeAll(listed);
}

/// Cooks [runtimeMeshStems] of [slice] into [out] ([runtimeSet]) as a
/// scene's meshes are cooked ([cookScene]). The pulled passes find a mesh in
/// any cooked set, so an agent made at run time draws pulled from it.
({CookedScene scene, List<String> skipped}) cookRuntimeMeshes(
  String slice,
  Iterable<String> scenes,
  String out, {
  bool fsceneFrame = false,
  bool storedTexels = false,
  CookReads? reads,
}) {
  reads ??= CookReads();
  return _cookMeshes(
    slice,
    runtimeSet,
    runtimeMeshStems(slice, scenes),
    out,
    {
      _assetList(slice): reads.hash(_file(slice, _assetList(slice))),
      for (final s in scenes)
        'scenes/$s': reads.hash(_file(slice, 'scenes/$s')),
    },
    reads,
    fsceneFrame: fsceneFrame,
    storedTexels: storedTexels,
  );
}

/// Cooks the meshes [stems] of [slice] into [out] under the name [label],
/// with [sources] among the inputs that `cooked.json` lists. A mesh in
/// [rigOf] is read from its rig's GLB.
({CookedScene scene, List<String> skipped}) _cookMeshes(
  String slice,
  String label,
  Set<String> stems,
  String out,
  Map<String, String> sources,
  CookReads reads, {
  Map<String, String> rigOf = const {},
  bool fsceneFrame = false,
  bool storedTexels = false,
}) {
  Directory(out).createSync(recursive: true);
  // Pools of an earlier cook (another count or form) go first.
  for (final f in Directory(out).listSync().whereType<File>()) {
    if (f.uri.pathSegments.last.startsWith('pool_')) f.deleteSync();
  }
  final agents = overlayGameFile(slice, 'cooked/agents.json');
  final inputs = <String, String>{
    ...sources,
    'manifest.json': reads.hashOf(
      _file(slice, 'manifest.json'),
      'manifest.json',
    ),
    // The agents (their rigs) cooked beside it in a game folder episode.
    if (agents != null)
      'cooked/agents.json': reads.hashOf(agents, 'cooked/agents.json'),
  };
  final meshes = <String, MeshSource>{};
  final textures = <String>{};
  // A skinned agent's meshes are in its rig's GLB (the manifest's
  // outputs.rig), one glTF mesh per Telltale mesh with the rig's skin.
  for (final stem in stems) {
    final rig = rigOf[stem];
    final rel = rig ?? 'meshes/$stem.glb';
    final p = sliceGameFile(slice, rel);
    if (p == null) continue;
    meshes[stem] = (
      file: p,
      mesh: rig == null ? null : '$stem.d3dmesh',
      name: rel.startsWith('meshes/')
          ? stem
          : rel.substring(0, rel.length - '.glb'.length),
    );
    if (!inputs.containsKey(rel)) {
      inputs[rel] = reads.hash(p);
      textures.addAll(meshTextureStems(p, materials: fsceneFrame));
    }
  }
  final skipped = <String>[];
  final geometry = cookGeometry(meshes, out, skipped, fscene: fsceneFrame);
  // S1's arrays hold the texels its PNG path uploads: RGBA8, decoded from
  // the slice's KTX2 files as the PNGs were (the spec of S1's cook,
  // "Texels"); with [storedTexels], BC1 and BC3 as stored, for the GPU to
  // decode.
  final texels = fsceneFrame
      ? _fsceneTexels(slice, textures, stored: storedTexels)
      : resolvedTextures(slice, textures);
  final arrays = cookTextureArrays(
    texels?.path ?? slice,
    textures,
    out,
    layersKey: 'mcsm.layers',
    writer: 'mcsm_convert',
  );
  texels?.deleteSync(recursive: true);
  for (final a in arrays) {
    for (final s in a.layers) {
      inputs['textures/$s.ktx2'] = reads.hash(
        sliceGameFile(slice, 'textures/$s.ktx2')!,
      );
    }
  }
  final scene = CookedScene(
    scene: label,
    inputs: inputs,
    arrays: arrays,
    pools: geometry.pools,
    meshes: geometry.meshes,
  );
  File('$out/cooked.json').writeAsStringSync(jsonEncode(scene.toJson()));
  return (scene: scene, skipped: skipped);
}

/// Null when each of [stems] that [slice] has is a file in its own
/// `textures/` with the stem's spelling; else a temporary folder with
/// `textures/<stem>.ktx2` linked to where the game folder has it, or
/// written from its archive. An episode's overlay keeps its shared textures
/// in its base, and a file system that keeps the case of names finds a
/// file of another spelling only through the lookup.
Directory? resolvedTextures(String slice, Iterable<String> stems) {
  final found = {
    for (final stem in stems) stem: sliceGameFile(slice, 'textures/$stem.ktx2'),
  };
  final own = Directory(slice).absolute.path;
  if (found.entries.every(
    (e) => switch (e.value) {
      null => true,
      final f =>
        !f.packed &&
            File(f.path).absolute.path == '$own/textures/${e.key}.ktx2',
    },
  )) {
    return null;
  }
  final dir = Directory.systemTemp.createTempSync('textures');
  Directory('${dir.path}/textures').createSync();
  for (final MapEntry(key: stem, value: f) in found.entries) {
    final to = '${dir.path}/textures/$stem.ktx2';
    if (f == null) continue;
    if (f.packed) {
      File(to).writeAsBytesSync(f.bytes());
    } else {
      Link(to).createSync(File(f.path).absolute.path);
    }
  }
  return dir;
}

/// A temporary folder with `textures/<stem>.ktx2` for each of [stems] that
/// [slice] has: its levels decoded to RGBA8 ([ktx2LevelRgba8]), or, with
/// [stored], BC1 and BC3 levels as stored under the UNORM format: S1 samples
/// its textures as stored, never through an sRGB decode, as its PNG path
/// uploads them.
Directory _fsceneTexels(
  String slice,
  Iterable<String> stems, {
  bool stored = false,
}) {
  final dir = Directory.systemTemp.createTempSync('texels');
  Directory('${dir.path}/textures').createSync();
  for (final stem in stems) {
    final f = sliceGameFile(slice, 'textures/$stem.ktx2');
    if (f == null) continue;
    final k = readKtx2(f.bytes());
    if (k.layers > 1 || k.faces != 1) continue;
    final asStored = !stored
        ? null
        : switch (k.format) {
            Ktx2Format.bc1 || Ktx2Format.bc1Srgb => Ktx2Format.bc1,
            Ktx2Format.bc3 || Ktx2Format.bc3Srgb => Ktx2Format.bc3,
            _ => null,
          };
    File('${dir.path}/textures/$stem.ktx2').writeAsBytesSync(
      encodeKtx2(
        format: asStored ?? Ktx2Format.rgba8,
        width: k.width,
        height: k.height,
        levels: asStored != null
            ? k.levels
            : [for (var l = 0; l < k.levels.length; l++) ktx2LevelRgba8(k, l)],
        writer: 'mcsm_convert',
      ),
    );
  }
  return dir;
}

/// Returns the cook's line for the cooked set [stem] with its meshes,
/// pools, textures and arrays, the meshes left and the [ms] it took.
String cookReport(
  String stem,
  ({CookedScene scene, List<String> skipped}) r,
  int ms,
) {
  final c = r.scene;
  return '$stem: ${c.meshes.length} meshes in ${c.pools.length} pools, '
      '${c.arrays.fold(0, (n, a) => n + a.layers.length)} textures in '
      '${c.arrays.length} arrays, ${r.skipped.length} meshes left '
      '(no editable form), $ms ms';
}

/// The work of the scene cooks' workers by kind.
const Map<String, PoolWork> cookWork = {'scene': _cookSceneJob};

/// Cooks one scene of a slice unless it is fresh. Returns whether it was
/// fresh and the cook's line for it. A worker keeps one [CookReads] for
/// each slice.
PoolOutput _cookSceneJob(PoolContext c, PoolJob job) {
  final a =
      job.args!
          as ({
            String slice,
            String scene,
            String out,
            bool force,
            bool fsceneFrame,
            bool storedTexels,
          });
  final reads =
      (c.memo[a.slice] ??= CookReads.shared(c.memo[#cook]! as CookShared))
          as CookReads;
  final stem = a.scene.substring(0, a.scene.length - '.fscene'.length);
  if (!a.force && cookFresh(a.slice, a.out, reads)) {
    return PoolOutput(const [], (true, '$stem: fresh'));
  }
  final t = Stopwatch()..start();
  final r = cookScene(
    a.slice,
    a.scene,
    a.out,
    fsceneFrame: a.fsceneFrame,
    storedTexels: a.storedTexels,
    reads: reads,
  );
  return PoolOutput(const [], (
    false,
    cookReport(stem, r, t.elapsedMilliseconds),
  ));
}
