import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_render/prismarine_render.dart';

import 'frame_programs.dart';
import 'shared_targets.dart';

/// A slice's GPU assets, loaded on first use and kept: the translated
/// shaders from the per-backend bundles
/// (`shaders/bundle/<backend>/<k>.shaderbundle.gz`, formats/port/slice.md
/// "shaders/"), the textures as
/// stored (`textures/<stem>.ktx2`) and the meshes' shipped streams
/// (`meshes/<stem>.glb`).
class Assets implements RenderAssets {
  Assets(
    this.slice,
    this.index, {
    String? backend,
    this.streams,
    FramePrograms? own,
    this.files,
    this.library,
    this.pulledLibrary = false,
  }) : own = own ?? FramePrograms.loaded,
       backend =
           backend ?? (Platform.isMacOS || Platform.isIOS ? 'metal' : 'vulkan');

  /// Our own programs (the app's), found beside the slice's by their ids.
  final FramePrograms? own;

  /// The cooked programs that hold the episode's library forms of
  /// mesh_clustered (`MeshLibrary/`) and of the depth effects
  /// (`DepthLibrary/`), which the slice's own programs lack, or null.
  final ShaderIndex? library;

  /// Whether a library form's id, such as `MeshLibrary/<name>.vert`, stands
  /// for its pulled form `MeshLibrary/<name>.pulled.vert` in [index], which
  /// a pulled pass draws.
  final bool pulledLibrary;

  /// The index that holds program [id].
  ShaderIndex _indexOf(String id) =>
      library != null && _isLibrary(id) ? library! : index;

  /// The id in [index] of a draw's program [id].
  String _idOf(String id) =>
      pulledLibrary && _isLibrary(id) && !id.contains('.pulled.')
      ? '${id.substring(0, id.lastIndexOf('.'))}.pulled'
            '${id.substring(id.lastIndexOf('.'))}'
      : id;

  static bool _isLibrary(String id) =>
      id.startsWith('MeshLibrary/') || id.startsWith('DepthLibrary/');

  /// Mesh streams already read (the frame builder's), so a mesh's GLB is
  /// read and parsed once; null, or null for a stem: read here.
  final MeshStreams? Function(String stem)? streams;

  final String slice;
  final ShaderIndex index;

  /// The folder that the textures are read from in place of [slice]'s
  /// overlays, a cooked scene's for its texture arrays.
  final FileSource? files;

  @override
  bool hasShader(String id) =>
      _indexOf(id).shaders.containsKey(_idOf(id)) || (own?.has(id) ?? false);

  @override
  ShaderRecord? shaderRecord(String id) =>
      _indexOf(id).shaders[_idOf(id)] ?? own?.records[id];

  @override
  Assets atSource(FileSource files) => Assets(
    files.label,
    index,
    backend: backend,
    own: own,
    files: files,
    library: library,
    pulledLibrary: pulledLibrary,
  );

  /// The bundle directory this player reads (`metal` or `vulkan`).
  final String backend;

  final _shards = <String, gpu.ShaderLibrary>{};

  /// CPU time spent loading shards, textures and meshes so far (ms), for
  /// profiles: a frame's share shows the loads it waited for.
  @override
  double loadMs = 0;
  final _textures = LooseMap<String, gpu.Texture>();

  /// The stems [loadTextures] has looked at.
  final _pngChecked = <String>{};
  final _meshes = LooseMap<String, GpuMesh>();

  /// Loads the bundle shards holding [ids] (shader ids `<effect>/<file>`).
  @override
  Future<void> loadShaders(Iterable<String> ids) async {
    final want = <String>{};
    for (final id in ids) {
      // Our own programs are loaded with the app.
      if (own?.has(id) ?? false) continue;
      final from = _indexOf(id);
      final k = from.shaders[_idOf(id)]?.shard;
      if (k == null) throw StateError('S2 shader $id is not bundled');
      if (!_shards.containsKey(_shardKey(from, k))) want.add(id);
    }
    for (final id in want) {
      final from = _indexOf(id);
      final k = from.shaders[_idOf(id)]!.shard!;
      // One load per shard, however many callers wait for it (a frame's
      // and a prepare's).
      await (_loadingShards[_shardKey(from, k)] ??= _loadShard(from, k));
    }
  }

  /// The key of shard [k] of [from]: the library's shards apart from the
  /// slice's of the same name.
  String _shardKey(ShaderIndex from, String k) =>
      identical(from, index) ? k : 'library:$k';

