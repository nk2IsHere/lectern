/// Season 2's Enlighten real-time GI (formats/s2/enlighten.md) through
/// the package's Rust library: a scene's systems opened from a slice's
/// `enlighten/<scene>/` directory, lit each frame by the lights the exe
/// gathers, solved off the calling thread into each system's two-slice RGBM
/// texture (irradiance, directional; range 8).
library;

import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'src/native.dart' as n;

/// One system: the name Symbol meshes give in their `Render Scene
/// Enlighten Data`, its output size and cluster count.
class EnlightenSystemInfo {
  const EnlightenSystemInfo(this.name, this.width, this.height, this.clusters);
  final int name;
  final int width;
  final int height;
  final int clusters;
}

/// A scene's Enlighten systems and their per-frame state. Each frame:
/// [clearLights], the `add…` calls, [commitLights], then [begin], which
/// returns at once while the jobs run on the library's threads; [wait]
/// before reading [output] or handing over the next inputs. Nothing here
/// allocates per frame.
class EnlightenScene {
  EnlightenScene._(this._p, this.systems) {
    _grow(16);
    _views = [
      for (var i = 0; i < systems.length; i++)
        [
          for (var b = 0; b < 2; b++)
            n
                .output(_p, i, b)
                .asTypedList(2 * systems[i].width * systems[i].height * 4),
        ],
    ];
  }

  final ffi.Pointer<ffi.Void> _p;
  final List<EnlightenSystemInfo> systems;
  late List<List<Uint8List>> _views;
  ffi.Pointer<ffi.Uint32> _lights = ffi.nullptr;
  final ffi.Pointer<ffi.Float> _value = malloc<ffi.Float>(4);
  ffi.Pointer<ffi.Uint8> _dust = malloc<ffi.Uint8>(4);
  int _dustCap = 4;
  late final Float32List _valueView = _value.asTypedList(4);
  late Uint32List _u32;
  late Float32List _f32;
  int _cap = 0;
  int _count = 0;
  int _frames = 0;
  bool _disposed = false;

  /// Opens a scene's Enlighten data in a slice from its [manifest]
  /// (`<slice>/enlighten/<scene stem>/manifest.json`) and the files it
  /// lists beside it, with [threads] workers for the jobs (2 or more keep a
  /// big scene's update within its 4 ms budget). Null if it doesn't load.
  static EnlightenScene? open(GameFile manifest, {int threads = 2}) {
    final List<EnlightenSystemInfo> systems;
    final files = <String, Uint8List>{};
    GameFile? mesh;
    try {
      final bytes = manifest.bytes();
      files['manifest.json'] = bytes;
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      systems = [
        for (final s in (m['systems'] as List).cast<Map<String, Object?>>())
          EnlightenSystemInfo(
            _hex64(s['name'] as String),
            s['width'] as int,
            s['height'] as int,
            s['clusters'] as int,
          ),
      ];
      for (final rel in _listed(m)) {
        final f = manifest.sibling(rel);
        if (f != null) files[rel] = f.bytes();
      }
      if ((m['probeMesh'] as Map?)?['file'] case final String f) {
        mesh = manifest.sibling(f);
      }
    } on Object {
      return null;
    }
    final p = using((a) {
      final names = utf8.encode(files.keys.map((k) => '$k\x00').join());
      final c = a<ffi.Uint8>(names.length)
        ..asTypedList(names.length).setAll(0, names);
      final data = a<ffi.Pointer<ffi.Uint8>>(files.length);
      final lengths = a<ffi.Size>(files.length);
      var i = 0;
      for (final b in files.values) {
        final d = a<ffi.Uint8>(b.isEmpty ? 1 : b.length)
          ..asTypedList(b.length).setAll(0, b);
        data[i] = d;
        lengths[i++] = b.length;
      }
      return n.openFiles(c, names.length, data, lengths, files.length, threads);
    });
    if (p == ffi.nullptr) return null;
    if (n.systemCount(p) != systems.length) {
      n.free(p);
      return null;
    }
    return EnlightenScene._(p, systems).._probeMesh = mesh;
  }

