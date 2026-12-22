import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../constant_block.dart';
import '../materials/library_form.dart';
import '../materials/look_material.dart';
import '../materials/mesh_streams.dart';
import '../materials/preshader.dart';
import '../materials/slice_materials.dart';
import '../materials/t3_material.dart';
import '../overlay_source.dart';
import '../shader_index.dart';
import '../texture_file.dart';
import '../texture_range.dart';
import 'prop_file.dart';

/// A batch's bounding sphere in its mesh's space: T3MeshBatch's stored
/// mBoundingSphere, which the exe culls a batch by; for slices whose mesh
/// streams predate it, the centre and half diagonal of the box around the
/// vertices its indices reach. [ORACLE2 ep201 Treasure Room Intro]
typedef BoundingSphere = ({double x, double y, double z, double r});

/// A texture's sampler state, type and colour space as its `.d3dtx`
/// stores them (formats/telltale/visual/textures.md "sampler state").
typedef TextureInfo = ({
  int samplerState,
  int type,
  bool srgb,
  int width,
  int height,
});

/// What S2's mesh passes read of a slice besides its shaders: mesh streams
/// and batch bounds, materials with their property chains, and texture
/// sampler states. Loaded on first use and kept.
class SliceAssets {
  SliceAssets(this.dir, {this.propRoot});

  /// The slice directory (holding `meshes/`, `materials/`, `textures/`).
  final String dir;

  /// The root of a prop's record (`json/prop/<file>.json`) for a slice that
  /// is being written and cannot read its records yet, or null to read the
  /// slice's.
  final Map<String, Object?>? Function(String file)? propRoot;

  /// The last mesh glb head read, by stem: a mesh's streams, its material
  /// records and its embedded material props are read one after another,
  /// from the one head.
  (String, Map<String, Object?>)? _lastHead;

  /// Heads read elsewhere (a scene preload's, on worker isolates), by
  /// stem, until a read of the mesh takes them ([seedHead]).
  final _seeded = <String, Map<String, Object?>>{};

  /// Gives mesh [stem]'s glb head JSON (all of it, or its streams mesh's
  /// `materials` and its `materials`, which is what [materialHandles] and
  /// the material reads need) read elsewhere, unless its handles are read
  /// already.
  void seedHead(String stem, Map<String, Object?> json) {
    if (!_handles.containsKey(stem)) _seeded[stem] = json;
  }

  /// Whether mesh [stem]'s material handles are read or its head given.
  bool hasHead(String stem) =>
      _handles.containsKey(stem) || _seeded.containsKey(stem);

  /// Mesh [stem]'s glb head JSON, [_lastHead]'s when it is [stem]'s.
  Map<String, Object?> _headJson(String stem, GameFile f) {
    if (_seeded.remove(stem) case final json?) {
      _lastHead = (stem, json);
      return json;
    }
    if (_lastHead case (final s, final json) when s == stem) return json;
    final json = readGlbHead(f);
    _lastHead = (stem, json);
    return json;
  }

  final _streams = <String, MeshStreams?>{};
  final _spheres = <String, List<BoundingSphere>>{};
  final _props = <String, PropFile?>{};
  final _materials = <String, SliceMaterial?>{};
  final _textures = <String, TextureInfo?>{};

  // alloc-cold: a diagnostics line now and then.
  /// Its caches' sizes, for the player's memory census (MCSM_MEM_LOG).
  String get census {
    var bytes = 0;
    for (final s in _streams.values) {
      bytes += s?.heldBytes ?? 0;
    }
    return 'streams ${_streams.length} (${bytes >> 20} MB held), spheres '
        '${_spheres.length}, props ${_props.length}, materials '
        '${_materials.length}, textures ${_textures.length}, boxes '
        '${_boxes.length}, unions ${_unions.length}, handles '
        '${_handles.length}, seeded ${_seeded.length}, ahead '
        '${_aheadHeads.length}, embedded '
        '${_ownEmbedded.length}';
  }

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
  MeshStreams? streams(String stem) {
    // A lookup first: putIfAbsent's closure captured [stem], a context and
    // a closure per call, hits included (perf: per mesh a frame).
    final had = _streams[stem];
    if (had != null || _streams.containsKey(stem)) return had;
    return _streams[stem] = _newStreams(stem);
  }

