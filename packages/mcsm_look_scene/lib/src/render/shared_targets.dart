// The look passes' intermediate targets, shared by every scene host.
//
// The glow chain, the DOF chain, SMAA's edges and weights and the shadow
// occlusion buffer are written and read within one scene's frame, never
// across frames, and the hosts render one after another on one GPU queue
// (Metal orders and tracks the uses), as one set of render targets serves
// every scene in the exe (D3D9 render targets 0–39). One set per size, not
// one per host: a host per scene (72 UI scenes are loaded at startup) each
// holding its own full-screen chain cost gigabytes at a Retina window.

import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_paths/mcsm_paths.dart';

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

/// A PNG file of the slice (one level, no mips) shared by every host and
/// text that draws it: one GPU copy per file while anything holds it
/// (in-flight loads are joined). The image codec reads a PNG back through
/// premultiplied alpha, which rounds the colour of every texel whose alpha
/// is under 255.
Future<gpu.Texture> sharedFileTexture(GameFile png) async {
  final key = '$png';
  if (_liveFiles[key]?.target case final t?) return t;
  final pending = _filesInFlight[key] ??= _pngTexture(png);
  try {
    final t = await pending;
    _liveFiles[key] = WeakReference(t);
    return t;
  } finally {
    if (identical(_filesInFlight[key], pending)) _filesInFlight.remove(key);
  }
}

Future<gpu.Texture> _pngTexture(GameFile png) async {
  final codec = await ui.instantiateImageCodec(await png.bytesAsync());
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  try {
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      image.width,
      image.height,
    );
    t.overwrite(bytes!);
    return t;
  } finally {
    image.dispose();
  }
}

final _filesInFlight = <String, Future<gpu.Texture>>{};
final _liveFiles = <String, WeakReference<gpu.Texture>>{};