  final _loadingShards = <String, Future<void>>{};

  Future<void> _loadShard(ShaderIndex from, String k) async {
    final sw = Stopwatch()..start();
    final gz = from.files.read('bundle/$backend/$k.shaderbundle.gz');
    final bytes = Uint8List.fromList(gzip.decode(gz));
    final lib = await gpu.ShaderLibrary.fromBytes(ByteData.sublistView(bytes));
    if (lib == null) throw StateError('S2 shader shard $k did not load');
    _shards[_shardKey(from, k)] = lib;
    loadMs += sw.elapsedMicroseconds / 1000;
    _slow('shard $k', sw, bytes.length);
  }

  /// Called with each load over [slowMs] on this isolate (MCSM_FRAME_LOG
  /// runs): what, how long, its bytes, and [phase].
  @override
  void Function(String what, double ms, int bytes, String phase)? onSlow;

  /// Who is loading now: `record` (a frame's first use), `prepare` (a
  /// frame's new draws), `warm` (a background warm-up).
  @override
  String get phase => _phase;
  @override
  set phase(String p) {
    _phase = p;
    tally.phaseNamed(p);
  }

  String _phase = 'record';

  /// Every load and pipeline made, counted (the player's switch holds).
  @override
  final tally = LoadTally();

  static const slowMs = slowLoadMs;

  void _slow(String what, Stopwatch sw, int bytes) {
    final ms = sw.elapsedMicroseconds / 1000;
    tally.add(
      what.startsWith('shard')
          ? LoadTally.shard
          : what.startsWith('texture')
          ? LoadTally.texture
          : LoadTally.mesh,
      ms,
    );
    if (ms > slowMs) onSlow?.call(what, ms, bytes, phase);
  }

  /// Shader [id] (its shard loaded by [loadShaders]).
  @override
  gpu.Shader shader(String id) =>
      _shaders[id] ?? (_shaders[id] = _makeShader(id));

  // The miss path apart: an inline closure capturing the key gave every
  // call a context, hits included (perf).
  gpu.Shader _makeShader(String id) {
    if (own case final o? when o.has(id)) return o.shader(id);
    final from = _indexOf(id);
    final s = from.shaders[_idOf(id)] ?? (throw StateError('no S2 shader $id'));
    final lib =
        _shards[_shardKey(from, s.shard!)] ??
        (throw StateError('$id: shard not loaded'));
    return lib[s.entry!] ?? (throw StateError('$id: no entry ${s.entry}'));
  }

  /// [shader]'s answers (a shard, once loaded, stays).
  final _shaders = <String, gpu.Shader>{};

  /// Whether the slice has texture [stem].
  @override
  bool hasTexture(String stem) =>
      _textures.containsKey('$stem|false') ||
      _textures.containsKey('$stem|true') ||
      (files?.exists('textures/$stem.ktx2') ??
          sliceGameFile(slice, 'textures/$stem.ktx2') != null);

  /// S1's textures among [stems], each a PNG with its sidecar (the KTX2
  /// beside them is the cook's input), loaded as S1's look loads them
  /// ([sharedFileTexture]: the shipped mip chain when the sidecar lists
  /// one), so [texture] finds them.
  @override
  Future<void> loadTextures(Iterable<String> stems) async {
    for (final stem in stems) {
      // A stem looked at once (a KTX2 one, one without a file, one loaded)
      // is not looked at again: the files don't change while the game
      // runs, and the checks made strings and file objects every frame.
      if (!_pngChecked.add(stem)) continue;
      final key = '$stem|false';
      if (_textures.containsKey(key)) continue;
      // A font page (`../fonts/<font>/<page>`, the text plan's path from
      // textures/) is a PNG of one level under the season's fonts/, with no
      // sidecar; the overlays are read by its path without the `..`.
      final font = stem.startsWith('../fonts/');
      final png = sliceGameFile(
        slice,
        font ? '${stem.substring(3)}.png' : 'textures/$stem.png',
      );
      if (png == null ||
          !font && sliceGameFile(slice, 'textures/$stem.json') == null) {
        continue;
      }
      final sw = Stopwatch()..start();
      _textures[key] = await sharedFileTexture(
        png,
        shippedMips: font ? 0 : textureMipFiles(slice, stem),
      );
      loadMs += sw.elapsedMicroseconds / 1000;
    }
  }