  MeshStreams? _newStreams(String stem) => _timed(() => _readStreams(stem));

  // alloc-cold: a mesh's first read.
  MeshStreams? _readStreams(String stem) {
    final f = sliceGameFile(dir, 'meshes/$stem.glb');
    if (f == null) return null;
    try {
      // The head alone: a scene's first frame and its warm-up's listing
      // read every mesh's batches and materials, and only skinned meshes'
      // and bounds-less batches' vertices.
      // Read ahead ([readAhead]), else here.
      final head = _aheadHeads.remove(stem) ?? _glbHead(f);
      if (head == null) return null;
      final json = readGlbJson(head);
      _lastHead = (stem, json);
      // The whole glb is read into native memory, freed with its list.
      return MeshStreams.parse(head, json: json, rest: () => _timed(f.view));
    } on FormatException {
      return null;
    }
  }

  /// A glb's first chunk (its header and JSON, without the binary); null
  /// for a file too short to hold one.
  static Uint8List? _glbHead(GameFile f) {
    if (f.length < 20) return null;
    final top = f.range(0, 20);
    final n = ByteData.sublistView(top).getUint32(12, Endian.little);
    return f.range(0, 20 + n);
  }

  /// Mesh heads read ahead ([readAhead]) until a read of the mesh takes
  /// them, by stem; the stems asked for and not landed yet.
  // alloc: once per builder's assets, as the three collections
  final _aheadHeads = <String, Uint8List>{};
  // alloc: once per builder's assets
  final _aheadAsked = <String>{};
  // alloc: once per builder's assets
  final _aheadQueue = <String>[];
  int _aheadReads = 0;

  /// The reads ahead at once.
  static const _aheadMaxReads = 8;

  /// Mesh heads (`meshes/<stem>.glb`'s first chunk) of [stems] not read
  /// yet, read off this isolate (dart:io's own threads), so a listing's
  /// file reads overlap instead of waiting one after the other (a cold
  /// disk's reads were most of the menu's key art listing: 2,963 meshes).
  /// The caller asks a window ahead of where it reads (SceneWarm), so the
  /// heads held at once stay few; their JSON is decoded where they are
  /// taken (decoded on workers, the shared heap's collections stopped this
  /// isolate as often as the decodes saved it).
  void readAhead(Iterable<String> stems) {
    for (final stem in stems) {
      if (_streams.containsKey(stem) ||
          _aheadHeads.containsKey(stem) ||
          !_aheadAsked.add(stem)) {
        continue;
      }
      _aheadQueue.add(stem);
    }
    while (_aheadReads < _aheadMaxReads && _aheadQueue.isNotEmpty) {
      final stem = _aheadQueue.removeAt(0);
      if (!_aheadAsked.contains(stem)) continue;
      _aheadReads++;
      _readHead(sliceGameFile(dir, 'meshes/$stem.glb'))
          .then(
            (head) {
              // Asked for still and not read since: a read meanwhile read
              // it itself, and a forget let it go.
              if (_aheadAsked.remove(stem) &&
                  !_streams.containsKey(stem) &&
                  head != null) {
                _aheadHeads[stem] = head;
              }
            },
            onError: (Object _) {
              _aheadAsked.remove(stem);
            },
          )
          .whenComplete(() {
            _aheadReads--;
            readAhead(const []);
          });
    }
  }

  /// A glb's first chunk read asynchronously; null for a missing or short
  /// file.
  static Future<Uint8List?> _readHead(GameFile? file) async {
    if (file == null) return null;
    if (file.packed) {
      if (file.length < 20) return null;
      final top = await file.rangeAsync(0, 20);
      final n = ByteData.sublistView(top).getUint32(12, Endian.little);
      return file.rangeAsync(0, 20 + n);
    }
    final f = File(file.path);
    if (!await f.exists()) return null;
    final r = await f.open();
    try {
      final top = await r.read(20);
      if (top.length < 20) return null;
      final n = ByteData.sublistView(top).getUint32(12, Endian.little);
      final rest = await r.read(n);
      return Uint8List(20 + n)
        ..setRange(0, 20, top)
        ..setRange(20, 20 + rest.length, rest);
    } finally {
      await r.close();
    }
  }

