import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show Random;
import 'dart:typed_data' show Endian;

import 'package:mcsm_jobs/mcsm_jobs.dart' show lowerThreadQos, restoreThreadQos;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
// The in-memory GLB → SceneDocument importer is not exported (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/importer/in_memory_import.dart'
    show importGlbToSceneDocument;
import 'package:vector_math/vector_math.dart' show degrees2Radians;

import 'camera_params.dart';
import 'pace.dart';
import 'paths.dart';

typedef Log = void Function(String message);

/// Serves absolute file paths: the realizer loads texture keys through
/// `bundle.load(key)`, and [rebaseTextureKeys] made them absolute.
class FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    // Read off the UI thread: a realize asks for all its textures at once,
    // and reading them in place held a frame for ~80 ms (TownFair).
    final f = File(key);
    if (!await f.exists()) throw FileSystemException('missing texture', key);
    return ByteData.sublistView(await f.readAsBytes());
  }
}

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

/// A GLB on disk as a scene document in flutter_scene's native frame (the same
/// emitter as its build hook), with texture keys made absolute.
SceneDocument glbDocument(String path) {
  final bytes = _read(path, 'glb');
  final doc = _rekeyed(importGlbToSceneDocument(bytes), bytes);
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
/// textures. A missing scene, GLB or texture is an error naming the file.
Future<Node> loadSlice(
  String fscenePath, {
  required bool nearest,
  required Log log,
}) async {
  final sw = Stopwatch()..start();
  // Parsing the document and its prefab GLBs is pure Dart: it runs on a
  // worker isolate, so a scene loaded ahead of time (ScenePreload, the UI
  // scenes) doesn't stall the frames drawn meanwhile. The result is the
  // same document (ids are seeded from the data).
  final (doc, prefabs) = await _composeOnWorker(fscenePath);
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
    'loaded $fscenePath: $prefabs prefab GLBs; compose $composeMs ms, '
    'realize $realizeMs ms (textures $texturesMs, geometry $geometryMs, '
    'nodes $nodesMs); ${c.nodes} nodes, ${c.meshes} mesh nodes, '
    '${c.skinned} skinned ($unculled unculled), ${c.foreign} telltale '
    'components; nearest sampling on $sampled primitives',
  );
  return root;
}

/// [_compose] on a worker isolate. Its own function: the closure sent must
/// capture nothing but the path.
Future<(SceneDocument, int)> _composeOnWorker(String fscenePath) =>
    // At utility QoS: a scene preloaded during play parses on the
    // efficiency cores.
    Isolate.run(() async {
      final qos = lowerThreadQos();
      try {
        return await _compose(fscenePath);
      } finally {
        restoreThreadQos(qos);
      }
    }, debugName: 'fscene compose');

/// [fscenePath]'s document with every prefab instance composed from its
/// GLB, and the number of prefab GLBs loaded. A missing texture is an error
/// naming the file (the realizer would log it and render white).
Future<(SceneDocument, int)> _compose(String fscenePath) async {
  final doc = readFscene(utf8.decode(_read(fscenePath, 'scene')));
  final dir = dirOf(fscenePath);
  var prefabs = 0;
  final composed = await composeSceneAsync(
    doc,
    load: (ref) async {
      prefabs++;
      return glbDocument(joinPath(dir, ref.key));
    },
  );
  for (final t in composed.resources.values.whereType<TextureResource>()) {
    final key = t.asset?.key;
    if (key != null && !File(key).existsSync()) {
      throw FileSystemException('missing texture', key);
    }
  }
  return (composed, prefabs);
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
/// [EXE 0x6a8910 → 0x69dac0]; drawing the mesh is the faithful result
/// (research/2026-10-13/REPORT-montage-bugs.md S2). The flag covers the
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
