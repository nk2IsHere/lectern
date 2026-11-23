import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show Random;
import 'dart:typed_data' show Endian;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
// The in-memory GLB → SceneDocument importer is not exported (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/importer/in_memory_import.dart'
    show importGlbToSceneDocument;
import 'package:prismarine_jobs/prismarine_jobs.dart'
    show lowerThreadQos, restoreThreadQos;
import 'package:scene/scene.dart' as scene show sceneLog;
import 'package:vector_math/vector_math.dart' show degrees2Radians;

import 'camera_params.dart';
import 'pace.dart';
import 'paths.dart';

typedef Log = void Function(String message);

/// Serves absolute file paths: the realizer loads texture keys through
/// `bundle.load(key)`, and [rebaseTextureKeys] made them absolute.
///
/// A texture that isn't on disk is drawn with the exe's static black
/// texture (RGBA 0, 0, 0, 0; `ttcache:static_black_texture.d3dtx`), the
/// default every shader sampler parameter starts with (see formats/telltale/
/// visual/meshes.md "Textures the data names but the game never shipped"),
/// and is named once through [onMissing]. The shipped data names textures that
/// were never shipped (Ep104's obj_pigLauncherWitherA_redstoneLineOn emissive
/// map, obj_gunGatlingRedstone_glow.d3dtx, is in neither season's archives);
/// the exe draws on without them, so a missing texture must not stop a scene
/// loading.
class FileAssetBundle extends CachingAssetBundle {
  /// Where a missing texture is reported (once per path). The player points
  /// it at its log; the default prints.
  static void Function(String message) onMissing = (m) => debugPrint(m);

  static final _missing = <String>{};

  /// [key] when it is on disk; otherwise reports it (once) and returns false.
  static Future<bool> present(String key) async {
    if (await File(key).exists()) return true;
    if (_missing.add(key)) {
      onMissing(
        'missing texture $key: drawn with the static black texture, as the '
        'exe does',
      );
    }
    return false;
  }

  @override
  Future<ByteData> load(String key) async {
    // Read off the UI thread: a realize asks for all its textures at once,
    // and reading them in place held a frame for ~80 ms (TownFair).
    if (!await present(key)) return ByteData.sublistView(staticBlackPng);
    return ByteData.sublistView(await File(key).readAsBytes());
  }
}

/// A 1×1 PNG of the exe's static black texture: RGBA (0, 0, 0, 0).
final staticBlackPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, //
  0x0b, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00, //
  0x00, 0x05, 0x00, 0x01, 0x7a, 0x5e, 0xab, 0x3f, 0x00, 0x00, 0x00, 0x00, //
  0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82, //
]);

/// Where a missing prefab GLB is reported. Compose runs on a worker isolate,
/// so this prints there.
void Function(String message) onMissingGlb = (m) => debugPrint(m);

Uint8List _read(String path, String what) {
  final f = File(path);
  if (!f.existsSync()) throw FileSystemException('missing $what', path);
  return f.readAsBytesSync();
}

/// The `telltale.*` component types the slice writes. Registered as inert
/// placeholders so they survive realize as [ForeignComponent]s.
const telltaleComponentTypes = [
  'telltale.agent',
  'telltale.light',
  'telltale.camera',
  'telltale.scene',
  'telltale.clips',
  // A hidden alternate mesh a runtime `D3D Mesh` shows (the binding's swap).
  'telltale.altMesh',
  // An agent's own scene keys (data only today).
  'telltale.keys',
];

FsceneComponentRegistry telltaleRegistry() {
  final registry = FsceneComponentRegistry();
  registerBuiltinComponentCodecs(registry);
  for (final type in telltaleComponentTypes) {
    registry.register(PlaceholderComponentCodec(ComponentSchema(type)));
  }
  return registry;
}

/// The importer's warnings, but for our own `MCSM_*` extensions: the slice's
/// loaders read those themselves (formats/port/slice.md), so they are no
/// missing functionality.
void _importWarning(Object warning) {
  final m = '$warning';
  if (m.contains('"MCSM_')) return;
  // ignore: avoid_print
  print('glTF import: $m');
}

