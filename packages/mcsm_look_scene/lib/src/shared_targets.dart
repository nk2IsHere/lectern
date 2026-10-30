// The look passes' intermediate targets, shared by every scene host.
//
// The glow chain, the DOF chain, SMAA's edges and weights and the shadow
// occlusion buffer are written and read within one scene's frame, never
// across frames, and the hosts render one after another on one GPU queue
// (Metal orders and tracks the uses), as one set of render targets serves
// every scene in the exe (D3D9 render targets 0–39). One set per size, not
// one per host: a host per scene (72 UI scenes are loaded at startup) each
// holding its own full-screen chain cost gigabytes at a Retina window.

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
Future<gpu.Texture> sharedFileTexture(
  String path, {
  bool mipmaps = false,
}) async {
  final key = mipmaps ? '$path|mips' : path;
  if (_liveFiles[key]?.target case final t?) return t;
  final pending = _filesInFlight[key] ??= () async {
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