  /// Slice texture [stem] as stored, every mip and layer, sRGB when [srgb]
  /// (the exe's view of a gamma texture, formats/s2/shaders.md "Surface
  /// formats to DXGI").
  @override
  gpu.Texture texture(String stem, {bool srgb = false}) {
    final key = '$stem|$srgb';
    final have = _textures[key];
    if (have != null) {
      if (_textureTag.isNotEmpty) _used(_textureTag, key);
      return have;
    }
    if (tag case final t?) _loaded(_textureTag, key, t);
    final sw = Stopwatch()..start();
    final ahead = _takeAhead('textures/$stem.ktx2');
    final file = ahead != null
        ? Ktx2.fromBytes(ahead)
        : _openTexture(stem) ?? (throw StateError('no texture $stem'));
    final readUs = sw.elapsedMicroseconds;
    final side = file.info;
    final format = pixelFormat(side['rawFormat'] as String, srgb: srgb);
    final w = side['width'] as int, h = side['height'] as int;
    final shipped = side['mipCount'] as int;
    // Impeller allocates chains down to 2 px on the smaller side; Direct3D's
    // run to 1×1 by the larger, so a texture can lose its last level (a
    // known difference: it only shows past that level's minification).
    final mips = shipped < gpu.Texture.fullMipCount(w, h)
        ? shipped
        : gpu.Texture.fullMipCount(w, h);
    final layers = side['layers'] as int;
    final layout = side['layout'] as String;
    final type = switch (layout) {
      '2dArray' => gpu.TextureType.texture2DArray,
      '3d' => gpu.TextureType.texture3D,
      'cube' => gpu.TextureType.textureCube,
      _ => gpu.TextureType.texture2D,
    };
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      w,
      h,
      format: format,
      textureType: type,
      enableRenderTargetUsage: false,
      mipLevelCount: mips,
      layers: type == gpu.TextureType.texture2DArray ? layers : 1,
      depth: type == gpu.TextureType.texture3D ? layers : 1,
    );
    for (var l = 0; l < layers; l++) {
      for (var m = 0; m < mips; m++) {
        t.overwrite(
          ByteData.sublistView(file.image(m, l)),
          mipLevel: m,
          slice: l,
        );
      }
    }
    loadMs += sw.elapsedMicroseconds / 1000;
    _slow(
      'texture $stem ${w}x$h $mips mips $layers layers (read '
      '${(readUs / 1000).toStringAsFixed(1)} ms)',
      sw,
      file.byteLength,
    );
    return _textures[key] = t;
  }

  // alloc-cold: a texture's first load.
  Ktx2? _openTexture(String stem) {
    final f = files;
    if (f == null) return Ktx2.open(slice, stem);
    final rel = 'textures/$stem.ktx2';
    return f.exists(rel) ? Ktx2.fromBytes(f.read(rel)) : null;
  }

  /// Vertex inputs each shader's compiled stage lacks (shader id → GLSL
  /// names), found when a pipeline is made.
  @override
  final droppedInputs = <String, Set<String>>{};

  /// Records [name] as missing from [shaderId]'s stage; false if known.
  @override
  bool dropInput(String shaderId, String name) {
    if (!(droppedInputs[shaderId] ??= {}).add(name)) return false;
    _meshes.forEachAlive((m) => m._layouts.remove(shaderId));
    return true;
  }

  /// Mesh [stem]'s shipped streams on the GPU. An S1 mesh's primitive
  /// (`<glb stem>#<k>`) has none: it draws in pulled form only, from its
  /// scene's cooked pool, and a draw of it from its records (a slice
  /// without its cook) is dropped with a StateError.
  @override
  GpuMesh mesh(String stem) {
    final have = _meshes[stem];
    if (have != null) {
      if (_meshTag.isNotEmpty) _used(_meshTag, stem);
      return have;
    }
    if (tag case final t?) _loaded(_meshTag, stem, t);
    return _meshes[stem] = _makeMesh(stem);
  }

  /// The scene the game has not opened yet whose draws are being made ready
  /// (RenderHost.predict), set around each such draw: the textures and
  /// meshes loaded meanwhile are that scene's until anything else uses
  /// them, so they can go again if the scene is never opened ([forget]).
  @override
  String? get tag => _tag;
  @override
  set tag(String? t) {
    _tag = t;
    _applyOwners();
  }

  String? _tag;

  /// The scenes asking now, a bit each ([sceneBits]): the open 3D scenes
  /// (RenderHost); a [tag]ged draw's loads are its scene's too, so what a
  /// scene asked for stays while it is open or predicted ([release]).
  @override
  set owners(int m) {
    _owners = m;
    _applyOwners();
  }

  int _owners = 0;

  /// The open scene whose draws a warm-up is making ready (RenderHost's
  /// background warm-up of a scene added under the shown one): its loads
  /// are that scene's too, so a release while it stays open keeps them,
  /// though it is not the scene shown. Unlike [tag], nothing forgets them.
  String? get warmFor => _warmFor;
  @override
  set warmFor(String? s) {
    _warmFor = s;
    _applyOwners();
  }

  String? _warmFor;

  /// Each scene's bit (lower-case file), given by RenderHost.
  final sceneBits = <String, int>{};

  void _applyOwners() {
    final t = _tag, w = _warmFor;
    final m =
        _owners |
        (t == null ? 0 : sceneBits[t] ?? 0) |
        (w == null ? 0 : sceneBits[w] ?? 0);
    _textures.owners = m;
    _meshes.owners = m;
    onOwners?.call(m);
  }

  /// Told the scenes asking now whenever they change (the runner's
  /// pipelines follow the same owners).
  @override
  void Function(int owners)? onOwners;

  /// Textures (by key) and meshes (by stem) loaded under a [tag] and used
  /// by nothing else since, with their scene.
  final _textureTag = <String, String>{}, _meshTag = <String, String>{};

  void _loaded(Map<String, String> tags, String key, String scene) =>
      tags[key] = scene;

  /// A use of [key] outside its scene's [tag] makes it everyone's.
  void _used(Map<String, String> tags, String key) {
    final t = tags[key];
    if (t != null && t != tag) tags.remove(key);
  }

  /// [scene] opened: what was loaded for it is in use.
  void keep(String scene) {
    _textureTag.removeWhere((_, s) => s == scene);
    _meshTag.removeWhere((_, s) => s == scene);
  }

  /// [scene] was never opened: the textures and meshes loaded for it alone
  /// are dropped (Flutter GPU frees them once no draw holds them); a later
  /// use loads them again. Returns how many.
  int forget(String scene) {
    var n = 0;
    _textureTag.removeWhere((k, s) {
      if (s != scene) return false;
      if (_textures.remove(k) != null) n++;
      return true;
    });
    _meshTag.removeWhere((k, s) {
      if (s != scene) return false;
      if (_meshes.remove(k) != null) n++;
      return true;
    });
    return n;
  }

  /// A scene closed: what is asked for from now on is the open scenes'
  /// ([release]); the value to give [release] for loads before it.
  @override
  int closed() {
    _meshes.epoch = ++_textures.epoch;
    return _textures.epoch;
  }

  /// Lets go of the textures and meshes nothing asked for since the close
  /// [closed] returned [since], but those a scene in [keepOwners] asked
  /// for and those loaded for the predicted [held] scene alone: a live draw keeps its own (the same object if asked for
  /// again), the rest go with the collector. How many were let go.
  @override
  int release(int since, {String? held, int keepOwners = 0}) =>
      _textures.loosen(
        since,
        keepOwners: keepOwners,
        keep: (k) => _textureTag[k] == held,
      ) +
      _meshes.loosen(
        since,
        keepOwners: keepOwners,
        keep: (k) => _meshTag[k] == held,
      );

  /// The textures and meshes held (diagnostics).
  int get heldCount => _textures.length + _meshes.length;

  // alloc-cold: a diagnostics line now and then.
  /// What is held and what was let go but lives on (the memory census).
  @override
  String get census =>
      'textures ${_textures.length} (+${_textures.looseAlive} loose alive), '
      'meshes ${_meshes.length} (+${_meshes.looseAlive}), shards '
      '${_shards.length}, shaders ${_shaders.length}, tagged '
      '${_textureTag.length + _meshTag.length}';

  // The miss path apart: an inline closure capturing the key gave every
  // call a context, hits included (perf).
  GpuMesh _makeMesh(String stem) {
    if (stem.contains('#')) {
      throw StateError('$stem: an S1 primitive draws in pulled form only');
    }
    final sw = Stopwatch()..start();
    final MeshStreams s;
    final shared = streams?.call(stem);
    if (shared != null) {
      s = shared;
    } else {
      final rel = 'meshes/$stem.glb';
      final ahead = _takeAhead(rel);
      final f =
          sliceGameFile(slice, rel) ?? (throw StateError('no mesh $stem'));
      s = MeshStreams.parse(ahead ?? f.bytes());
      gpu.GpuMemory.tag = 'buffer.mesh';
      final m = GpuMesh(s, droppedInputs);
      gpu.GpuMemory.tag = null;
      // The GPU holds the streams now: the bytes read here go, and a
      // padded stream (GpuMesh._pad) reads the file again.
      if (_dropMeshBytes) s.dropBytes(f.bytes);
      loadMs += sw.elapsedMicroseconds / 1000;
      _slow('mesh $stem', sw, 0);
      return m;
    }
    gpu.GpuMemory.tag = 'buffer.mesh';
    final m = GpuMesh(s, droppedInputs);
    gpu.GpuMemory.tag = null;
    loadMs += sw.elapsedMicroseconds / 1000;
    _slow('mesh $stem', sw, 0);
    return m;
  }

  /// The files of slice meshes and textures read ahead ([readAhead]) and
  /// not taken yet, by their path in the slice; the paths being read and
  /// waiting to be; their bytes in all.
  final _bytesAhead = <String, Uint8List>{};
  final _readingAhead = <String>{};
  final _aheadQueue = <String>[];
  int _aheadBytes = 0, _aheadRunning = 0;

  /// What reads ahead may hold at once, how many run at once, and how many
  /// may wait.
  static const _aheadMaxBytes = 192 << 20, _aheadReads = 8, _aheadWaitMax = 512;

  /// The mesh and texture files [draws] will load and that are not loaded,
  /// read off this isolate so their making ready
  /// (a switch's hold, a background warm-up) finds the bytes read: a hold
  /// made ready a scene's hundreds of files one read after the other
  /// (Ep205's key art menu: 105 meshes 1.3 s, 92 textures 3.2 s of reads
  /// and uploads on a machine whose disk was cold). A file on disk is read
  /// by dart:io's own threads. The entries of an overlay's archive are read
  /// on the archive library's threads in batches of one archive, with neighbours in the
  /// file in one read. A scene's entries lie together in the archive's order
  /// of first need. Within [_aheadMaxBytes]; a file never taken goes with
  /// [forgetAhead].
  void readAhead(Iterable<DrawPlan> draws) {
    for (final d in draws) {
      if (_aheadQueue.length >= _aheadWaitMax) break;
      if (d.geometry case DrawMeshGeometry(
        :final mesh,
      ) when !mesh.contains('#') && !_meshes.has(mesh)) {
        _queueAhead('meshes/$mesh.glb');
      }
      for (final r in [d.vertexResources, d.pixelResources]) {
        for (final t in r.textures.values) {
          if (t case FileTexture(
            :final stem,
            :final srgb,
          ) when !_textures.has('$stem|$srgb')) {
            _queueAhead('textures/$stem.ktx2');
          }
        }
      }
    }
    _pumpAhead();
  }

  void _queueAhead(String path) {
    if (_bytesAhead.containsKey(path) || !_readingAhead.add(path)) return;
    _aheadQueue.add(path);
  }

  void _pumpAhead() {
    while (_aheadRunning < _aheadReads &&
        _aheadBytes < _aheadMaxBytes &&
        _aheadQueue.isNotEmpty) {
      final path = _aheadQueue.removeAt(0);
      // Loaded meanwhile ([_takeAhead]), or let go.
      if (!_readingAhead.contains(path)) continue;
      final file = sliceGameFile(slice, path);
      if (file == null) {
        _readingAhead.remove(path);
        continue;
      }
      _aheadRunning++;
      final Future<List<Uint8List>> read;
      final List<String> paths;
      if (file.packed) {
        (paths, read) = _packedBatch(path, file);
      } else {
        paths = [path];
        read = file.bytesAsync().then((b) => [b]);
      }
      read
          .then(
            (all) {
              for (var i = 0; i < paths.length; i++) {
                if (!_readingAhead.remove(paths[i])) continue;
                _bytesAhead[paths[i]] = all[i];
                _aheadBytes += all[i].length;
              }
            },
            onError: (Object _) {
              paths.forEach(_readingAhead.remove);
            },
          )
          .whenComplete(() {
            _aheadRunning--;
            _pumpAhead();
          });
    }
  }

  /// The bytes one worker reads in a batch of an archive's entries.
  static const _aheadBatchBytes = 32 << 20;

  /// [first] and the queued entries of its archive after it, within
  /// [_aheadBatchBytes] and the room left in [_aheadMaxBytes], read on the
  /// archive library's threads.
  (List<String>, Future<List<Uint8List>>) _packedBatch(
    String path,
    GameFile first,
  ) {
    final paths = [path], files = [first];
    var bytes = first.length;
    final room = math.min(_aheadBatchBytes, _aheadMaxBytes - _aheadBytes);
    for (var i = 0; i < _aheadQueue.length && bytes < room;) {
      final p = _aheadQueue[i];
      final f = _readingAhead.contains(p) ? sliceGameFile(slice, p) : null;
      if (f == null || !f.packed || f.handle != first.handle) {
        i++;
        continue;
      }
      _aheadQueue.removeAt(i);
      paths.add(p);
      files.add(f);
      bytes += f.length;
    }
    return (paths, GameFile.readManyAsync(files));
  }

  /// [path]'s bytes read ahead, if they landed; a read still running is
  /// dropped when it lands (the load reads the file itself).
  Uint8List? _takeAhead(String path) {
    if (_readingAhead.isEmpty && _bytesAhead.isEmpty) return null;
    _readingAhead.remove(path);
    final b = _bytesAhead.remove(path);
    if (b != null) _aheadBytes -= b.length;
    return b;
  }

  /// Lets go of every file read ahead and not taken (a warm-up ended or
  /// given back): a later read reads the file again.
  void forgetAhead() {
    _bytesAhead.clear();
    _readingAhead.clear();
    _aheadQueue.clear();
    _aheadBytes = 0;
  }

  /// MCSM_FREE=off keeps every mesh's bytes too (the before of the
  /// scene-swap memory stage).
  static final _dropMeshBytes = Platform.environment['MCSM_FREE'] != 'off';
}