/// A GLB on disk as a scene document in flutter_scene's native frame (the same
/// emitter as its build hook), with texture keys made absolute. A GLB that
/// isn't on disk is an empty document (named once through [onMissingGlb]):
/// the agent draws nothing, as an agent whose mesh failed to load in the exe.
SceneDocument glbDocument(String path) {
  if (!File(path).existsSync()) {
    onMissingGlb('missing mesh $path: the agent draws nothing');
    return SceneDocument();
  }
  final bytes = _read(path, 'glb');
  final doc = _rekeyed(
    importGlbToSceneDocument(bytes, onWarning: _importWarning),
    bytes,
  );
  rebaseTextureKeys(doc, dirOf(path));
  return doc;
}

/// [doc] under a document id seeded from its geometry and its JSON (texture
/// names included). flutter_scene 0.24.3 seeds it from the binary buffer alone, and
/// compose shares prefab resources by (document id, local id), first wins: two
/// GLBs with the same geometry and different textures (the treehouse banners)
/// drew one texture.
SceneDocument _rekeyed(SceneDocument doc, Uint8List bytes) {
  // FNV-1a over the importer's (buffer-derived) id and the GLB's JSON chunk.
  var hash = 0x811c9dc5;
  void mix(int b) => hash = ((hash ^ b) * 0x01000193) & 0xffffffff;
  doc.documentId.bytes.forEach(mix);
  final json = ByteData.sublistView(bytes).getUint32(12, Endian.little);
  for (var i = 20; i < 20 + json && i < bytes.length; i++) {
    mix(bytes[i]);
  }
  final out = SceneDocument(
    documentId: DocumentId.generate(Random(hash)),
    allocator: doc.allocator,
    stage: doc.stage,
  )..formatVersion = doc.formatVersion;
  out.generator = doc.generator;
  out.featuresUsed.addAll(doc.featuresUsed);
  out.featuresRequired.addAll(doc.featuresRequired);
  out.resources.addAll(doc.resources);
  out.nodes.addAll(doc.nodes);
  out.roots.addAll(doc.roots);
  out.skins.addAll(doc.skins);
  out.animations.addAll(doc.animations);
  out.payloads.addAll(doc.payloads);
  out.unknown.addAll(doc.unknown);
  out.unknownChunks.addAll(doc.unknownChunks);
  out.views.addAll(doc.views);
  return out;
}

