import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../constant_block.dart';
import '../material_s2.dart';
import '../mesh_streams.dart';
import '../slice_materials.dart';
import '../texture_file.dart';

/// A batch's bounding sphere in its mesh's space: T3MeshBatch's stored
/// mBoundingSphere, which the exe culls a batch by; for slices whose mesh
/// streams predate it, the centre and half diagonal of the box around the
/// vertices its indices reach. [ORACLE2 ep201 Treasure Room Intro]
typedef S2Sphere = ({double x, double y, double z, double r});

/// A texture's sampler state, type and colour space as its `.d3dtx`
/// stores them (formats/telltale/visual/textures.md "sampler state").
typedef S2TextureInfo = ({
  int samplerState,
  int type,
  bool srgb,
  int width,
  int height,
});

/// What S2's mesh passes read of a slice besides its shaders: mesh streams
/// and batch bounds, materials with their property chains, and texture
/// sampler states. Loaded on first use and kept.
class S2SliceAssets {
  S2SliceAssets(this.dir);

  /// The slice directory (holding `meshes/`, `materials/`, `textures/`).
  final String dir;
  final _streams = <String, S2MeshStreams?>{};
  final _spheres = <String, List<S2Sphere>>{};
  final _props = <String, _Prop?>{};
  final _materials = <String, (S2Material, S2KeyValue)?>{};
  final _textures = <String, S2TextureInfo?>{};

  /// CPU time spent reading the slice so far (ms), for profiles: a frame's
  /// share shows the loads it waited for.
  double loadMs = 0;
  int _loading = 0;

  /// [load]'s result, its time counted once however loads nest.
  T _timed<T>(T Function() load) {
    if (_loading > 0) return load();
    _loading++;
    final sw = Stopwatch()..start();
    try {
      return load();
    } finally {
      _loading--;
      loadMs += sw.elapsedMicroseconds / 1000;
    }
  }

  /// Mesh [stem]'s stored streams (`meshes/<stem>.glb`), null when the slice
  /// lacks them: a slice cut before glbs carried them has a mesh's look but
  /// not its stored buffers, which its logic doesn't need.
  S2MeshStreams? streams(String stem) =>
      _streams.putIfAbsent(stem, () => _timed(() => _readStreams(stem)));

  S2MeshStreams? _readStreams(String stem) {
    final f = File('$dir/meshes/$stem.glb');
    if (!f.existsSync()) return null;
    try {
      return S2MeshStreams.parse(f.readAsBytesSync());
    } on FormatException {
      return null;
    }
  }

  /// Each batch's bounding sphere, in [S2MeshStreams.batches] order.
  List<S2Sphere> spheres(String stem, S2MeshStreams mesh) =>
      _spheres.putIfAbsent(stem, () {
        final pos = mesh.attribute('POSITION', 0)!;
        final (stride, bytes) = mesh.vertexBuffer(pos.buffer);
        final bd = ByteData.sublistView(bytes);
        final ib = [
          for (var k = 0; k < 2; k++)
            k < (mesh.header['indexBuffers'] as List).length
                ? Uint16List.sublistView(mesh.indexBuffer(k))
                : Uint16List(0),
        ];
        return [
          for (final b in mesh.batches)
            _stored(b.json['sphere']) ??
                _sphere(ib[b.shadow ? 1 : 0], b, bd, stride, pos.offset),
        ];
      });

  /// The mesh's bounding box (min x, y, z, max x, y, z) as T3MeshData stores
  /// it, else the box around all its vertices.
  List<double> box(String stem, S2MeshStreams mesh) =>
      _boxes.putIfAbsent(stem, () {
        if (mesh.header['boundingBox'] case final List b) {
          return [for (final x in b) (x as num).toDouble()];
        }
        final pos = mesh.attribute('POSITION', 0)!;
        final (stride, bytes) = mesh.vertexBuffer(pos.buffer);
        final bd = ByteData.sublistView(bytes);
        final out = [
          double.infinity,
          double.infinity,
          double.infinity,
          -double.infinity,
          -double.infinity,
          -double.infinity,
        ];
        for (var at = pos.offset; at + 12 <= bytes.length; at += stride) {
          for (var c = 0; c < 3; c++) {
            final v = bd.getFloat32(at + 4 * c, Endian.little);
            out[c] = math.min(out[c], v);
            out[3 + c] = math.max(out[3 + c], v);
          }
        }
        return out;
      });

  final _boxes = <String, List<double>>{};

  static S2Sphere? _stored(Object? s) => s is List && s.length == 4
      ? (
          x: (s[0] as num).toDouble(),
          y: (s[1] as num).toDouble(),
          z: (s[2] as num).toDouble(),
          r: (s[3] as num).toDouble(),
        )
      : null;

