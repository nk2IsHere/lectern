// Our renderer's cooked data on the GPU: the cooked scenes, their pools
// and texture arrays, read on first use or ahead of it.
part of 'frame_runner.dart';

/// Our renderer's cooked data for the passes it draws in pulled form
/// (the own-renderer design in docs/superpowers/specs, R0): the cooked
/// cache of a slice (`<slice>/cooked`: `shaders/`, and per scene its pools,
/// texture arrays and `cooked.json`), loaded on first use.
class Pulled {
  Pulled(this.root)
    : shaders = Assets(
        root,
        ShaderIndex.load(root) ??
            (throw StateError('no cooked shaders in $root')),
      );

  final String root;

  /// The pulled programs (`<root>/shaders`).
  final Assets shaders;

  /// Cooked scene by directory name, read on first use; let go once no
  /// open scene asked for it since a close and no draw holds it.
  final _scenes = LooseMap<String, _CookedSceneGpu>();

  /// Each mesh stem's cooked scene (any one: a mesh cooked into two scenes
  /// is the same bytes in both).
  late final Map<String, String> _sceneOf = () {
    final out = <String, String>{};
    for (final d in Directory(root).listSync().whereType<Directory>()) {
      final f = File('${d.path}/cooked.json');
      if (!f.existsSync()) continue;
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      if (j['version'] != cookVersion) continue;
      for (final stem in (j['meshes']! as Map).keys) {
        // By the URI's segments: Windows lists with backslashes.
        out.putIfAbsent(
          stem as String,
          () => d.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
        );
      }
    }
    return out;
  }();

  /// The batch of mesh [stem] that starts at shipped index [start] with
  /// [count] indices, in its cooked scene, or null when not cooked.
  (_CookedSceneGpu, CookedBatch)? batch(
    String stem,
    int start,
    int count, {
    bool shadow = false,
  }) {
    final name = _sceneOf[stem];
    if (name == null) return null;
    final s = _scenes[name] ??= _CookedSceneGpu(
      '$root/$name',
      jsonDecode(File('$root/$name/cooked.json').readAsStringSync())
          as Map<String, Object?>,
      shaders.index,
    );
    final list = s.scene.meshes[stem];
    final b = list == null
        ? null
        : CookedBatch.at(list, start, count, shadow: shadow);
    return b == null ? null : (s, b);
  }

  /// The next step of reading cooked scene [name] (a scene file's stem)
  /// ahead of its first frame: its JSON (read on the I/O thread), then a
  /// pool a step (read on the I/O thread, copied to the GPU), then a
  /// texture array a step, as sRGB when stored so (the view its colour
  /// inputs ask for). Whether it is all read (or has no cooked data).
  Future<bool> sceneAhead(String name) async {
    final dir = '$root/$name';
    if (!_sceneOf.containsValue(name)) return true;
    final s = _scenes[name];
    if (s == null) {
      final text = await File('$dir/cooked.json').readAsString();
      _scenes[name] ??= _CookedSceneGpu(
        dir,
        jsonDecode(text) as Map<String, Object?>,
        shaders.index,
      );
      return false;
    }
    final step = _aheadAt[name] ?? 0;
    final pools = s.scene.pools.length, arrays = s.scene.arrays;
    if (step >= pools + arrays.length) return true;
    _aheadAt[name] = step + 1;
    if (step < pools) {
      await s.poolAhead(step);
    } else {
      final a = arrays[step - pools];
      s.textures.texture(a.file, srgb: _srgbFormats.contains(a.vkFormat));
    }
    return false;
  }

  /// Each cooked scene's next [sceneAhead] step.
  final _aheadAt = <String, int>{};

  /// Reads mesh [stem]'s cooked scene, if not read, off the UI isolate's
  /// frame (the file read on the I/O thread), and its batch's pool at
  /// [start] for [count] indices: what [batch] and the pass read
  /// synchronously at a scene's first frame (a cooked scene's JSON is up
  /// to ~1 MB, a pool up to ~22 MB).
  Future<void> readAhead(
    String stem,
    int start,
    int count, {
    bool shadow = false,
  }) async {
    final name = _sceneOf[stem];
    if (name == null) return;
    if (_scenes[name] == null) {
      final text = await File('$root/$name/cooked.json').readAsString();
      _scenes[name] ??= _CookedSceneGpu(
        '$root/$name',
        jsonDecode(text) as Map<String, Object?>,
        shaders.index,
      );
    }
    final found = batch(stem, start, count, shadow: shadow);
    if (found == null) return;
    final (s, b) = found;
    await s.poolAhead(b.pool);
  }
}

/// One cooked scene on the GPU: its pools' index and stream buffers and
/// its texture arrays, made on first use.
class _CookedSceneGpu {
  _CookedSceneGpu(this.dir, Map<String, Object?> json, ShaderIndex index)
    : scene = CookedScene.fromJson(json),
      textures = Assets(dir, index);

  final String dir;
  final CookedScene scene;

  /// Loads the arrays as slice textures (`textures/<stem>.ktx2`).
  final Assets textures;
  final _pools = <int, _PoolGpu>{};

  _PoolGpu pool(int i) => _pools[i] ?? (_pools[i] = _makePool(i));

  /// Pool [i] made, its file read on the I/O thread ([Pulled.readAhead]).
  Future<void> poolAhead(int i) async {
    if (_pools.containsKey(i)) return;
    final bytes = await File('$dir/${scene.pools[i].file}').readAsBytes();
    _pools[i] ??= _makePool(i, bytes);
  }

  // The miss path apart: an inline closure capturing the key gave every
  // call a context, hits included (perf).
  _PoolGpu _makePool(int i, [Uint8List? read]) {
    final parts = cookedPoolParts(
      read ?? File('$dir/${scene.pools[i].file}').readAsBytesSync(),
    );
    gpu.BufferView view(Uint8List b) {
      gpu.GpuMemory.tag = 'buffer.pulledPool';
      final buf = gpu.gpuContext.createDeviceBufferWithCopy(
        ByteData.sublistView(b.isEmpty ? Uint8List(16) : b),
      );
      gpu.GpuMemory.tag = null;
      return gpu.BufferView(
        buf,
        offsetInBytes: 0,
        lengthInBytes: buf.sizeInBytes,
      );
    }

    return _PoolGpu(view(parts.indices), {
      for (final MapEntry(:key, :value) in parts.streams.entries)
        key: view(value),
    });
  }
}

class _PoolGpu {
  _PoolGpu(this.indices, this.streams);
  final gpu.BufferView indices;

  /// By stream name (`POSITION`, `UV5`, `_COLOR_1`, …).
  final Map<String, gpu.BufferView> streams;

  /// [_poolStream]'s answers by storage name.
  final byStorage = <String, gpu.BufferView>{};
}

/// Vulkan's sRGB formats among the cooked arrays' (R8G8B8A8, B8G8R8A8,
/// BC1 RGB and RGBA, BC2, BC3, BC7).
const _srgbFormats = {43, 50, 132, 134, 136, 138, 146};