/// Loads a slice `.fscene` from disk: composes every prefab instance from its GLB
/// (`../rigs/x.glb` relative to the document) and realizes it with file-backed
/// textures. A missing scene is an error naming the file; a missing GLB or
/// texture is named and drawn as the exe does (nothing, the static black
/// texture). Without [prefabs] the agents' nodes and components load alone,
/// with nothing to draw (a scene another renderer draws: S2's).
Future<Node> loadSlice(
  String fscenePath, {
  required bool nearest,
  required Log log,
  bool prefabs = true,
}) async {
  final sw = Stopwatch()..start();
  // Parsing the document and its prefab GLBs is pure Dart: it runs on a
  // worker isolate, so a scene loaded ahead of time (ScenePreload, the UI
  // scenes) doesn't stall the frames drawn meanwhile. The result is the
  // same document (ids are seeded from the data).
  final (doc, glbs) = await _composeOnWorker(fscenePath, prefabs);
  final composeMs = sw.elapsedMilliseconds;
  // A texture that exists but doesn't decode is only reported through debugPrint
  // (resource_realizer.dart `_preloadTexture`) and becomes a white placeholder.
  final failed = <String>[];
  final previous = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null &&
        message.startsWith('fscene: failed to load texture')) {
      failed.add(message);
    }
    previous(message, wrapWidth: wrapWidth);
  };
  final Node root;
  var texturesMs = 0, geometryMs = 0, nodesMs = 0;
  try {
    final resources = ResourceRealizer(doc, bundle: FileAssetBundle());
    await resources.preload();
    texturesMs = sw.elapsedMilliseconds - composeMs;
    // The geometry uploads, paced: realize would build them all in one
    // synchronous pass (a TownFair's ~2,700 primitives, hundreds of ms).
    for (final MapEntry(:key, :value) in doc.resources.entries) {
      if (value is! GeometryResource) continue;
      resources.geometry(key);
      if (loadPace() case final p?) await p;
    }
    geometryMs = sw.elapsedMilliseconds - composeMs - texturesMs;
    final nodesSw = Stopwatch()..start();
    root = await realizeSceneAsync(
      doc,
      registry: telltaleRegistry(),
      resources: resources,
    );
    nodesMs = nodesSw.elapsedMilliseconds;
    // Every payload is realized now (textures preloaded, each geometry
    // built above, skins and the rest by the realize); the document lives
    // on (each realized object's resource origin holds it), its chunk bytes
    // need not: the CPU copy of every vertex buffer, index buffer and
    // embedded image (perf: ~420 MB with the 72 UI scenes loaded). A later
    // realize from this document would fail loudly (the realizer throws on
    // a payload without bytes).
    for (final p in doc.payloads.values) {
      p.bytes = null;
    }
  } finally {
    debugPrint = previous;
  }
  if (failed.isNotEmpty) {
    throw StateError(
      '${failed.length} textures failed to load; first: ${failed.first}',
    );
  }
  final realizeMs = sw.elapsedMilliseconds - composeMs;
  final sampled = nearest ? forceNearestSampling(root) : 0;
  final unculled = unculledSkinned(root);
  final c = _counts(root);
  log(
    'loaded $fscenePath: $glbs prefab GLBs; compose $composeMs ms, '
    'realize $realizeMs ms (textures $texturesMs, geometry $geometryMs, '
    'nodes $nodesMs); ${c.nodes} nodes, ${c.meshes} mesh nodes, '
    '${c.skinned} skinned ($unculled unculled), ${c.foreign} telltale '
    'components; nearest sampling on $sampled primitives',
  );
  return root;
}

/// [_compose] on a worker isolate. Its own function: the closure sent must
/// capture nothing but the path and the flag.
Future<(SceneDocument, int)> _composeOnWorker(
  String fscenePath,
  bool prefabs,
) => Isolate.run(
  () => _compose(fscenePath, prefabs),
  debugName: 'fscene compose',
);

/// [parse] in the background role: a scene preloaded during play parses off
/// the frame's threads. Lowered and restored around synchronous work only:
/// after an await the isolate may run on another pool thread, which the
/// restore would then set while the lowered one stayed low.
T _parse<T>(T Function() parse) {
  final prev = lowerThreadQos();
  try {
    return parse();
  } finally {
    restoreThreadQos(prev);
  }
}

/// [fscenePath]'s document with every prefab instance composed from its
/// GLB (an empty document each without [prefabs]), and the number of
/// prefab GLBs loaded.
Future<(SceneDocument, int)> _compose(String fscenePath, bool prefabs) async {
  final doc = _parse(() => readFscene(utf8.decode(_read(fscenePath, 'scene'))));
  final dir = dirOf(fscenePath);
  var glbs = 0;
  // Without prefabs every instance composes from an empty document, so each
  // of its overrides names a member that is not there, and the scene package
  // warns once an override (over a thousand lines a scene).
  final sink = scene.sceneLog;
  if (!prefabs) scene.sceneLog = _withoutOverrideMisses;
  try {
    final composed = await composeSceneAsync(
      doc,
      load: (ref) async {
        if (!prefabs) return SceneDocument();
        glbs++;
        return _parse(() => glbDocument(joinPath(dir, ref.key)));
      },
    );
    // A texture key that isn't on disk is served black by [FileAssetBundle]
    // (named there, on the main isolate).
    return (composed, glbs);
  } finally {
    scene.sceneLog = sink;
  }
}