  /// The paths of the files [manifest] lists, as it gives them.
  static Iterable<String> _listed(Map<String, Object?> manifest) sync* {
    for (final s in (manifest['systems'] as List).cast<Map>()) {
      for (final k in const ['core', 'iw', 'caw', 'vis']) {
        if ((s['files'] as Map?)?[k] case final String f) yield f;
      }
    }
    for (final p in (manifest['probeSets'] as List? ?? const []).cast<Map>()) {
      if (p['file'] case final String f) yield f;
    }
    final basis = manifest['basis'] as Map?;
    if (basis?['solve'] case final String f) yield f;
    if (basis?['probe'] case final String f) yield f;
  }

  static int _hex64(String h) =>
      (int.parse(h.substring(0, 8), radix: 16) << 32) |
      int.parse(h.substring(8), radix: 16);

  void _grow(int cap) {
    final p = malloc<ffi.Uint32>(cap * n.lightWords);
    final u = p.asTypedList(cap * n.lightWords)
      ..fillRange(0, cap * n.lightWords, 0);
    if (_lights != ffi.nullptr) {
      u.setAll(0, _u32);
      malloc.free(_lights);
    }
    _lights = p;
    _u32 = u;
    _f32 = p.cast<ffi.Float>().asTypedList(cap * n.lightWords);
    _cap = cap;
  }

  int _slot(int kind) {
    if (_count == _cap) _grow(_cap * 2);
    final o = _count++ * n.lightWords;
    _u32.fillRange(o, o + n.lightWords, 0);
    _u32[o] = kind;
    return o;
  }

  void clearLights() => _count = 0;

  /// A point light (SDK type 1): position, linear colour (intensity ×
  /// Enlighten intensity × colour^2.2), radius and `EnvLight - Distance
  /// Falloff`.
  void addPoint(
    double x,
    double y,
    double z,
    double r,
    double g,
    double b, {
    double innerRadius = 0,
    required double radius,
    double falloff = 2,
  }) {
    final o = _slot(1);
    _put(o, x, y, z, r, g, b, innerRadius, radius, falloff);
  }

  /// A spot (SDK type 0): also its direction and full outer and inner cone
  /// angles in radians.
  void addSpot(
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double r,
    double g,
    double b, {
    double innerRadius = 0,
    required double radius,
    required double outerAngle,
    required double innerAngle,
    double falloff = 2,
  }) {
    final o = _slot(0);
    _put(o, x, y, z, r, g, b, innerRadius, radius, falloff);
    _f32[o + 12] = dx;
    _f32[o + 13] = dy;
    _f32[o + 14] = dz;
    _f32[o + 15] = outerAngle;
    _f32[o + 16] = innerAngle;
  }

  /// A directional light (SDK type 2): the direction pointing away from the
  /// light; a [shadowed] one gets its per-cluster visibility from the
  /// precomputed data.
  void addDirectional(
    double dx,
    double dy,
    double dz,
    double r,
    double g,
    double b, {
    bool shadowed = false,
  }) {
    final o = _slot(2);
    _u32[o + 1] = shadowed ? 1 : 0;
    _put(o, dx, dy, dz, r, g, b, 0, 0, 0);
  }

  void _put(
    int o,
    double x,
    double y,
    double z,
    double r,
    double g,
    double b,
    double r0,
    double radius,
    double falloff,
  ) {
    _f32[o + 2] = x;
    _f32[o + 3] = y;
    _f32[o + 4] = z;
    _f32[o + 5] = r;
    _f32[o + 6] = g;
    _f32[o + 7] = b;
    _f32[o + 8] = 1;
    _f32[o + 9] = r0;
    _f32[o + 10] = radius;
    _f32[o + 11] = falloff;
  }

  int get lightCount => _count;

  /// A copy of the added lights as the library takes them (`EnlLight`, 17
  /// words each), for comparison with the exe's light structs.
  Uint32List lightWords() =>
      Uint32List.fromList(_u32.sublist(0, _count * n.lightWords));

  /// Hands the added lights to the next frames (waits for a running frame).
  void commitLights() => n.setLights(_p, _lights, _count);

