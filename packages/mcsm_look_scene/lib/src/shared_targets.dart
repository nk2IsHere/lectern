// The look passes' intermediate targets, shared by every scene host.
//
// The glow chain, the DOF chain, SMAA's edges and weights and the shadow
// occlusion buffer are written and read within one scene's frame, never
// across frames, and the hosts render one after another on one GPU queue
// (Metal orders and tracks the uses), as one set of render targets serves
// every scene in the exe (D3D9 render targets 0–39). One set per size, not
// one per host: a host per scene (72 UI scenes are loaded at startup) each
// holding its own full-screen chain cost gigabytes at a Retina window.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu_src;
import 'package:flutter_scene/src/render/frame_transients.dart'
    show rendererSubmissions;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show FileAssetBundle;

/// The [keep] most recently used values by key (a size), made on demand.
class SharedBySize<K, V> {
  SharedBySize({this.keep = 2});

  final int keep;
  final _byKey = <K, V>{};

  V get(K key, V Function() make) {
    final v = _byKey.remove(key) ?? make();
    _byKey[key] = v;
    while (_byKey.length > keep) {
      _byKey.remove(_byKey.keys.first);
    }
    return v;
  }
}

/// A texture file (straight from the slice: data content, no mips unless
/// [mipmaps]) shared by every host, particle and text that draws it: one GPU
/// copy per file (and mip choice) while anything holds it (in-flight loads
/// are joined).
///
/// [shippedMips] > 0: the texture's shipped mip levels below the base
/// (`<stem>.mip<k>.png` beside it, from the slicer) make the chain instead
/// of a generated one, as many as the GPU allocator takes for the size.
Future<gpu.Texture> sharedFileTexture(
  String path, {
  bool mipmaps = false,
  int shippedMips = 0,
}) async {
  final key = shippedMips > 0
      ? '$path|shipped'
      : mipmaps
      ? '$path|mips'
      : path;
  if (_liveFiles[key]?.target case final t?) return t;
  final pending = _filesInFlight[key] ??= () async {
    if (shippedMips > 0) return _shippedChain(path, shippedMips);
    return (await Texture2D.fromAsset(
      path,
      content: TextureContent.data,
      sampling: TextureSampling(mipmaps: mipmaps),
      bundle: FileAssetBundle(),
    )).sampledTexture!;
  }();
  try {
    final t = await pending;
    _liveFiles[key] = WeakReference(t);
    return t;
  } finally {
    if (identical(_filesInFlight[key], pending)) _filesInFlight.remove(key);
  }
}

/// The shipped mip levels the slice carries below texture [stem]'s base
/// (its sidecar's `mipFiles`; 0 for slices made before, or no sidecar).
int textureMipFiles(String slice, String stem) =>
    _mipFiles.putIfAbsent('$slice|${stem.toLowerCase()}', () {
      final f = File('$slice/textures/$stem.json');
      if (!f.existsSync()) return 0;
      final j = jsonDecode(f.readAsStringSync());
      return j is Map ? (j['mipFiles'] as num? ?? 0).toInt() : 0;
    });
final _mipFiles = <String, int>{};

/// [path]'s PNG and its [count] shipped mip PNGs uploaded level by level.
Future<gpu_src.Texture> _shippedChain(String path, int count) async {
  Future<(int, int, Uint8List)> rgba(String p) async {
    final codec = await ui.instantiateImageCodec(
      await File(p).readAsBytes(),
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return (image.width, image.height, bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  final dot = path.lastIndexOf('.');
  final stem = dot < 0 ? path : path.substring(0, dot);
  final base = await rgba(path);
  final (w, h, _) = base;
  final n = math.min(count + 1, gpu_src.Texture.fullMipCount(w, h));
  final levels = [
    base,
    for (var k = 1; k < n; k++) await rgba('$stem.mip$k.png'),
  ];
  final t = gpu_src.gpuContext.createTexture(
    gpu_src.StorageMode.hostVisible,
    w,
    h,
    mipLevelCount: n,
  );
  for (var k = 0; k < n; k++) {
    t.overwrite(ByteData.sublistView(levels[k].$3), mipLevel: k);
  }
  return t;
}

final _filesInFlight = <String, Future<gpu.Texture>>{};
final _liveFiles = <String, WeakReference<gpu.Texture>>{};

/// A run of passes that read each other's targets in turn (the glow and DOF
/// chains, SMAA's edges and weights) on one command buffer where the engine
/// allows several passes on one (mcsm7, `mcsmPassesPerCommandBuffer`); else
/// each pass submits its own, as before. The GPU work and its order are the
/// same: only the number of command buffers created and committed changes.
class PassRun {
  gpu_src.CommandBuffer? _cb;

  /// The command buffer for the next pass.
  gpu_src.CommandBuffer next() {
    if (!gpu_src.mcsmPassesPerCommandBuffer) {
      return gpu_src.gpuContext.createCommandBuffer();
    }
    return _cb ??= gpu_src.gpuContext.createCommandBuffer();
  }

  /// After a pass on [cb] (from [next]) is encoded.
  void done(gpu_src.CommandBuffer cb) {
    if (!identical(cb, _cb)) rendererSubmissions.submit(cb);
  }

  /// Submits the run's command buffer, before anything reads its targets.
  void submit() {
    final cb = _cb;
    if (cb == null) return;
    _cb = null;
    rendererSubmissions.submit(cb);
  }
}