/// The slice's shaders that the runner draws with besides a plan's own
/// (tools/mcsm slice_shaders.dart): the empty pixel shader for Direct3D's
/// draws without one, the depth clamp per pixel that the engine lacks
/// (formats/s2/lighting.md "The key light's cascades") and the stencil
/// copies. A slice cut before one of them draws without it.
const sliceShaders = RunnerShaders(
  nullPixel: 'mcsm/null.frag',
  depthClampPixel: 'mcsm/depth_clamp.frag',
  stencilCopyVertex: 'mcsm/stencil_copy.vert',
  stencilCopyPixel: 'mcsm/stencil_copy.frag',
);

/// The names of S2's frames that the pulled passes read (the own-renderer
/// design, R0): the opaque geometry's G-buffer pass and the key light's
/// cascades, their rows culled per cascade on the GPU (R0d; the builder
/// makes them rows only with the pulled G-buffer), the main pass with the
/// merged programs ([pulledFrom]: both seasons' main passes on one
/// lit-geometry path, the one-builder spec's G1), and the exe's blocks and
/// material inputs (formats/s2/shaders.md "BufferObject").
final slicePulledLayout = PulledLayout(
  objectRow: objectRow,
  instanceRow: instanceRow,
  passes: slicePulledPasses,
  cameraBlock: 'BufferCamera',
  objectBlock: 'BufferObject',
  instanceBlock: 'BufferInstance',
  materialBaseBlock: 'BufferMaterialBase',
  materialMainBlock: 'BufferMaterialMain',
  materialTexturePrefix: 'Sampler_sMaterialInput',
  uvTransforms: const [
    'sTexCoordTransform0',
    'sTexCoordTransform1',
    'sTexCoordTransform2',
    'sTexCoordTransform3',
  ],
  cascadesBuffer: 'shadowCascades',
  frustumPlanes: frustumPlanes,
);