  /// System [i]'s input points as the GPU duster pass reads them
  /// (formats/s2/enlighten.md "Visibility"): 8 floats per point, position
  /// (w 1) then normal (w 0), in the order of the visibility bits; a copy
  /// to upload once.
  Float32List dusterPoints(int i) => using((a) {
    final c = a<ffi.Uint32>();
    final p = n.dusterPoints(_p, i, c);
    if (p == ffi.nullptr) return Float32List(0);
    return Float32List.fromList(p.asTypedList(8 * c.value));
  });

  /// Hands over the duster visibility of committed light [light] in system
  /// [system] (formats/s2/enlighten.md "Visibility"): the GPU pass's
  /// read-back words, one bit per input point, 4 · ceil(points / 32) bytes.
  /// It lights the next frames until replaced or the light list changes;
  /// without it a shadowed point or spot light is fully visible. False when
  /// out of range or the wrong size.
  bool setDust(int light, int system, Uint8List words) {
    if (words.length > _dustCap) {
      malloc.free(_dust);
      _dustCap = words.length;
      _dust = malloc<ffi.Uint8>(_dustCap);
    }
    _dust.asTypedList(words.length).setAll(0, words);
    return n.setDust(_p, light, system, _dust, words.length);
  }

  /// Queues a material change for the next frame (formats/s2/enlighten.md
  /// "Materials"): [kind] 0 albedo, 1 emissive (colour × intensity, w = 1),
  /// 2 transparency (in [r]); [instance] the mesh agent's name Symbol,
  /// [material] the mesh material's resource Symbol. Every system applies
  /// it; one that doesn't name the pair ignores it.
  void queueMaterial(
    int kind,
    int instance,
    int material,
    double r, [
    double g = 0,
    double b = 0,
    double w = 0,
  ]) {
    _valueView
      ..[0] = r
      ..[1] = g
      ..[2] = b
      ..[3] = w;
    n.queueMaterial(_p, kind, instance, material, _value);
  }

  /// System [i]'s material buffer [which] after the last frame (0 albedo
  /// RGBA8, 1 emissive 4 × f16, 2 transparency u8, per cluster), copied.
  Uint8List materialBuffer(int i, int which) {
    wait();
    final c = systems[i].clusters;
    final len = c * const [4, 8, 1][which];
    return Uint8List.fromList(n.materialBuffer(_p, i, which).asTypedList(len));
  }

  /// Probe set [i]'s L1 SH of the last frame [wait] saw (12 floats per
  /// probe: R, G, B × 4 coefficients), copied; empty if out of range.
  Float32List probeOutput(int i) => using((a) {
    wait();
    final c = a<ffi.Uint32>();
    final p = n.probeOutput(_p, i, c);
    if (p == ffi.nullptr) return Float32List(0);
    return Float32List.fromList(p.asTypedList(12 * c.value));
  });

  /// Whether the scene has a probe set (and so probe-lit meshes take
  /// Enlighten's probes).
  late final bool hasProbes = _hasProbes();

  // alloc-cold: once per scene
  bool _hasProbes() =>
      using((a) => n.probeOutput(_p, 0, a<ffi.Uint32>()) != ffi.nullptr);

  /// Locates a probe-lit mesh's sample point (in the probe mesh's frame)
  /// from [lookup]'s last tetrahedron, as the exe's draw does
  /// (formats/s2/enlighten.md "Probe consumers"); true when the lookup
  /// changed. False when the scene has no probe mesh.
  bool probeLocate(EnlightenProbeLookup lookup, double x, double y, double z) {
    wait();
    if (_probeMesh != null) _readProbeMesh();
    lookup._point
      ..[0] = x
      ..[1] = y
      ..[2] = z;
    return n.probeLocate(_p, lookup._p, lookup._pointP);
  }

  /// The scene's probe mesh file until its first lookup reads it. A scene
  /// that the game opens and never shows does not read it.
  GameFile? _probeMesh;

  // alloc-cold: a scene's first probe lookup.
  void _readProbeMesh() {
    final f = _probeMesh!;
    _probeMesh = null;
    final Uint8List b;
    try {
      b = f.bytes();
    } on Object {
      return;
    }
    using((a) {
      final d = a<ffi.Uint8>(b.isEmpty ? 1 : b.length)
        ..asTypedList(b.length).setAll(0, b);
      n.probeMesh(_p, d, b.length);
    });
  }