  static S2Sphere _sphere(
    Uint16List idx,
    S2MeshBatch b,
    ByteData bd,
    int stride,
    int offset,
  ) {
    final lo = [double.infinity, double.infinity, double.infinity];
    final hi = [-double.infinity, -double.infinity, -double.infinity];
    final end = math.min(b.startIndex + b.numIndices, idx.length);
    for (var i = b.startIndex; i < end; i++) {
      final at = idx[i] * stride + offset;
      for (var c = 0; c < 3; c++) {
        final v = bd.getFloat32(at + 4 * c, Endian.little);
        if (v < lo[c]) lo[c] = v;
        if (v > hi[c]) hi[c] = v;
      }
    }
    if (lo[0] > hi[0]) return (x: 0, y: 0, z: 0, r: 0);
    final dx = hi[0] - lo[0], dy = hi[1] - lo[1], dz = hi[2] - lo[2];
    return (
      x: (lo[0] + hi[0]) / 2,
      y: (lo[1] + hi[1]) / 2,
      z: (lo[2] + hi[2]) / 2,
      r: math.sqrt(dx * dx + dy * dy + dz * dz) / 2,
    );
  }

  /// The texture [stem]'s sampler state, type and size (sliceTextureInfo).
  S2TextureInfo? texture(String stem) => _textures.putIfAbsent(stem, () {
    final j = _timed(() => sliceTextureInfo(dir, stem));
    if (j == null) return null;
    return (
      samplerState: (j['samplerState'] as int?) ?? 0x11,
      type: (j['type'] as int?) ?? 0,
      srgb: j['colorSpace'] == 'srgb',
      width: (j['width'] as int?) ?? 0,
      height: (j['height'] as int?) ?? 0,
    );
  });

  /// Material [index] of [mesh] ([stem]): its compiled data, from the
  /// materials mirror by the mesh's material handle, and its property
  /// chain (the embedded material's own keys, then its parent props in
  /// order, depth first; formats/s2/materials.md "Where the values come
  /// from").
  (S2Material, S2KeyValue)? material(
    String stem,
    S2MeshStreams mesh,
    int index,
  ) => _materials.putIfAbsent(
    '$stem#$index',
    () => _timed(() => _material(stem, mesh, index)),
  );

  (S2Material, S2KeyValue)? _material(
    String stem,
    S2MeshStreams mesh,
    int index,
  ) {
    // Older slices padded a negative handle's signed hex with zeros in
    // front of its sign (`0-29ee…`).
    final raw = mesh.materialHandles[index];
    final handle = s2Hex64(raw.substring(math.max(0, raw.indexOf('-'))));
    final own = _ownMaterials[stem] ??= _sliceMaterials.of('$stem.d3dmesh');
    if (own.isEmpty) return _propMaterial(handle);
    for (final e in own) {
      if (s2Hex64(e['resource'] as String) != handle) continue;
      final name = e['name'] as String;
      // The mesh's own copy first, then the rigs' (a character's meshes'
      // live there): copies of one material are the same wherever they
      // are embedded [LOCAL ep201: none differ], and the slice-wide index
      // reads every mesh and rig.
      final m =
          _embeddedIn(stem)[name] ??
          _rigEmbedded[name] ??
          _embedded[name] ??
          const {};
      final props = ((m['properties'] as Map?) ?? const {})
          .cast<String, Object?>();
      final values = <String, Object?>{
        for (final MapEntry(:key, :value) in props.entries)
          _key(key): (value as Map)['value'],
      };
      final parents = [
        for (final p in (m['parents'] as List? ?? const [])) '$p',
      ];
      Object? chain(String key) {
        final k = _key(key);
        if (values.containsKey(k)) return values[k];
        for (final p in parents) {
          final v = _propValue(p, k);
          if (v != null) return v;
        }
        return null;
      }

      // The base materials' runtime names under the instance's own: the
      // disclaimer card's ui_fill reads its colour through
      // material_ui_base's name for it (black on the agent), where the
      // instance lists only its textures (formats/s2/materials.md
      // "Runtime properties"). [ORACLE2 ep201 new
      // game, the disclaimer card: eid 4426's BufferMaterialBase]
      final runtime = {
        for (final p in parents) ..._baseRuntime(p),
        ...(e['runtime'] as Map).cast<String, String>(),
      };
      return (S2Material.fromRecord({...e, 'runtime': runtime}), chain);
    }
    return null;
  }

  /// The runtime names of the material data prop [file] inherits (its
  /// `__T3MaterialData__`, found through its parents).
  Map<String, String> _baseRuntime(String file) {
    final data = _propValue(file, _key('__T3MaterialData__'));
    if (data is! Map) return const {};
    return {
      for (final r
          in (data['mRuntimeProperties'] as List? ?? const []).cast<Map>())
        s2Hex64((r['mName'] as Map)[r'$sym'] as String): s2Hex64(
          (r['mRuntimeName'] as Map)[r'$sym'] as String,
        ),
    };
  }