/// The pulled passes over the cooked cache in [root], its programs from
/// `<root>/shaders`, the main pass's merged, and the app's programs in their
/// pulled forms ([FramePrograms.pulled]).
Pulled pulledFrom(FileSource root) => Pulled(
  root,
  Assets(
    root.label,
    ShaderIndex.loadFrom(root) ??
        (throw StateError('no cooked shaders in ${root.label}')),
    own: FramePrograms.loaded?.pulled,
    pulledLibrary: true,
  ),
  slicePulledLayout,
  merged: _mergedForms(root),
);

/// The cooked programs of [slice] that hold its library forms of
/// mesh_clustered, for the passes that draw them unpulled, or null for a
/// slice without a cooked cache.
ShaderIndex? sliceLibraryShaders(String slice) =>
    switch (slicePulledSource(slice)) {
      final cooked? => ShaderIndex.loadFrom(cooked),
      null => null,
    };

/// The cooked Mesh programs' merged forms (`<root>/shaders/merged.json`, the
/// one-builder spec's G1), keyed by the pulled pixel program they stand for.
/// A cook without them is a cook of before the merge: `mcsm cook --programs`
/// makes them.
Map<String, MergedForm> _mergedForms(FileSource root) {
  const f = 'shaders/merged.json';
  if (!root.exists(f)) {
    throw StateError(
      '${root.label} has no merged Mesh programs (shaders/merged.json)',
    );
  }
  Map<int, int> slots(Object? m) => {
    for (final e in (m as Map).entries)
      int.parse(e.key as String): e.value as int,
  };
  return {
    for (final MapEntry(:key, :value)
        in (jsonDecode(utf8.decode(root.read(f))) as Map).entries)
      if (value case final Map v)
        'Mesh/$key.frag': MergedForm(
          'MeshMerged/${v['program']}.vert',
          'MeshMerged/${v['program']}.frag',
          v['surface'] as int,
          v['flags'] as int,
          slots(v['vertexSamplers']),
          slots(v['pixelSamplers']),
        ),
  };
}

