// The look passes' intermediate targets, shared by every scene host.
//
// The glow chain, the DOF chain, SMAA's edges and weights and the shadow
// occlusion buffer are written and read within one scene's frame, never
// across frames, and the hosts render one after another on one GPU queue
// (Metal orders and tracks the uses), as one set of render targets serves
// every scene in the exe (D3D9 render targets 0–39). One set per size, not
// one per host: a host per scene (72 UI scenes are loaded at startup) each
// holding its own full-screen chain cost gigabytes at a Retina window.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart'
    show Ktx2Format, readKtx2;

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

/// A texture file (straight from the slice: data content, no mips) shared
/// by every host, particle and text that draws it: one GPU copy per file
/// while anything holds it (in-flight loads are joined).
///
/// [shippedMips] > 0: the texture's shipped mip levels below the base
/// (`<stem>.mip<k>.png` beside it, from the slicer) make the chain, as many
/// as the GPU allocator takes for the size.
Future<gpu.Texture> sharedFileTexture(
  GameFile png, {
  int shippedMips = 0,
}) async {
  final key = shippedMips > 0 ? '$png|shipped' : '$png';
  if (_liveFiles[key]?.target case final t?) return t;
  final pending = _filesInFlight.putIfAbsent(
    key,
    () => _shippedChain(png, shippedMips),
  );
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
      final j = sliceTextureInfo(slice, stem);
      return j == null ? 0 : (j['mipFiles'] as num? ?? 0).toInt();
    });
final _mipFiles = <String, int>{};

/// [path]'s PNG and its [count] shipped mip PNGs uploaded level by level,
/// in a host-visible RGBA8 texture. A texture with a KTX2 file beside its
/// PNG uploads that file's levels instead: BC1 and BC3 as stored, under
/// their UNORM formats, for the GPU to decode as GameApp.exe's did (S1
/// samples its textures as stored, never through an sRGB decode; the S1
/// cook spec, "Open"), the other formats as RGBA8 texels
/// ([ktx2LevelRgba8]). The image codec reads a PNG
/// back through premultiplied alpha, which rounds the colour of every texel
/// whose alpha is under 255; the exe samples the stored texels.
Future<gpu.Texture> _shippedChain(GameFile png, int count) async {
  final base = png.baseName;
  final dot = base.lastIndexOf('.');
  final stem = dot < 0 ? base : base.substring(0, dot);
  final ktx2 = png.sibling('$stem.ktx2');
  if (ktx2 != null) {
    final k = readKtx2(await ktx2.bytesAsync());
    final n = math.min(
      math.min(count + 1, k.levels.length),
      gpu.Texture.fullMipCount(k.width, k.height),
    );
    final bc = switch (k.format) {
      Ktx2Format.bc1 || Ktx2Format.bc1Srgb => gpu.PixelFormat.bc1RGBAUNormInt,
      Ktx2Format.bc3 || Ktx2Format.bc3Srgb => gpu.PixelFormat.bc3RGBAUNormInt,
      _ => null,
    };
    if (bc != null) {
      final t = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        k.width,
        k.height,
        format: bc,
        enableRenderTargetUsage: false,
        mipLevelCount: n,
      );
      for (var l = 0; l < n; l++) {
        t.overwrite(ByteData.sublistView(k.levels[l]), mipLevel: l);
      }
      return t;
    }
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      k.width,
      k.height,
      mipLevelCount: n,
    );
    for (var l = 0; l < n; l++) {
      t.overwrite(ByteData.sublistView(ktx2LevelRgba8(k, l)), mipLevel: l);
    }
    return t;
  }
  Future<(int, int, Uint8List)> rgba(GameFile f) async {
    final codec = await ui.instantiateImageCodec(await f.bytesAsync());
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

  final first = await rgba(png);
  final (w, h, _) = first;
  final n = math.min(count + 1, gpu.Texture.fullMipCount(w, h));
  final levels = [
    first,
    for (var k = 1; k < n; k++)
      await rgba(
        png.sibling('$stem.mip$k.png') ??
            (throw PathNotFoundException(
              '${png.diskPath}: no $stem.mip$k.png',
              const OSError(),
            )),
      ),
  ];
  final t = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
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