  /// Probe set [i]'s SH for [lookup] from the last frame's probes (12
  /// floats: R, G, B × 4 L1 coefficients), into [lookup.sh].
  Float32List probeSH(int i, EnlightenProbeLookup lookup) {
    wait();
    n.probeSh(_p, i, lookup._p, lookup._shP);
    return lookup.sh;
  }

  /// Starts a frame on the library's threads and returns.
  void begin() => n.begin(_p);

  /// Waits for the frame begun last; returns the number of frames run.
  int wait() => _frames = n.wait(_p);

  /// Frames run, as of the last [wait].
  int get frames => _frames;

  /// The last frame's wall time on the library's driver thread (µs): the
  /// whole update of every system, the budget's measure.
  double get lastFrameMicros => n.lastFrameNs(_p) / 1000;

  /// System [i]'s output of the last frame [wait] saw (irradiance slice,
  /// then directional slice; RGBA8, width × height each): a view of the
  /// library's buffer, valid until the frame after the next begins.
  Uint8List output(int i) => _views[i][(_frames - 1) & 1];

  /// Whether system [i]'s [output] holds the same bytes as the output of the
  /// frame before it.
  bool outputSame(int i) => n.outputSame(_p, i);

  /// The state a snapshot keeps (formats/s2/enlighten.md "The per-frame
  /// maths"): each system's bounce, input lighting and last output.
  Uint8List saveState() {
    final len = n.stateSave(_p, ffi.nullptr, 0);
    return using((a) {
      final b = a<ffi.Uint8>(len);
      n.stateSave(_p, b, len);
      return Uint8List.fromList(b.asTypedList(len));
    });
  }

  /// Restores [saveState]'s bytes; false when they don't fit this scene.
  bool loadState(Uint8List s) => using((a) {
    final b = a<ffi.Uint8>(s.length)..asTypedList(s.length).setAll(0, s);
    final ok = n.stateLoad(_p, b, s.length);
    if (ok) wait();
    return ok;
  });

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    n.free(_p);
    malloc.free(_lights);
    malloc.free(_value);
    malloc.free(_dust);
  }
}

/// A probe-lit mesh's probe lookup (the library's ProbeLookup: tetrahedron,
/// four weights, four corner probes, count), kept by its owner from frame
/// to frame, with room for a sample point and an SH result.
class EnlightenProbeLookup {
  EnlightenProbeLookup() {
    reset();
  }

  final ffi.Pointer<ffi.Uint8> _p = malloc<ffi.Uint8>(_size);
  final ffi.Pointer<ffi.Float> _pointP = malloc<ffi.Float>(3);
  final ffi.Pointer<ffi.Float> _shP = malloc<ffi.Float>(12);
  late final Float32List _point = _pointP.asTypedList(3);

  /// The last [EnlightenScene.probeSH] result.
  late final Float32List sh = _shP.asTypedList(12);

  static const _size = 40;

  /// The lookup's bytes, one view kept (a probe-lit draw reads them each
  /// frame).
  late final ByteData _bytes = _p
      .asTypedList(_size)
      .buffer
      .asByteData(_p.asTypedList(_size).offsetInBytes, _size);

  /// Before the mesh's first draw: no tetrahedron.
  void reset() {
    final b = _bytes;
    b.setInt32(0, -1, Endian.little);
    for (var i = 0; i < 4; i++) {
      b.setFloat32(4 + 4 * i, 0, Endian.little);
      b.setUint32(20 + 4 * i, 0xffffffff, Endian.little);
    }
    b.setUint32(36, 0, Endian.little);
  }

  int get tetrahedron => _bytes.getInt32(0, Endian.little);
  double weight(int k) => _bytes.getFloat32(4 + 4 * k, Endian.little);
  int corner(int k) => _bytes.getUint32(20 + 4 * k, Endian.little);
  int get count => _bytes.getUint32(36, Endian.little);

  /// The lookup's bytes, for snapshots.
  Uint8List get state => Uint8List.fromList(_p.asTypedList(_size));
  set state(Uint8List b) => _p.asTypedList(_size).setAll(0, b);

  void dispose() {
    malloc
      ..free(_p)
      ..free(_pointP)
      ..free(_shP);
  }
}