/// The names of S1's draws that its pulled passes read (the spec of S1's
/// cook, "Step 3 in detail"): the main pass of the shown scene, the
/// `S1Object` block as the object row, `MaterialParams` as the material and
/// the material textures by name. S1 has no instance block of the exe's; the
/// instance row is S2's, so the two share the culling stage. Its batches
/// have no sphere, so the frustum planes and the object row's matrix go
/// unread.
final ttPulledLayout = PulledLayout(
  objectRow: ttObjectRow,
  instanceRow: instanceRow,
  // The passes that draw meshes: the shown scene's, each UI scene's own
  // main pass (`main <scene>`), each render texture's view (`rtt
  // <agent>|<stem>`) and the depth of field's linear depth, each culled
  // with its own camera. The shadow maps draw a camera per tile, which one
  // view's cull cannot take, so their clusters are all drawn.
  passes: const {
    'main',
    'occlusion',
    'shadow_maps',
    'glow_mask',
    'glow_over',
    'linear_depth',
  },
  passPrefixes: const ['main ', 'rtt '],
  unculled: const {'shadow_maps'},
  cameraBlock: 'FrameInfo',
  objectBlock: 'S1Object',
  instanceBlock: 'S1Instance',
  materialBaseBlock: 'MaterialParams',
  materialMainBlock: 'S1MaterialMain',
  materialTexturePrefix: 'S1MaterialInput',
  materialTextures: ttMaterialTextures,
  // S1's opaque draws test depth less-or-equal with no prepass: a tie goes to
  // the last draw, so the buckets keep the plan's order.
  keepOrder: true,
  uvTransforms: const [
    'sTexCoordTransform0',
    'sTexCoordTransform1',
    'sTexCoordTransform2',
    'sTexCoordTransform3',
  ],
  cascadesBuffer: 'shadowCascades',
  frustumPlanes: frustumPlanes,
);