  /// Reads mesh [stem]'s streams and its materials, as a draw of it reads
  /// them (a scene's warm-up reads ahead a mesh at a time).
  void read(String stem) {
    final mesh = streams(stem);
    if (mesh == null) return;
    for (var i = 0; i < mesh.materialHandles.length; i++) {
      material(stem, mesh, i);
    }
  }

  /// Each batch's bounding sphere, in [MeshStreams.batches] order.
  List<BoundingSphere> spheres(String stem, MeshStreams mesh) =>
      _spheres.putIfAbsent(stem, () {
        // Late: a stored sphere needs no vertices, and reading them would
        // keep the whole glb on this isolate for every mesh a listing or a
        // frame drew.
        final pos = mesh.attribute('POSITION', 0)!;
        late final vb = mesh.vertexBuffer(pos.buffer);
        late final bd = ByteData.sublistView(vb.$2);
        late final ib = [
          for (var k = 0; k < 2; k++)
            k < (mesh.header['indexBuffers'] as List).length
                ? Uint16List.sublistView(mesh.indexBuffer(k))
                : Uint16List(0),
        ];
        return [
          for (final b in mesh.batches)
            _stored(b.json['sphere']) ??
                _sphere(ib[b.shadow ? 1 : 0], b, bd, vb.$1, pos.offset),
        ];
      });

  /// The mesh's bounding box (min x, y, z, max x, y, z) as T3MeshData stores
  /// it, else the box around all its vertices.
  List<double> box(String stem, MeshStreams mesh) =>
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

  /// The box around every mesh of a mesh list (null when one of them has no
  /// streams): an agent's render object holds its `D3D Mesh List` together
  /// and keeps this union, fixed, as the box the camera's view tests.
  /// [ORACLE2 ep201 recap, cs_Enter_16 48.9 s: viewbox.gdb, BeaconPerson10's
  /// eleven meshes' union is its render object's box]
  List<double>? unionBox(List<String> stems) =>
      _unions.putIfAbsent(stems.join('\n'), () {
        final out = [
          double.infinity,
          double.infinity,
          double.infinity,
          -double.infinity,
          -double.infinity,
          -double.infinity,
        ];
        for (final stem in stems) {
          final mesh = streams(stem);
          if (mesh == null) return null;
          final b = box(stem, mesh);
          for (var c = 0; c < 3; c++) {
            out[c] = math.min(out[c], b[c]);
            out[3 + c] = math.max(out[3 + c], b[3 + c]);
          }
        }
        return out;
      });

  final _unions = <String, List<double>?>{};

  static BoundingSphere? _stored(Object? s) => s is List && s.length == 4
      ? (
          x: (s[0] as num).toDouble(),
          y: (s[1] as num).toDouble(),
          z: (s[2] as num).toDouble(),
          r: (s[3] as num).toDouble(),
        )
      : null;