void _withoutOverrideMisses(String message) {
  if (message.startsWith('fscene: override target ')) return;
  // The scene package's own default sink.
  // ignore: avoid_print
  print(message);
}

({int nodes, int meshes, int skinned, int foreign}) _counts(Node root) {
  var nodes = 0, meshes = 0, skinned = 0, foreign = 0;
  void walk(Node n) {
    nodes++;
    if (n.mesh != null) meshes++;
    if (n.skin != null) skinned++;
    foreign += n.getComponents<ForeignComponent>().length;
    n.children.forEach(walk);
  }

  walk(root);
  return (nodes: nodes, meshes: meshes, skinned: skinned, foreign: foreign);
}

/// Turns frustum culling off on every skinned node under [root]; returns how
/// many. flutter_scene bounds a skinned primitive by the pose union of its
/// GLB's own clips, and our rigs carry none, so the box is the bind pose and
/// posed meshes vanish (a lying Jesse's head, the squid's legs). The exe
/// bounds a skinned agent by its bone-palette spheres under the current pose
/// (see formats/telltale/visual/shadows.md "View culling"); drawing the mesh
/// is the faithful result. The flag covers the
/// main, shadow and outline passes; [Node.clone] doesn't copy it, so a
/// runtime clone of a rig must call this again.
int unculledSkinned(Node root) {
  var count = 0;
  void walk(Node n) {
    if (n.skin != null) {
      n.frustumCulled = false;
      count++;
    }
    n.children.forEach(walk);
  }

  walk(root);
  return count;
}

/// The document path drops glTF samplers, so textures come back trilinear; our
/// GLBs ask for NEAREST. Re-binds every base-colour texture with point sampling.
int forceNearestSampling(Node root) {
  final cache = <TextureSource, TextureSource>{};
  var count = 0;
  for (final node in root.meshNodes) {
    for (final primitive in node.mesh!.primitives) {
      final material = primitive.material;
      if (material is! PhysicallyBasedMaterial) continue;
      final source = material.baseColorTexture;
      final texture = source?.sampledTexture;
      if (source == null || texture == null) continue;
      material.baseColorTexture = cache.putIfAbsent(
        source,
        () => GpuTextureSource(
          texture,
          sampler: gpu.SamplerOptions(
            minFilter: gpu.MinMagFilter.nearest,
            magFilter: gpu.MinMagFilter.nearest,
            mipFilter: gpu.MipFilter.nearest,
            widthAddressMode: source.sampledSampler.widthAddressMode,
            heightAddressMode: source.sampledSampler.heightAddressMode,
          ),
        ),
      );
      count++;
    }
  }
  return count;
}

/// A camera at the Telltale camera agent [name], from its `telltale.camera` keys.
Camera cameraFromAgent(Node root, String name, {required Log log}) {
  final node =
      root.getChildByName(name) ??
      (throw StateError('no camera agent "$name" in the scene'));
  double? fov, scale;
  for (final c in node.getComponents<ForeignComponent>()) {
    if (c.spec.type != 'telltale.camera') continue;
    final keys = c.spec.properties['keys'];
    if (keys is! MapValue) continue;
    if (keys.values['Field of View'] case DoubleValue(:final value)) {
      fov = value;
    }
    if (keys.values['Field of View Scale'] case DoubleValue(:final value)) {
      scale = value;
    }
  }
  if (fov == null) {
    throw StateError('camera agent "$name" has no Field of View');
  }
  final cam = telltaleCamera(
    node.globalTransform,
    fieldOfView: fov,
    fieldOfViewScale: scale ?? 1,
  );
  log(
    'camera $name: eye ${cam.eye} target ${cam.target} fov ${cam.fovDegrees}°',
  );
  return PerspectiveCamera(
    position: cam.eye,
    target: cam.target,
    up: cam.up,
    fovRadiansY: cam.fovDegrees * degrees2Radians,
    fovNear: 0.05,
    fovFar: 2000,
  );
}
