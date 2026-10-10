import 'dart:io';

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

import 'args.dart';
import 'camera_params.dart';
import 'manifest.dart';
import 'paths.dart';
import 'pose_plan.dart';

typedef Log = void Function(String message);

/// Serves absolute file paths: the realizer loads texture keys through
/// `bundle.load(key)`, and [rebaseTextureKeys] made them absolute.
class FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(_read(key, 'texture'));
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
  final doc = importGlbToSceneDocument(_read(path, 'glb'));
  rebaseTextureKeys(doc, dirOf(path));
  return doc;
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
  final doc = readFscene(sliceText(_read(fscenePath, 'scene')));
  final dir = dirOf(fscenePath);
  var prefabs = 0;
  final composed = await composeSceneAsync(
    doc,
    load: (ref) async {
      prefabs++;
      return glbDocument(joinPath(dir, ref.key));
    },
  );
  final composeMs = sw.elapsedMilliseconds;
  // The realizer logs a missing texture and renders white; fail instead.
  for (final t in composed.resources.values.whereType<TextureResource>()) {
    final key = t.asset?.key;
    if (key != null && !File(key).existsSync()) {
      throw FileSystemException('missing texture', key);
    }
  }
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
  try {
    root = await realizeSceneAsync(
      composed,
      registry: telltaleRegistry(),
      bundle: FileAssetBundle(),
    );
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
  final c = _counts(root);
  log(
    'loaded $fscenePath: $prefabs prefab GLBs; compose $composeMs ms, '
    'realize $realizeMs ms; ${c.nodes} nodes, ${c.meshes} mesh nodes, '
    '${c.skinned} skinned, ${c.foreign} telltale components; '
    'nearest sampling on $sampled primitives',
  );
  return root;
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

/// Whether [name] resolves under [bindRoot] the way flutter_scene binds channels
/// (the root itself, or a descendant by name).
bool _resolves(Node bindRoot, String name) =>
    bindRoot.name == name || bindRoot.getChildByName(name) != null;

/// Poses the agent named by [spec] with its clip GLB at a fixed time. A clip that
/// binds no joint of the agent is an error (flutter_scene only asserts in debug).
Future<void> pose(Node root, PoseSpec spec, {required Log log}) async {
  final target =
      root.getChildByName(spec.agent) ??
      (throw StateError('no pose agent "${spec.agent}" in the scene'));
  final clipRoot = await realizeSceneAsync(
    glbDocument(spec.clipPath),
    bundle: FileAssetBundle(),
  );
  var poses = 0;
  for (final a in clipRoot.parsedAnimations) {
    final binding = bindingOf(a.name);
    if (binding == PoseBinding.skip || a.channels.isEmpty) continue;
    var bindTo = target;
    if (binding == PoseBinding.rootJoint) {
      final joint = a.channels.first.bindTarget.nodeName;
      bindTo =
          target.getChildByName(joint) ??
          (throw StateError(
            '${spec.clipPath}: root joint "$joint" is not under "${spec.agent}"',
          ));
    }
    final bound = a.channels
        .where((c) => _resolves(bindTo, c.bindTarget.nodeName))
        .length;
    // Clips are per skeleton: every channel must find its joint. (Skeletons share
    // joint names, so "some bound" doesn't mean the right character.)
    if (bound != a.channels.length) {
      throw StateError(
        '${spec.clipPath} ("${a.name}") binds $bound of ${a.channels.length} '
        'channels on "${spec.agent}"',
      );
    }
    bindTo.createAnimationClip(a)
      ..weight = 1
      ..loop = false
      ..seek(spec.seconds);
    if (binding == PoseBinding.character) poses++;
    log(
      'pose ${spec.agent}: "${a.name}" $bound/${a.channels.length} channels '
      'at ${spec.seconds} s',
    );
  }
  if (poses == 0) throw StateError('${spec.clipPath} has no pose animation');
}
