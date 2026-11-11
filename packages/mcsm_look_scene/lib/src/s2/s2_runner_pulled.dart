part of 's2_frame_runner.dart';

/// Our renderer's cooked data for the passes it draws in pulled form
/// (the own-renderer design in docs/superpowers/specs, R0): the cooked
/// cache of a slice (`<slice>/cooked`: `shaders/`, and per scene its pools,
/// texture arrays and `cooked.json`), loaded on first use.
class S2Pulled {
  S2Pulled(this.root)
    : shaders = S2Assets(
        root,
        S2ShaderIndex.load(root) ??
            (throw StateError('no cooked shaders in $root')),
      );

  final String root;

  /// The pulled programs (`<root>/shaders`).
  final S2Assets shaders;

  /// Cooked scene by directory name, read on first use.
  final _scenes = <String, _CookedSceneGpu>{};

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
        out.putIfAbsent(stem as String, () => d.path.split('/').last);
      }
    }
    return out;
  }();

  /// The batch of mesh [stem] that starts at shipped index [start] with
  /// [count] indices, in its cooked scene, or null when not cooked.
  (_CookedSceneGpu, CookedBatch)? batch(String stem, int start, int count) {
    final name = _sceneOf[stem];
    if (name == null) return null;
    final s = _scenes[name] ??= _CookedSceneGpu('$root/$name', shaders.index);
    final list = s.scene.meshes[stem];
    final b = list == null ? null : CookedBatch.at(list, start, count);
    return b == null ? null : (s, b);
  }
}

/// One cooked scene on the GPU: its pools' index and stream buffers and
/// its texture arrays, made on first use.
class _CookedSceneGpu {
  _CookedSceneGpu(this.dir, S2ShaderIndex index)
    : scene = CookedScene.fromJson(
        jsonDecode(File('$dir/cooked.json').readAsStringSync())
            as Map<String, Object?>,
      ),
      textures = S2Assets(dir, index);

  final String dir;
  final CookedScene scene;

  /// Loads the arrays as slice textures (`textures/<stem>.ktx2`).
  final S2Assets textures;
  final _pools = <int, _PoolGpu>{};

  _PoolGpu pool(int i) => _pools[i] ??= () {
    final parts = cookedPoolParts(
      File('$dir/${scene.pools[i].file}').readAsBytesSync(),
    );
    gpu.BufferView view(Uint8List b) {
      final buf = gpu.gpuContext.createDeviceBufferWithCopy(
        ByteData.sublistView(b.isEmpty ? Uint8List(16) : b),
      );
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
  }();
}

class _PoolGpu {
  _PoolGpu(this.indices, this.streams);
  final gpu.BufferView indices;

  /// By stream name (`POSITION`, `UV5`, `_COLOR_1`, …).
  final Map<String, gpu.BufferView> streams;
}

/// One pipeline bucket of a pulled pass: the draws that share programs,
/// pool, state and texture arrays, drawn as one instanced draw of their
/// clusters.
class _PulledBucket {
  _PulledBucket(this.first, this.scene, this.pool, this.arrays);
  final S2DrawPlan first;
  final _CookedSceneGpu scene;
  final int pool;

  /// Each material texture input's array (by input name).
  final Map<String, gpu.Texture> arrays;
  final instances = <int>[];
}

/// 0 to 191 as floats: a pulled vertex's place in its cluster (the pulled
/// vertex stage's one input, pulled_program.dart).
final _pulledVertexIds = () {
  final f = Float32List(192);
  for (var i = 0; i < 192; i++) {
    f[i] = i.toDouble();
  }
  final b = gpu.gpuContext.createDeviceBufferWithCopy(ByteData.sublistView(f));
  return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: b.sizeInBytes);
}();

/// What of a draw's state its bucket shares: the fields, not the object
/// (the builder makes a state per draw).
String _stateKey(S2DrawState s) =>
    '${s.cull}|${s.frontCounterClockwise}|${s.depthTest}|${s.depthWrite}|'
    '${s.depthFunc}|${s.topology}|${s.depthBias}|${s.slopeScaledDepthBias}|'
    '${s.depthBiasClamp}|'
    '${s.stencil == null ? '' : '${s.stencil!.func},${s.stencil!.passOp},${s.stencil!.readMask},${s.stencil!.writeMask}'}|'
    '${[for (final b in s.blends) '${b.enabled}${b.color}${b.alpha}'].join(';')}';