  /// A material a mesh names but does not embed (a character's): its
  /// handle names the material prop (`<character>_<material>.prop`, which a
  /// character's meshes share: body and arms draw with one clothes
  /// material), the prop's compiled material is the draw's, and its chain
  /// is the prop's own keys, then its parents. [LOCAL
  /// skM1_axel201_body.d3dmesh, skM1_axel201_skM1_axel201_clothes_M.prop]
  (S2Material, S2KeyValue)? _propMaterial(String handle) {
    for (final (prop, material) in _materialProps) {
      if (s2SymbolConcat('0' * 16, prop) != handle) continue;
      return (
        S2Material.fromRecord(material),
        (String key) => _propValue(prop, _key(key)),
      );
    }
    return null;
  }

  /// Every material prop's compiled material.
  late final List<(String, Map<String, Object?>)> _materialProps = [
    for (final name in _sliceMaterials.propFiles())
      if (name.endsWith('.prop'))
        for (final e in _sliceMaterials.of(name))
          if (e['key'] == '__T3MaterialData__') (name, e),
  ];

  late final _sliceMaterials = S2SliceMaterials(dir);

  /// Embedded material props (own keys, parents) by mMaterialName, from
  /// the mesh and rig GLBs (skinned meshes' materials live in the rigs).
  late final Map<String, Map> _embedded = () {
    final out = <String, Map>{};
    for (final sub in ['meshes', 'rigs']) {
      final d = Directory('$dir/$sub');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        if (!f.path.endsWith('.glb')) continue;
        _embeddedOf(f, out);
      }
    }
    return out;
  }();

  /// The rigs' embedded material props, by mMaterialName.
  late final Map<String, Map> _rigEmbedded = () {
    final out = <String, Map>{};
    final d = Directory('$dir/rigs');
    if (!d.existsSync()) return out;
    for (final f in d.listSync().whereType<File>()) {
      if (f.path.endsWith('.glb')) _embeddedOf(f, out);
    }
    return out;
  }();

  /// Mesh [stem]'s own embedded material props, by mMaterialName.
  Map<String, Map> _embeddedIn(String stem) => _ownEmbedded[stem] ??= () {
    final f = File('$dir/meshes/$stem.glb');
    return f.existsSync() ? _embeddedOf(f, {}) : const <String, Map>{};
  }();

  final _ownEmbedded = <String, Map<String, Map>>{};
  final _ownMaterials = <String, List<Map<String, Object?>>>{};

  /// Adds glb [f]'s embedded material props to [out] (the first of a name
  /// kept); its JSON chunk only: the binary is the mesh's streams.
  static Map<String, Map> _embeddedOf(File f, Map<String, Map> out) {
    final gltf = readGlbHead(f);
    for (final m in (gltf['materials'] as List? ?? const []).cast<Map>()) {
      final mat = (m['extras'] as Map?)?['material'] as Map?;
      final v = (mat?['properties'] as Map?)?['__T3MaterialData__'];
      if (v is! Map) continue;
      final name = ((v['value'] as Map)['mMaterialName'] as Map)[r'$sym'];
      out.putIfAbsent(s2Hex64(name as String), () => mat!);
    }
    return out;
  }

  static final _hexKey = RegExp(r'^[0-9a-f]{16}$');

  /// Key names as their 16 hex digits, memoised: the frame asks the same
  /// names of every material every frame.
  static final _keys = <String, String>{};
  static String _key(String k) =>
      _keys[k] ??= _hexKey.hasMatch(k) ? k : s2SymbolConcat('0' * 16, k);

  /// [key]'s value in prop [file]: its own keys first (the first entry of
  /// a key, as the file lists them), then its parents depth first.
  Object? _propValue(String file, String key) {
    final p = _props.putIfAbsent(file, () => _timed(() => _readProp(file)));
    if (p == null) return null;
    if (p.own.containsKey(key)) return p.own[key];
    for (final par in p.parents) {
      final v = _propValue(par, key);
      if (v != null) return v;
    }
    return null;
  }

  _Prop? _readProp(String file) {
    final f = File('$dir/json/prop/$file.json');
    if (!f.existsSync()) return null;
    final root =
        (jsonDecode(f.readAsStringSync()) as Map)['root']
            as Map<String, Object?>;
    final own = <String, Object?>{};
    for (final e in (root['props'] as List).cast<Map>()) {
      own.putIfAbsent(
        s2Hex64((e['key'] as Map)[r'$sym'] as String),
        () => e['value'],
      );
    }
    return _Prop(own, [
      for (final par in (root['parents'] as List? ?? const []).cast<Map>())
        par['file'] as String,
    ]);
  }
}

/// A prop file's own keys (hex) and its parents' files, indexed once.
class _Prop {
  _Prop(this.own, this.parents);
  final Map<String, Object?> own;
  final List<String> parents;
}