  static BoundingSphere _sphere(
    Uint16List idx,
    MeshBatch b,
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
  TextureInfo? texture(String stem) => _textures.putIfAbsent(stem, () {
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

  /// The brightness of the texels of the texture [stem], or null for one that
  /// is no plain texture of a block. Its file is small and read once.
  BrightnessRange? brightness(String stem) =>
      _brightness.containsKey(stem) ? _brightness[stem] : _readRange(stem);
  // alloc: once per slice
  final _brightness = <String, BrightnessRange?>{};

  // alloc-cold: once per texture of a block.
  BrightnessRange? _readRange(String stem) {
    final info = texture(stem);
    final plain =
        info != null &&
        info.width <= largestRange &&
        info.height <= largestRange;
    return _brightness[stem] = !plain
        ? null
        : _timed(() {
            final f = sliceGameFile(dir, 'textures/$stem.ktx2');
            return f == null ? null : brightnessRange(f.bytes());
          });
  }

  /// The values function of a material's description, `values` as
  /// `<uri>#<function>`, read from the slice once per file. Null for a slice
  /// without the file.
  // alloc-cold: once per file.
  ValuesProgram? valuesProgram(String values) {
    final file = values.split('#').first;
    return _values.putIfAbsent(file, () {
      final f = sliceGameFile(dir, file);
      return f == null ? null : ValuesProgram.parse(f.readAsString());
    });
  }

  // alloc: once per slice
  final _values = <String, ValuesProgram?>{};

  /// The interface of a program of the slice's cooked programs, such as a
  /// library form's `MeshLibrary/<name>.vert`, or null.
  ShaderRecord? cookedRecord(String id) => _cooked?.shaders[id];

  // alloc-cold: once per slice.
  late final ShaderIndex? _cooked = switch (slicePulledSource(dir)) {
    final c? => ShaderIndex.loadFrom(c),
    null => null,
  };

  /// The episode's library index, `shaders/library.json` of its cooked
  /// cache, or null for a slice without one. Throws [StateError] for an
  /// index without the entries' layouts.
  late final LibraryIndex? library = _readLibrary();

  // alloc-cold: once per slice.
  LibraryIndex? _readLibrary() {
    const file = 'shaders/library.json';
    final cooked = slicePulledSource(dir);
    if (cooked == null || !cooked.exists(file)) return null;
    final text = utf8.decode(cooked.read(file));
    if (!text.contains('"entries": {')) {
      throw StateError(
        '${cooked.label}/$file has no entries\' layouts: cook the slice '
        'again with mcsm cook --programs',
      );
    }
    return LibraryIndex.parse(text);
  }

  /// Material [index] of [mesh] ([stem]): its compiled data, from the
  /// materials mirror by the mesh's material handle, and its property
  /// chain (the embedded material's own keys, then its parent props in
  /// order, depth first; formats/s2/materials.md "Where the values come
  /// from").
  SliceMaterial? material(String stem, MeshStreams mesh, int index) =>
      materialOf(stem, mesh.materialHandles, index);

  /// [material] by the mesh's material [handles] (MeshStreams'
  /// materialHandles, or [materialHandles]).
  SliceMaterial? materialOf(String stem, List<String> handles, int index) {
    final key = '$stem#$index';
    final had = _materials[key];
    if (had != null || _materials.containsKey(key)) return had;
    return _newMaterial(stem, handles, index, key);
  }

  // alloc-cold: a mesh material's first read.
  SliceMaterial? _newMaterial(
    String stem,
    List<String> handles,
    int index,
    String key,
  ) {
    final m = _materials[key] = _timed(() => _material(stem, handles[index]));
    // Every material of the mesh read: its head's material records and
    // embedded props are needed no more (a material asked for again after
    // a [forgetMaterials] reads them again).
    for (var k = 0; k < handles.length; k++) {
      if (!_materials.containsKey('$stem#$k')) return m;
    }
    _ownMaterials.remove(stem);
    _ownEmbedded.remove(stem);
    return m;
  }

  /// Mesh [stem]'s material handles (MeshStreams.materialHandles) from
  /// its glb's head without the streams' header, which the game's
  /// material runtime does not need; null when the slice lacks the mesh.
  List<String>? materialHandles(String stem) => _handles.containsKey(stem)
      ? _handles[stem]
      : _handles[stem] = () {
          final f = sliceGameFile(dir, 'meshes/$stem.glb');
          if (f == null) return null;
          final json = _timed(() => _headJson(stem, f));
          for (final m in (json['meshes'] as List? ?? const []).cast<Map>()) {
            if (!(m['name'] as String? ?? '').endsWith(' streams')) continue;
            return [
              for (final x
                  in ((m['extras'] as Map)['materials'] as List).cast<Map>())
                x['handle'] as String,
            ];
          }
          return null;
        }();

  final _handles = <String, List<String>?>{};

  // alloc-cold: once per scene close or prediction given back.
  /// Lets go of what was read for meshes [stems] (their streams' header,
  /// bounds, material handles and materials): meshes only a closed scene's
  /// agents drew, or only a predicted scene's that was given back. A later
  /// read reads them again, the same. How many meshes were held.
  int forgetMeshes(Set<String> stems) {
    if (stems.isEmpty) return 0;
    var n = 0;
    for (final stem in stems) {
      final had = _streams.containsKey(stem) || _handles.containsKey(stem);
      if (had) n++;
      _streams.remove(stem);
      _spheres.remove(stem);
      _boxes.remove(stem);
      _handles.remove(stem);
      _seeded.remove(stem);
      _aheadHeads.remove(stem);
      _aheadAsked.remove(stem);
      _ownMaterials.remove(stem);
      _ownEmbedded.remove(stem);
      if (_lastHead?.$1 == stem) _lastHead = null;
    }
    _materials.removeWhere((key, _) {
      final i = key.lastIndexOf('#');
      return i > 0 && stems.contains(key.substring(0, i));
    });
    _unions.removeWhere((key, _) => key.split('\n').any(stems.contains));
    return n;
  }

  // alloc-cold: once per mesh, when the game's material runtime took it.
  /// Lets go of mesh [stem]'s [count] materials as read (the compiled
  /// materials, their chains, the head's material records and embedded
  /// props), for a reader that took what it needs (the game's material
  /// runtime); a later read reads them again, the same.
  void forgetMaterials(String stem, int count) {
    for (var i = 0; i < count; i++) {
      _materials.remove('$stem#$i');
    }
    _ownMaterials.remove(stem);
    _ownEmbedded.remove(stem);
    if (_lastHead?.$1 == stem) _lastHead = null;
  }

  /// The material of mesh [stem] with the T3MeshMaterial handle [handle]
  /// (16 hex digits), as a draw reads it.
  SliceMaterial? materialOfHandle(String stem, String handle) =>
      _material(stem, handle);

  /// The compiled material of material prop [prop] (`<name>.prop`) with its
  /// chain, as a mesh that names the prop reads it.
  SliceMaterial? propMaterial(String prop) =>
      _propMaterial(symbolConcat('0' * 16, prop));

  SliceMaterial? _material(String stem, String raw) {
    // Older slices padded a negative handle's signed hex with zeros in
    // front of its sign (`0-29ee…`).
    final handle = symbolHex(raw.substring(math.max(0, raw.indexOf('-'))));
    final own = _ownMaterials[stem] ??= _sliceMaterials.withLooks(
      '$stem.d3dmesh',
      head: () => _headJson(stem, sliceGameFile(dir, 'meshes/$stem.glb')!),
    );
    if (own.isEmpty) return _propMaterial(handle);
    for (final (:record, :look) in own) {
      final e = record;
      if (symbolHex(e['resource'] as String) != handle) continue;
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
      // Without the embedded compiled material (`__T3MaterialData__`,
      // ~11 KB of JSON a material, ~50 KB parsed): the draw reads its
      // material from the slice's records, and the chain kept it alive per
      // mesh material for good (~0.28 GB on Ep205's build isolate; perf.md
      // "Memory over an episode").
      final values = <String, Object?>{
        for (final MapEntry(:key, :value) in props.entries)
          if (key != '__T3MaterialData__') _key(key): (value as Map)['value'],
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
      return SliceMaterial(
        T3Material.fromRecord({...e, 'runtime': runtime}),
        chain,
        look,
      );
    }
    // A mesh can embed some of its materials and name the others by their
    // prop (formats/s2/materials.md "Where it is stored"): Nurm's
    // and Petra's later heads embed a glowing skin and name the face's skin
    // prop. [LOCAL skM1_nurm_head.d3dmesh, skM1_petra201_head.d3dmesh]
    return _propMaterial(handle);
  }

  /// The runtime names of the material data prop [file] inherits (its
  /// `__T3MaterialData__`, found through its parents).
  Map<String, String> _baseRuntime(String file) =>
      _baseRuntimes[file] ??= _readBaseRuntime(file);

  // alloc: once per slice's assets
  final _baseRuntimes = <String, Map<String, String>>{};

  // alloc-cold: a material prop's first read.
  Map<String, String> _readBaseRuntime(String file) {
    final data = _propValue(file, _key('__T3MaterialData__'));
    if (data is! Map) return const {};
    return {
      for (final r
          in (data['mRuntimeProperties'] as List? ?? const []).cast<Map>())
        symbolHex((r['mName'] as Map)[r'$sym'] as String): symbolHex(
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
  SliceMaterial? _propMaterial(String handle) {
    for (final prop in _propsByHandle[handle] ?? const <String>[]) {
      final compiled = _propCompiled.putIfAbsent(prop, () => _compiledOf(prop));
      if (compiled == null) continue;
      final (record, look) = compiled;
      var material = record;
      // Its base materials' runtime names under its own, as an embedded
      // instance takes them: the Admin's change of rig whitens through
      // material_fx_adminTransition's name for the skin's, hair's and
      // clothes' brightness, which fx_adminTransition.chore keys on the
      // agent (formats/s2/materials.md "Runtime properties").
      final parents = _props
          .putIfAbsent(prop, () => _timed(() => _readProp(prop)))
          ?.parents;
      if (parents != null && parents.isNotEmpty) {
        final runtime = {
          for (final p in parents) ..._baseRuntime(p),
          ...((material['runtime'] as Map?) ?? const {}).cast<String, String>(),
        };
        // alloc: once per material prop a mesh names
        material = {...material, 'runtime': runtime};
      }
      return SliceMaterial(
        T3Material.fromRecord(material),
        (String key) => _propValue(prop, _key(key)),
        look,
      );
    }
    return null;
  }

  /// The material props by the handle a mesh names them by, in the order
  /// of the slice's listing.
  late final Map<String, List<String>> _propsByHandle = () {
    final out = <String, List<String>>{};
    for (final name in _sliceMaterials.propFiles()) {
      if (name.endsWith('.prop')) {
        (out[symbolConcat('0' * 16, name)] ??= []).add(name);
      }
    }
    return out;
  }();

  /// The compiled material of each material prop read so far, null for a
  /// prop without one.
  // alloc: once per slice's assets
  final _propCompiled = <String, (Map<String, Object?>, LookMaterial?)?>{};

  // alloc-cold: a material prop's first read.
  /// Material prop [prop]'s first compiled material with its look.
  (Map<String, Object?>, LookMaterial?)? _compiledOf(String prop) {
    for (final (:record, :look) in _sliceMaterials.withLooks(prop)) {
      if (record['key'] == '__T3MaterialData__') return (record, look);
    }
    return null;
  }

  late final _sliceMaterials = SliceMaterials(dir);

  /// Embedded material props (own keys, parents) by mMaterialName, from
  /// the mesh and rig GLBs (skinned meshes' materials live in the rigs).
  late final Map<String, Map> _embedded = () {
    final out = <String, Map>{};
    for (final sub in ['meshes', 'rigs']) {
      for (final f in sliceFiles(dir, sub)) {
        if (!f.baseName.endsWith('.glb')) continue;
        _embeddedOf(f, out);
      }
    }
    return out;
  }();

  /// The rigs' embedded material props, by mMaterialName: read on first
  /// use, unless [warmRigs] read them already.
  Map<String, Map> get _rigEmbedded => _rigs ??= _scanRigs(dir);
  Map<String, Map>? _rigs;
  Future<void>? _rigsLoading;

  /// Reads the rigs' embedded material props on an isolate of their own:
  /// the first character material a scene reads reads every rig's head
  /// (Ep201's 180 rigs: ~0.5 s), in the recap's blocking open otherwise.
  void warmRigs() {
    if (_rigs != null || _rigsLoading != null) return;
    final dir = this.dir;
    _rigsLoading = Isolate.run(
      () => _scanRigs(dir),
      debugName: 's2 rig materials',
    ).then((r) => _rigs ??= r, onError: (Object _) => null);
  }

  /// Reads the rigs' embedded material props here and now, as [warmRigs]
  /// has them read by the time a player lists a scene ahead: a headless
  /// listing's timing then leaves their read out.
  void readRigs() => _rigs ??= _scanRigs(dir);

  static Map<String, Map> _scanRigs(String dir) {
    final out = <String, Map>{};
    for (final f in sliceFiles(dir, 'rigs')) {
      if (f.baseName.endsWith('.glb')) _embeddedOf(f, out);
    }
    return out;
  }

  /// Mesh [stem]'s own embedded material props, by mMaterialName.
  Map<String, Map> _embeddedIn(String stem) => _ownEmbedded[stem] ??= () {
    final f = sliceGameFile(dir, 'meshes/$stem.glb');
    return f != null
        ? _embeddedOfHead(_headJson(stem, f), {})
        : const <String, Map>{};
  }();

  final _ownEmbedded = <String, Map<String, Map>>{};
  final _ownMaterials =
      <String, List<({Map<String, Object?> record, LookMaterial? look})>>{};

  /// Adds glb [f]'s embedded material props to [out] (the first of a name
  /// kept); its JSON chunk only: the binary is the mesh's streams.
  static Map<String, Map> _embeddedOf(GameFile f, Map<String, Map> out) =>
      _embeddedOfHead(readGlbHead(f), out);

  /// Adds the embedded material props of a glb's head JSON [gltf] to [out],
  /// each without its compiled material, which [_material] does not read.
  static Map<String, Map> _embeddedOfHead(
    Map<String, Object?> gltf,
    Map<String, Map> out,
  ) {
    for (final m in (gltf['materials'] as List? ?? const []).cast<Map>()) {
      final mat = (m['extras'] as Map?)?['material'] as Map?;
      final props = mat?['properties'] as Map?;
      final v = props?['__T3MaterialData__'];
      if (v is! Map) continue;
      final name = symbolHex(
        ((v['value'] as Map)['mMaterialName'] as Map)[r'$sym'] as String,
      );
      if (out.containsKey(name)) continue;
      // alloc: once per embedded material of a mesh or rig. Its compiled
      // material, about 50 KB parsed, stays out of the index that the sim
      // keeps for the whole session.
      out[name] = {
        for (final MapEntry(:key, :value) in mat!.entries)
          key: key == 'properties'
              ? {
                  for (final p in props!.entries)
                    if (p.key != '__T3MaterialData__') p.key: p.value,
                }
              : value,
      };
    }
    return out;
  }

  static final _hexKey = RegExp(r'^[0-9a-f]{16}$');

  /// Key names as their 16 hex digits, memoised: the frame asks the same
  /// names of every material every frame.
  static final _keys = <String, String>{};
  static String _key(String k) =>
      _keys[k] ??= _hexKey.hasMatch(k) ? k : symbolConcat('0' * 16, k);

  /// [key]'s value in prop [file]: its own keys first (the first entry of
  /// a key, as the file lists them), then its parents depth first.
  Object? _propValue(String file, String key) {
    final p = _props.putIfAbsent(file, () => _timed(() => _readProp(file)));
    if (p == null) return null;
    if (p.has(key)) return p[key];
    for (final par in p.parents) {
      final v = _propValue(par, key);
      if (v != null) return v;
    }
    return null;
  }

  PropFile? _readProp(String file) {
    if (propRoot?.call(file) case final r?) return PropFile.ofRoot(r);
    final f = sliceGameFile(dir, 'json/prop/$file.json');
    return f == null ? null : PropFile.read(f, _key('__T3MaterialData__'));
  }
}

/// A mesh batch's material as a draw reads it. [look] is its glTF
/// description, null for a material without `MCSM_material`. [compiled]
/// and [chain] are the compiled record and the property chain that today's
/// programs take their pass CRCs, parameter values and texture inputs from.
final class SliceMaterial {
  const SliceMaterial(this.compiled, this.chain, this.look);
  final T3Material compiled;
  final KeyValue chain;
  final LookMaterial? look;
}
