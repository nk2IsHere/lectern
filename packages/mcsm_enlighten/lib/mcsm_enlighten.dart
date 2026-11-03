/// Season 2's Enlighten real-time GI (formats/s2/enlighten.md) through
/// the package's Rust library: a scene's systems built from its `.enl`
/// file, lit each frame by the lights the exe gathers, solved into each
/// system's two-slice RGBM texture (irradiance, directional; range 8).
library;

import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/native.dart' as n;

/// One system's output size.
class EnlightenSystemInfo {
  const EnlightenSystemInfo(this.width, this.height, this.clusters);
  final int width;
  final int height;
  final int clusters;
}

/// A light as the input job takes it: a point light (position, inner
/// radius, radius, `EnvLight - Distance Falloff`), a spot (also direction
/// and full outer/inner cone angles in radians) or a directional one
/// (direction as stored, pointing away from the light; [shadowed] lights get
/// their per-cluster visibility from the precomputed data). Colours are
/// linear (intensity × Enlighten intensity × colour^2.2, w = 1).
class EnlightenLight {
  const EnlightenLight.point(
    this.position,
    this.colour, {
    this.innerRadius = 0,
    required this.radius,
    this.falloffExponent = 2,
  }) : kind = 1,
       shadowed = false,
       spotDirection = const [0, 0, 0],
       outerAngle = 0,
       innerAngle = 0;
  const EnlightenLight.spot(
    this.position,
    this.spotDirection,
    this.colour, {
    this.innerRadius = 0,
    required this.radius,
    required this.outerAngle,
    required this.innerAngle,
    this.falloffExponent = 2,
  }) : kind = 0,
       shadowed = false;
  const EnlightenLight.directional(
    this.position,
    this.colour, {
    this.shadowed = false,
  }) : kind = 2,
       innerRadius = 0,
       radius = 0,
       falloffExponent = 0,
       spotDirection = const [0, 0, 0],
       outerAngle = 0,
       innerAngle = 0;

  /// 0 spot, 1 point, 2 directional (the SDK's light types).
  final int kind;
  final List<double> position;
  final List<double> colour;
  final double innerRadius;
  final double radius;
  final double falloffExponent;
  final bool shadowed;
  final List<double> spotDirection;
  final double outerAngle;
  final double innerAngle;
}

/// A scene's Enlighten systems and their per-frame state.
class EnlightenScene {
  EnlightenScene._(this._p);

  final ffi.Pointer<ffi.Void> _p;

  /// Copies the solver's direction table out of Minecraft2.exe's bytes
  /// (the slicer stores it; it never goes into git).
  static Uint8List? dirTableFromExe(Uint8List exe) => using((a) {
    final e = a<ffi.Uint8>(exe.length)..asTypedList(exe.length).setAll(0, exe);
    final out = a<ffi.Uint8>(4096);
    return n.dirTableFromExe(e, exe.length, out)
        ? Uint8List.fromList(out.asTypedList(4096))
        : null;
  });

  /// Loads a scene from its `.enl` bytes and the direction table; null if
  /// the file doesn't load. [threads] worker threads run the jobs (1: the
  /// calling thread only); the output is the same bits either way.
  static EnlightenScene? load(
    Uint8List enl,
    Uint8List dirTable, {
    int threads = 1,
  }) => using((a) {
    final e = a<ffi.Uint8>(enl.length)..asTypedList(enl.length).setAll(0, enl);
    final d = a<ffi.Uint8>(4096)..asTypedList(4096).setAll(0, dirTable);
    final p = n.sceneNew(e, enl.length, d, threads);
    return p == ffi.nullptr ? null : EnlightenScene._(p);
  });

  int get systemCount => n.systemCount(_p);

  EnlightenSystemInfo system(int i) => using((a) {
    final o = a<ffi.Uint32>(3);
    n.systemInfo(_p, i, o);
    return EnlightenSystemInfo(o[0], o[1], o[2]);
  });

  void setLights(int system, List<EnlightenLight> lights) => using((a) {
    final p = a<n.NativeEnlLight>(lights.isEmpty ? 1 : lights.length);
    for (var i = 0; i < lights.length; i++) {
      final l = lights[i];
      final d = p[i];
      d.kind = l.kind;
      d.shadowed = l.shadowed ? 1 : 0;
      for (var k = 0; k < 3; k++) {
        d.posOrDir[k] = l.position[k];
      }
      for (var k = 0; k < 4; k++) {
        d.colour[k] = l.colour[k];
      }
      d.r0 = l.innerRadius;
      d.radius = l.radius;
      d.falloffExponent = l.falloffExponent;
      for (var k = 0; k < 3; k++) {
        d.spotDir[k] = l.spotDirection[k];
      }
      d.outer = l.outerAngle;
      d.inner = l.innerAngle;
    }
    n.setLights(_p, system, p, lights.length);
  });

  /// Runs one frame: every system's input lighting, then its solve and
  /// bounce.
  void frame() => n.frame(_p);

  /// System [i]'s output (irradiance slice, then directional slice; RGBA8),
  /// a view valid until the next [frame].
  Uint8List output(int i) {
    final s = system(i);
    return n.output(_p, i).asTypedList(2 * s.width * s.height * 4);
  }

  void dispose() => n.sceneFree(_p);
}