/// S1's pulled passes over its cooked cache [root] (`pulledSource`), with
/// the app's programs.
Pulled ttPulledFrom(FileSource root) => Pulled(
  root,
  Assets(root.label, ShaderIndex.empty(root.at('shaders'))),
  ttPulledLayout,
);

/// A mesh's vertex and index buffers as stored, and the vertex layouts its
/// draws need (one per vertex shader interface).
class GpuMesh implements RenderMesh {
  GpuMesh(this.streams, this._dropped)
    : vertexBuffers = [
        for (var k = 0; k < streams.vertexBufferCount; k++)
          gpu.gpuContext.createDeviceBufferWithCopy(
            ByteData.sublistView(streams.vertexBuffer(k).$2),
          ),
      ],
      indexBuffers = [
        for (
          var k = 0;
          k < (streams.header['indexBuffers'] as List).length;
          k++
        )
          gpu.gpuContext.createDeviceBufferWithCopy(
            ByteData.sublistView(streams.indexBuffer(k)),
          ),
      ];

  final MeshStreams streams;
  final Map<String, Set<String>> _dropped;
  final List<gpu.DeviceBuffer> vertexBuffers;
  @override
  final List<gpu.DeviceBuffer> indexBuffers;

  /// By shader id, then the skipped registers (joined; empty: none).
  final _layouts =
      <String, Map<String, (gpu.VertexLayout, List<gpu.DeviceBuffer>)>>{};
  final _padded = <MeshAttribute, gpu.DeviceBuffer>{};