final _pulledOnly = Platform.environment['MCSM_S2_PULLED_ONLY']?.split(',');

String _samplerKey(S2SamplerState s) =>
    '${s.minLinear}${s.magLinear}${s.mipLinear}${s.address.join()}'
    '${s.anisotropy}${s.compare}${s.minLod}${s.maxLod}${s.lodBias}${s.border}';

extension _RunnerPulled on S2FrameRunner {
  /// Draws what it can of [draws] (one render pass's) in pulled form, as one
  /// draw per bucket, and returns the rest for the plan's own records: a
  /// draw is pulled when its mesh batch is cooked, its programs have pulled
  /// forms, and it reads no skinning output or indirect arguments.
  List<S2DrawPlan> _pulledDraws(
    gpu.RenderPass pass,
    List<S2DrawPlan> draws,
    S2UniformRing host,
  ) {
    final p = pulled!;
    final rest = <S2DrawPlan>[];
    final why = <String, int>{};
    void leave(S2DrawPlan d, String reason) {
      rest.add(d);
      why[reason] = (why[reason] ?? 0) + 1;
    }

    final buckets = <Object, _PulledBucket>{};
    final instances = BytesBuilder(copy: false);
    final objects = BytesBuilder(copy: false);
    final materials = BytesBuilder(copy: false);
    final objectRows = <Uint8List, int>{};
    final materialAt = <Uint8List, int>{};
    var instanceCount = 0;
    final indexCounts = <int>[];
    int words(BytesBuilder b) => b.length ~/ 4;
    int material(Uint8List? block) {
      if (block == null) return 0;
      final bytes = block.isEmpty ? _frameBlocks[block] ?? block : block;
      return materialAt[bytes] ??= () {
        final at = words(materials);
        materials.add(bytes);
        while (materials.length % 16 != 0) {
          materials.addByte(0);
        }
        return at;
      }();
    }

    for (final d in draws) {
      final g = d.geometry;
      final reason = switch (g) {
        S2MeshGeometry(streams: final st) when st.isNotEmpty => 'skinned',
        S2MeshGeometry(indirect: final i) when i != null => 'indirect',
        S2MeshGeometry() when !p.shaders.index.shaders.containsKey(d.vertex) =>
          'no pulled vertex',
        S2MeshGeometry()
            when d.pixel != null &&
                !p.shaders.index.shaders.containsKey(d.pixel) =>
          'no pulled pixel',
        S2MeshGeometry() => null,
        _ => 'not a mesh',
      };
      if (reason != null) {
        leave(d, reason);
        continue;
      }
      // MCSM_S2_PULLED_ONLY=<text>[,<text>…]: only draws whose label holds
      // one are pulled (narrowing a difference down).
      if (_pulledOnly case final only?
          when !only.any((t) => d.label.contains(t))) {
        leave(d, 'not chosen');
        continue;
      }
      g as S2MeshGeometry;
      final found = p.batch(g.mesh, g.firstIndex, g.indexCount);
      if (found == null) {
        leave(d, 'not cooked');
        continue;
      }
      final (scene, batch) = found;
      // The material inputs' arrays, and each texture's layer.
      final arrays = <String, gpu.Texture>{};
      final layers = <int>[];
      var arrayKey = '';
      for (final MapEntry(:key, :value) in d.pixelResources.textures.entries) {
        if (!key.startsWith('Sampler_sMaterialInput')) continue;
        if (value is! S2FileTexture) continue;
        final at = scene.scene.textureAt(value.stem);
        if (at == null) continue;
        final a = scene.scene.arrays[at.$1];
        arrays[key] = scene.textures.texture(a.file, srgb: value.srgb);
        final n = int.parse(key.substring('Sampler_sMaterialInput'.length));
        while (layers.length <= n) {
          layers.add(0);
        }
        layers[n] = at.$2;
        arrayKey += '$key=${a.file}:${value.srgb};';
      }
      final key = (
        d.vertex,
        d.pixel,
        scene.dir,
        batch.pool,
        d.stencilRef,
        _stateKey(d.state),
        d.viewport.join(','),
        arrayKey,
        // The bucket binds its first draw's samplers.
        [
          for (final MapEntry(:key, :value)
              in d.pixelResources.samplers.entries)
            '$key:${_samplerKey(value)}',
        ].join(';'),
      );
      final bucket = buckets[key] ??= _PulledBucket(
        d,
        scene,
        batch.pool,
        arrays,
      );
      // The object row: BufferObject's bytes as they lead the row.
      final objectBlock = d.vertexResources.blocks['BufferObject'];
      final ob = objectBlock == null
          ? Uint8List(objectRow.stride)
          : objectBlock.isEmpty
          ? _frameBlocks[objectBlock] ?? objectBlock
          : objectBlock;
      final object = objectRows[ob] ??= () {
        final row = Uint8List(objectRow.stride)
          ..setRange(0, ob.length.clamp(0, objectRow.stride), ob);
        objects.add(row);
        return objectRows.length;
      }();
      // The instance row: BufferInstance's bytes, the texcoord transforms
      // at identity (the cooked UVs carry them), then our fields.
      final ib = d.vertexResources.blocks['BufferInstance'];
      final row = ByteData(instanceRow.stride);
      final ibytes = ib == null
          ? null
          : ib.isEmpty
          ? _frameBlocks[ib] ?? ib
          : ib;
      if (ibytes != null) {
        row.buffer.asUint8List().setRange(
          0,
          ibytes.length.clamp(0, instanceRow['object']),
          ibytes,
        );
      }
      for (var t = 0; t < 4; t++) {
        final at = instanceRow['sTexCoordTransform$t'];
        row
          ..setFloat32(at, 0, Endian.little)
          ..setFloat32(at + 4, 0, Endian.little)
          ..setFloat32(at + 8, 1, Endian.little)
          ..setFloat32(at + 12, 1, Endian.little);
      }
      final layerAt = words(materials);
      for (final l in layers) {
        materials.add(
          Uint8List(4)..buffer.asByteData().setUint32(0, l, Endian.little),
        );
      }
      while (materials.length % 16 != 0) {
        materials.addByte(0);
      }
      void put(String f, int v) =>
          row.setUint32(instanceRow[f], v, Endian.little);
      put('object', object);
      // A material block either stage declares: the vertex stage may read
      // the material where the pixel stage doesn't (foliage's sway).
      Uint8List? block(String name) =>
          d.pixelResources.blocks[name] ?? d.vertexResources.blocks[name];
      put('materialBase', material(block('BufferMaterialBase')));
      put('materialMain', material(block('BufferMaterialMain')));
      put('materialTextures', layerAt);
      put('firstIndex', batch.firstIndex);
      put('indexCount', batch.indexCount);
      put('baseVertex', batch.baseVertex);
      instances.add(row.buffer.asUint8List());
      bucket.instances.add(instanceCount++);
      indexCounts.add(batch.indexCount);
    }
    if (buckets.isEmpty) return rest;
    if (S2FrameRunner.trace) {
      warn?.call(
        's2 pulled: $instanceCount draws in ${buckets.length} buckets, '
        '${rest.length} left to their records $why',
      );
    }
    // The clusters, bucket by bucket: (instance, cluster) pairs.
    final clusters = BytesBuilder(copy: false);
    final ranges = <_PulledBucket, (int, int)>{};
    for (final b in buckets.values) {
      // Each bucket's range binds at its own offset, which Metal wants on a
      // 256-byte boundary: pad to it (32 pairs).
      while (clusters.length % 256 != 0) {
        clusters.addByte(0);
      }
      final start = clusters.length ~/ 8;
      for (final i in b.instances) {
        final n = (indexCounts[i] + 191) ~/ 192;
        for (var c = 0; c < n; c++) {
          clusters.add(
            Uint8List(8)
              ..buffer.asByteData().setUint32(0, i, Endian.little)
              ..buffer.asByteData().setUint32(4, c, Endian.little),
          );
        }
      }
      ranges[b] = (start, clusters.length ~/ 8 - start);
    }
    gpu.BufferView upload(Uint8List b) {
      final buf = gpu.gpuContext.createDeviceBufferWithCopy(
        ByteData.sublistView(b.isEmpty ? Uint8List(16) : b),
      );
      return gpu.BufferView(
        buf,
        offsetInBytes: 0,
        lengthInBytes: buf.sizeInBytes,
      );
    }

    final instanceView = upload(instances.toBytes());
    final objectView = upload(objects.toBytes());
    final materialBytes = materials.toBytes();
    if (materialBytes.length > 65536) {
      // Past one block's worth the rest draw as their plan says.
      return draws;
    }
    final materialView = _uniform(host, materialBytes, 65536);
    final clusterBytes = clusters.toBytes();
    final clusterBuffer = gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(clusterBytes),
    );
    for (final b in buckets.values) {
      final (start, count) = ranges[b]!;
      if (count == 0) continue;
      _pulledBucket(
        pass,
        b,
        host,
        gpu.BufferView(
          clusterBuffer,
          offsetInBytes: start * 8,
          lengthInBytes: count * 8,
        ),
        count,
        instanceView,
        objectView,
        materialView,
      );
    }
    return rest;
  }

  void _pulledBucket(
    gpu.RenderPass pass,
    _PulledBucket b,
    S2UniformRing host,
    gpu.BufferView clusters,
    int clusterCount,
    gpu.BufferView instances,
    gpu.BufferView objects,
    gpu.BufferView materials,
  ) {
    final p = pulled!;
    final d = b.first;
    final vs = p.shaders.shader(d.vertex);
    final fs = d.pixel == null
        ? assets.shader(_depthOnly(d))
        : p.shaders.shader(d.pixel!);
    final pipeline = _pipelines[('pulled', d.vertex, d.pixel)] ??= gpu
        .gpuContext
        .createRenderPipeline(
          vs,
          fs,
          vertexLayout: const gpu.VertexLayout(
            buffers: [
              gpu.VertexBuffer(
                strideInBytes: 4,
                attributes: [
                  gpu.VertexAttribute(
                    name: 'pulledVertexId',
                    format: gpu.VertexFormat.float32,
                  ),
                ],
              ),
            ],
          ),
        );
    final pool = b.scene.pool(b.pool);
    final fixed = _DrawFixed(d, (
      vs: vs,
      fs: fs,
      pipeline: pipeline,
      mesh: null,
      slots: const [],
      inlineVertices: null,
    ));
    pass
      ..clearBindings()
      ..bindPipeline(pipeline)
      ..setCullMode(fixed.cull)
      ..setWindingOrder(fixed.winding)
      ..setPrimitiveType(gpu.PrimitiveType.triangle)
      ..setDepthWriteEnable(fixed.depthWrite)
      ..setDepthCompareOperation(fixed.compare)
      ..setStencilConfig(fixed.stencilConfig)
      ..setViewport(fixed.viewport);
    if (d.state.stencil != null) pass.setStencilReference(d.stencilRef);
    for (var i = 0; i < fixed.blends.length; i++) {
      final f = fixed.blends[i];
      pass.setColorBlendEnable(f.blend.enabled, colorAttachmentIndex: i);
      if (f.equation case final e?) {
        pass.setColorBlendEquation(e, colorAttachmentIndex: i);
      }
    }
    void stage(gpu.Shader shader, String id, S2Resources res) {
      final info = p.shaders.index.shaders[id]!;
      for (final block in info.blocks) {
        pass.bindUniform(
          _uniformSlot(shader, block.name),
          block.name == 'BufferPulledMaterials'
              ? materials
              : _uniform(host, res.blocks[block.name], block.rows * 16),
        );
      }
      for (final name in info.storage.keys) {
        // `Raw<Name>` (pulled_program.dart), as the shader index lists them.
        final n = name.toLowerCase().replaceFirst('raw', '');
        final view = switch (n) {
          'pulledclusters' => clusters,
          'poolindices' => pool.indices,
          'pulledinstances' => instances,
          'pulledobjects' => objects,
          'pulledmaterials' => materials,
          _ when n.startsWith('pool') =>
            pool.streams.entries
                .firstWhere(
                  (e) => n == 'pool${e.key.replaceAll('_', '').toLowerCase()}',
                  orElse: () => throw StateError('$id: no pool stream $name'),
                )
                .value,
          _ => throw StateError('$id: unknown storage $name'),
        };
        pass.bindStorageBuffer(_bufferSlot(shader, name), view);
      }
      for (final t in info.textures) {
        final tex = b.arrays[t.name];
        if (tex == null) {
          throw StateError('$id: no array for ${t.name}');
        }
        pass.bindSeparateTexture(_textureSlot(shader, t.name), tex);
      }
      for (final (slot, compare) in info.samplers) {
        pass.bindSeparateSampler(
          _samplerSlot(shader, slot),
          _sampler(
            res.samplers[slot] ??
                (compare ? s2DefaultCompareSampler : s2DefaultSampler),
          ),
        );
      }
    }

    pass.bindVertexBuffer(_pulledVertexIds, slot: 0);
    stage(vs, d.vertex, d.vertexResources);
    if (d.pixel != null) stage(fs, d.pixel!, d.pixelResources);
    pass.draw(192, instanceCount: clusterCount);
  }
}
