// Spike 2f: loading our converted slice (.fscene + .glb + external .png) from
// the file system at runtime, without bundling Flutter assets.
//
// Everything here uses flutter_scene 0.24.3 public API except
// importGlbToSceneDocument, which lives in an implementation file
// (lib/src/importer/in_memory_import.dart) and is not exported.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/importer/in_memory_import.dart'
    show importGlbToSceneDocument;
import 'package:scene/scene.dart' as sd show ResourceSpec;

void log(String message) {
  // ignore: avoid_print
  print('[spike] $message');
}

/// An AssetBundle that serves absolute file-system paths. flutter_scene's
/// ResourceRealizer loads TextureResource.asset keys through
/// `bundle.load(key)` (asset_helpers.dart:59), so absolute keys work.
class FileAssetBundle extends CachingAssetBundle {
  FileAssetBundle();

  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    if (!await file.exists()) {
      throw FileSystemException('FileAssetBundle: no such file', key);
    }
    return ByteData.sublistView(await file.readAsBytes());
  }
}

String _dirOf(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? '.' : path.substring(0, slash);
}

/// Joins [rel] onto [dir] and normalizes `.`/`..`.
String joinPath(String dir, String rel) {
  if (rel.startsWith('/')) return rel;
  final out = <String>[];
  for (final segment in [...dir.split('/'), ...rel.split('/')]) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(segment);
  }
  return '/${out.join('/')}';
}

// ---------------------------------------------------------------------------
// Path A: the runtime glTF importer (Node.fromGlbBytes / Node.fromGltfBytes).
// ---------------------------------------------------------------------------

/// Path A1: Node.fromGlbBytes as-is. Its importer passes resolveUri: null
/// (runtime_importer.dart:49-53), so external image URIs fall back to a 1x1
/// white placeholder (texture_builder.dart:51-56).
Future<Node> loadGlbRuntimePlain(String glbPath) async {
  final bytes = await File(glbPath).readAsBytes();
  return Node.fromGlbBytes(bytes);
}

/// Path A2: rewrap the GLB as a multi-file glTF (give buffer 0 a URI that the
/// resolver maps back to the BIN chunk) so Node.fromGltfBytes resolves the
/// external `../textures/*.png` URIs relative to the .glb's directory.
Future<Node> loadGlbRuntimeWithTextures(String glbPath) async {
  final bytes = await File(glbPath).readAsBytes();
  final glb = splitGlb(bytes);
  final json = jsonDecode(utf8.decode(glb.json)) as Map<String, Object?>;
  const binUri = '__glb_bin_chunk__.bin';
  final buffers = (json['buffers'] as List).cast<Map<String, Object?>>();
  buffers[0] = {...buffers[0], 'uri': binUri};
  final dir = _dirOf(glbPath);
  return Node.fromGltfBytes(
    Uint8List.fromList(utf8.encode(jsonEncode(json))),
    resolveUri: (uri) async {
      if (uri == binUri) return glb.bin;
      return File(joinPath(dir, uri)).readAsBytes();
    },
  );
}

/// Minimal GLB container split (header + JSON chunk + optional BIN chunk).
({Uint8List json, Uint8List bin}) splitGlb(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (data.getUint32(0, Endian.little) != 0x46546C67) {
    throw const FormatException('not a GLB');
  }
  var offset = 12;
  Uint8List? json;
  Uint8List bin = Uint8List(0);
  while (offset + 8 <= bytes.length) {
    final length = data.getUint32(offset, Endian.little);
    final type = data.getUint32(offset + 4, Endian.little);
    final chunk = Uint8List.sublistView(bytes, offset + 8, offset + 8 + length);
    if (type == 0x4E4F534A) json = chunk;
    if (type == 0x004E4942) bin = chunk;
    offset += 8 + length;
  }
  return (json: json!, bin: bin);
}

// ---------------------------------------------------------------------------
// Path B: the document path (glb -> SceneDocument, compose, realize).
// ---------------------------------------------------------------------------

/// Converts a .glb on disk to a SceneDocument (native coordinates, the same
/// emitter the build hook uses: fscene_emitter.dart, bakeNative), and rebases
/// each external-image TextureResource key from glTF-relative
/// (`../textures/x.png`) to an absolute path that [FileAssetBundle] serves.
SceneDocument glbFileToDocument(String glbPath) {
  final bytes = File(glbPath).readAsBytesSync();
  final document = importGlbToSceneDocument(bytes);
  rebaseTextureKeys(document, _dirOf(glbPath));
  return document;
}