  /// The layout feeding [shader]'s attributes from this mesh's streams, and
  /// the buffer each layout slot binds.
  /// Inputs whose register is in [skip] come from elsewhere (a frame
  /// buffer the runner binds after these slots).
  @override
  (gpu.VertexLayout, List<gpu.DeviceBuffer>) layoutFor(
    String shaderId,
    ShaderRecord shader, {
    Iterable<int> skip = const [],
  }) => (_layouts[shaderId] ??= {})[skip.isEmpty ? '' : skip.join(',')] ??=
      _layout(shader, _dropped[shaderId] ?? const {}, skip.toSet());

  (gpu.VertexLayout, List<gpu.DeviceBuffer>) _layout(
    ShaderRecord shader,
    Set<String> dropped,
    Set<int> skip,
  ) {
    final perBuffer = <Object, List<gpu.VertexAttribute>>{};
    final strides = <Object, int>{};
    final buffers = <Object, gpu.DeviceBuffer>{};
    for (final a in shader.attributes) {
      if (dropped.contains(a.name) || skip.contains(a.register)) continue;
      final m = streams.attribute(a.semantic, a.index);
      if (m == null) {
        throw StateError(
          '${streams.name}: no ${a.semantic}${a.index} for the vertex shader',
        );
      }
      final want = _components(a.type);
      if ((m.format == 'f32x2' || m.format == 'f32x3') &&
          want > (m.format == 'f32x2' ? 2 : 3)) {
        // The engine fetches as many floats as the input declares, where
        // Direct3D's input assembler fills the missing ones with (0, 0, 0,
        // 1): such a stream goes in a padded float4 copy.
        buffers[m] = _padded[m] ??= _pad(m);
        strides[m] = 16;
        perBuffer[m] = [
          gpu.VertexAttribute(name: a.name, format: gpu.VertexFormat.float32x4),
        ];
        continue;
      }
      buffers[m.buffer] = vertexBuffers[m.buffer];
      strides[m.buffer] = streams.vertexStride(m.buffer);
      (perBuffer[m.buffer] ??= []).add(
        gpu.VertexAttribute(
          name: a.name,
          format: _vertexFormat(m.format),
          offsetInBytes: m.offset,
        ),
      );
    }
    final keys = perBuffer.keys.toList();
    return (
      gpu.VertexLayout(
        buffers: [
          for (final k in keys)
            gpu.VertexBuffer(
              strideInBytes: strides[k]!,
              attributes: perBuffer[k]!,
            ),
        ],
      ),
      [for (final k in keys) buffers[k]!],
    );
  }

  static int _components(String type) => switch (type) {
    'float' || 'uint' || 'int' => 1,
    'vec2' || 'uvec2' || 'ivec2' => 2,
    'vec3' || 'uvec3' || 'ivec3' => 3,
    _ => 4,
  };

  gpu.DeviceBuffer _pad(MeshAttribute m) {
    final (stride, bytes) = streams.vertexBuffer(m.buffer);
    final bd = ByteData.sublistView(bytes);
    final n = m.format == 'f32x2' ? 2 : 3;
    final out = Float32List(streams.vertexCount * 4);
    for (var v = 0; v < streams.vertexCount; v++) {
      for (var k = 0; k < n; k++) {
        out[v * 4 + k] = bd.getFloat32(
          v * stride + m.offset + 4 * k,
          Endian.little,
        );
      }
      out[v * 4 + 3] = 1;
    }
    streams.dropBytes();
    gpu.GpuMemory.tag = 'buffer.mesh';
    final b = gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(out),
    );
    gpu.GpuMemory.tag = null;
    return b;
  }

  static gpu.VertexFormat _vertexFormat(String f) => switch (f) {
    'f32x2' => .float32x2,
    'f32x3' => .float32x3,
    'f32x4' => .float32x4,
    'sn16x2' => .snorm16x2,
    'un16x2' => .unorm16x2,
    'sn16x4' => .snorm16x4,
    'un16x4' => .unorm16x4,
    'u8x4' => .uint8x4,
    'sn8x4' => .snorm8x4,
    'un8x4' => .unorm8x4,
    _ => throw UnsupportedError('vertex format $f'),
  };
}