/// Public-API alternative: a .fsceneb pre-cooked with
/// `dart run flutter_scene:import -i x.glb -o x.fsceneb`, read with
/// readFsceneb (exported by package:flutter_scene/fscene.dart). Image keys are
/// still the GLB's `../textures/x.png`, so rebase against the GLB's directory.
SceneDocument cookedFileToDocument(String fscenebPath, String glbDir) {
  final document = readFsceneb(File(fscenebPath).readAsBytesSync());
  rebaseTextureKeys(document, glbDir);
  return document;
}

void rebaseTextureKeys(SceneDocument document, String dir) {
  final entries = document.resources.entries.toList();
  for (final entry in entries) {
    final sd.ResourceSpec resource = entry.value;
    if (resource is TextureResource && resource.asset != null) {
      document.resources[entry.key] = TextureResource(
        resource.id,
        asset: AssetRef(joinPath(dir, resource.asset!.key)),
        content: resource.content,
      );
    }
  }
}

/// The component registry: built-ins plus inert, lossless placeholders for
/// our telltale.* components (otherwise realize.dart:171-178 skips them).
FsceneComponentRegistry telltaleRegistry() {
  final registry = FsceneComponentRegistry();
  registerBuiltinComponentCodecs(registry);
  for (final type in const [
    'telltale.agent',
    'telltale.light',
    'telltale.camera',
    'telltale.scene',
    'telltale.clips',
  ]) {
    registry.register(PlaceholderComponentCodec(ComponentSchema(type)));
  }
  return registry;
}

class LoadStats {
  int prefabs = 0;
  int textures = 0;
  final Stopwatch glbImport = Stopwatch();
}

/// Loads a `.fscene` from an absolute path: reads it, composes every eager
/// prefab instance (resolving `../rigs/x.glb` relative to the document and
/// importing each GLB in memory), and realizes with a file-backed bundle.
Future<(Node, SceneDocument, LoadStats)> loadFsceneFromFile(
  String fscenePath, {
  FsceneComponentRegistry? registry,
}) async {
  final stats = LoadStats();
  final sw = Stopwatch()..start();
  final document = readFscene(await File(fscenePath).readAsString());
  log(
    'readFscene: ${sw.elapsedMilliseconds} ms, '
    '${document.nodes.length} nodes',
  );
  final dir = _dirOf(fscenePath);

  sw.reset();
  final composed = await composeSceneAsync(
    document,
    load: (ref) async {
      stats.prefabs++;
      stats.glbImport.start();
      try {
        return glbFileToDocument(joinPath(dir, ref.key));
      } finally {
        stats.glbImport.stop();
      }
    },
  );
  stats.textures = composed.resources.values
      .whereType<TextureResource>()
      .length;
  final uniqueKeys = {
    for (final t in composed.resources.values.whereType<TextureResource>())
      t.asset?.key,
  };
  log(
    'texture resources: ${stats.textures}, distinct image files: '
    '${uniqueKeys.length}',
  );
  log(
    'composeSceneAsync: ${sw.elapsedMilliseconds} ms '
    '(${stats.prefabs} prefab GLBs imported in '
    '${stats.glbImport.elapsedMilliseconds} ms), '
    '${composed.nodes.length} composed nodes, '
    '${composed.resources.length} resources '
    '(${stats.textures} textures), ${composed.payloads.length} payloads',
  );

  sw.reset();
  final root = await realizeSceneAsync(
    composed,
    registry: registry ?? telltaleRegistry(),
    bundle: FileAssetBundle(),
  );
  log('realizeSceneAsync: ${sw.elapsedMilliseconds} ms');
  return (root, composed, stats);
}

/// The document path drops glTF samplers (fscene_emitter.dart, "TODO(gltf-
/// sampler)"), so textures come back trilinear. Our GLBs ask for NEAREST;
/// re-bind every base-color texture with point sampling (mips kept).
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

/// Loads a single .glb through the document path (same as a prefab).
Future<Node> loadGlbAsDocument(String glbPath) async {
  final document = glbFileToDocument(glbPath);
  return realizeSceneAsync(document, bundle: FileAssetBundle());
}
