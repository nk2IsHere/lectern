// perf3: instanced TtMesh draws in the colour pass (spec
// docs/superpowers/specs/2026-10-27-perf3-gbuffer-instancing-design.md §4),
// through flutter_scene P38's OpaqueInstancer.
//
// Every TtMesh draw has its own material instance (its agent's light slots,
// SH, shadow terms…), so flutter_scene's batching (one material, many
// transforms) never merges two. Draws whose geometry, textures, samplers,
// pipeline, culling, winding and depth offsets agree differ only in their
// constant blocks and their transform or skeleton; the instanced TtMesh
// stages (instanced_tt_mesh_source.dart: the emitted stages with
// `material_params` picked from an array of up to 8 blocks by the instance)
// draw up to 8 of them at once: each instance's block, its world transform
// (unskinned) or its skin's base in the frame's joint pool (skinned).
// ignore_for_file: invalid_use_of_internal_member, implementation_imports
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/src/geometry/geometry.dart'
    show bindUnskinnedFrameInfo, kSkinnedVertexBuffer;
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:flutter_scene/src/light.dart' show Lighting;
import 'package:flutter_scene/src/material/engine_lighting.dart'
    show EngineLightingUniforms;
import 'package:flutter_scene/src/render/frame_transients.dart'
    show TransientWriter, instanceTransients;
import 'package:flutter_scene/src/render/instance_batching.dart'
    show OpaqueInstancer, OpaqueRunContext;
import 'package:flutter_scene/src/render/mesh_draw_selection.dart'
    show hasMeshDrawSelector;
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
import 'package:flutter_scene/src/render/uniform_slots.dart';
import 'package:flutter_scene/src/scene_encoder.dart'
    show SceneEncoder, drawOrRejectPipeline, resolvePipeline;
import 'package:vector_math/vector_math.dart';

import 'instanced_tt_mesh_source.dart' show ttMeshInstanceBlocks;
import 'materials.dart';

/// The colour pass's TtMesh instancer (installed as
/// `SceneEncoder.opaqueInstancer` by [TtMeshInstancer.install]).
class TtMeshInstancer implements OpaqueInstancer {
  TtMeshInstancer._(this._fragment, this._unskinned, this._skinned);

  /// Loads the instanced stages and installs the instancer where the
  /// backend binds a uniform block as one buffer (Metal, Vulkan; the array
  /// of blocks would pass GLES's per-member uniform limit). Once per run.
  static Future<void> install() async {
    if (_installing != null) return _installing;
    return _installing = () async {
      if (!gpu.mcsmUniformArraysInBlocks) {
        note = 'not on this backend (uniform blocks set member by member)';
        return;
      }
      final shaders = await ttMeshInstancedShaders();
      if (shaders == null) {
        note = 'no tt_mesh_instanced shader bundle';
        return;
      }
      note = 'installed';
      final (f, u, s) = shaders;
      SceneEncoder.opaqueInstancer = instance = TtMeshInstancer._(f, u, s);
    }();
  }

  static Future<void>? _installing;

  /// The installed instancer, if any, and why not (the run log).
  static TtMeshInstancer? instance;
  static String note = 'not installed';

  /// The player's `--instancing` (off by default: measured, the colour
  /// pass's instanced draws cost more than the draws they replace).
  static bool enabled = false;

  final gpu.Shader _fragment, _unskinned, _skinned;

  /// Instanced draws and the instances they drew (the run log).
  int draws = 0, instances = 0;

  static const _skinLayoutBuffer = VertexBufferDescriptor(
    strideInBytes: 16,
    stepMode: gpu.VertexStepMode.instance,
    attributes: [
      VertexAttributeDescriptor(
        name: 'instance_skin',
        format: gpu.VertexFormat.float32x4,
      ),
    ],
  );
  static final _skinnedLayout = VertexLayoutDescriptor(
    buffers: [kSkinnedVertexBuffer, _skinLayoutBuffer],
  );

  /// Every distinct key seen, canonical (dropped when it grows large).
  final _keys = <_RunKey, _RunKey>{};

  /// Each item's last key and what it was computed from.
  final _cache = Expando<_ItemKey>('TtMesh instancing key');

  @override
  void beginPass() {
    if (_keys.length > 4096) _keys.clear();
    // This pass's skins claim joint-pool places of their own (a look without
    // shadows has no render that starts them).
    JointPool.instance.beginRender();
  }

  /// The fewest draws a run merges (perf3, measured: shorter runs cost more
  /// through the instanced path than as single draws).
  static int minRunDefault = 4;

  @override
  int get minRun => minRunDefault;

  /// Why TtMesh draws didn't take a key, counted (the run log).
  final rejected = <String, int>{};
  Object? _no(String why) {
    rejected[why] = (rejected[why] ?? 0) + 1;
    return null;
  }

  @override
  Object? keyOf(
    RenderItem item,
    Geometry geometry,
    Material material,
    Object pipeline,
  ) {
    if (!enabled) return null;
    // A skinned draw needs its skin's place in the joint pool this render.
    final pooled =
        geometry is SkinnedGeometry && (item.skin?.claimPoolBase() ?? -1) >= 0;
    final c = _cache[item];
    if (c != null &&
        identical(c.material, material) &&
        identical(c.geometry, geometry) &&
        identical(c.pipeline, pipeline) &&
        material is PreprocessedMaterial &&
        c.samplerRevision == material.parameters.samplerRevision &&
        c.flipped == item.windingFor(geometry) &&
        c.renderOrder == item.renderOrder &&
        c.cull == material.renderCullMode &&
        c.depthLayer == material.depthLayer &&
        c.tieBreak == material.tieBreakRank &&
        c.depthBias == material.depthBias &&
        c.pooled == pooled &&
        identical(c.morph, item.morphWeights) &&
        identical(c.instances, item.instanceTransforms)) {
      return c.key;
    }
    final key = _keyOf(item, geometry, material, pipeline, pooled);
    if (material is PreprocessedMaterial) {
      _cache[item] = _ItemKey(
        material,
        geometry,
        pipeline,
        material.parameters.samplerRevision,
        item.windingFor(geometry),
        item.renderOrder,
        material.renderCullMode,
        material.depthLayer,
        material.tieBreakRank,
        material.depthBias,
        pooled,
        item.morphWeights,
        item.instanceTransforms,
        key,
      );
    }
    return key;
  }

  Object? _keyOf(
    RenderItem item,
    Geometry geometry,
    Material material,
    Object pipeline,
    bool pooled,
  ) {
    if (material is! PreprocessedMaterial) return _no('not an fmat');
    if (!isTtMeshMaterial(material)) return _no('not TtMesh');
    if (!material.isOpaque()) return null;
    if (item.instanceTransforms != null ||
        hasMeshDrawSelector(item) ||
        item.morphWeights != null) {
      return _no('instances, selector or morph');
    }
    final schema = material.vertexAttributesFor(
      material.materialVertexShader(geometry.materialVertexVariant),
    );
    // Custom vertex attributes would need their own streams per instance.
    if (schema != null && schema.attributes.isNotEmpty) {
      return _no('custom attributes');
    }
    if (geometry.hasCustomAttributes) return _no('custom streams');
    final bool skinned;
    if (geometry is SkinnedGeometry) {
      if (!pooled) return _no('skin not in the pool');
      if (geometry.vertexStreamCount != 1) return _no('skinned streams');
      skinned = true;
    } else if (geometry is UnskinnedGeometry &&
        geometry.morphTargets == null &&
        geometry.bindsModelTransformInstance &&
        material.instanceAttributes == null) {
      skinned = false;
    } else {
      return _no('geometry ${geometry.runtimeType}');
    }
    final p = material.parameters;
    final textures = <Object>[];
    for (final name in p.samplerNames) {
      final (t, s) = p.resolvedSampler(name);
      // Samplers by value: each material holds its own options objects.
      textures
        ..add(t)
        ..add(
          s.minFilter.index |
              s.magFilter.index << 2 |
              s.mipFilter.index << 4 |
              s.widthAddressMode.index << 6 |
              s.heightAddressMode.index << 9 |
              s.maxAnisotropy << 12,
        );
    }
    final key = _RunKey(
      geometry,
      pipeline,
      skinned,
      material.renderCullMode,
      item.windingFor(geometry),
      item.renderOrder,
      material.depthLayer,
      material.tieBreakRank,
      material.depthBias,
      p.rawBlock.lengthInBytes,
      textures,
    );
    return _keys.putIfAbsent(key, () => key);
  }

  @override
  void encode(OpaqueRunContext context, List<RenderItem> items) {
    final pass = context.renderPass as gpu.RenderPass;
    final transients = context.transients as TransientWriter;
    final lighting = context.lighting as Lighting;
    final camera = context.cameraTransform as Matrix4;
    final eye = context.cameraPosition as Vector3;
    final geometry = context.geometry;
    final first = context.material as PreprocessedMaterial;
    final skinned = geometry is SkinnedGeometry;
    final vs = skinned ? _skinned : _unskinned;
    final schema = first.vertexAttributesFor(
      first.materialVertexShader(geometry.materialVertexVariant),
    );
    geometry.useVertexAttributes(schema);
    final pipeline = resolvePipeline(
      vs,
      _fragment,
      vertexLayout: skinned
          ? _skinnedLayout
          : geometry.instancedVertexLayoutFor(null, schema),
    );
    final flipped = items.first.windingFor(geometry);
    final blockBytes = first.parameters.rawBlock.lengthInBytes;
    final blocks = Uint8List(blockBytes * ttMeshInstanceBlocks);
    final blockView = ByteData.sublistView(blocks);
    for (var start = 0; start < items.length; start += ttMeshInstanceBlocks) {
      final end = start + ttMeshInstanceBlocks < items.length
          ? start + ttMeshInstanceBlocks
          : items.length;
      final n = end - start;
      pass
        ..clearBindings()
        ..bindPipeline(pipeline)
        ..setCullMode(first.renderCullMode)
        ..setWindingOrder(
          flipped
              ? gpu.WindingOrder.counterClockwise
              : gpu.WindingOrder.clockwise,
        )
        ..setPrimitiveType(geometry.primitiveType);
      EngineLightingUniforms.invalidateBindMemo();
      context.applyDepthOffset(first);
      // Each instance's constant block, in the order the instances draw.
      for (var i = 0; i < n; i++) {
        final m = items[start + i].material as PreprocessedMaterial;
        final raw = m.parameters.rawBlock;
        blocks.setRange(
          i * blockBytes,
          (i + 1) * blockBytes,
          raw.buffer.asUint8List(raw.offsetInBytes, blockBytes),
        );
      }
      if (skinned) {
        final pool = JointPool.instance;
        final bases = Float32List(4 * n);
        for (var i = 0; i < n; i++) {
          bases[4 * i] = items[start + i].skin!.poolBase.toDouble();
        }
        geometry
          ..setJointsTexture(pool.texture, pool.edge)
          ..bind(
            pass,
            transients,
            Matrix4.identity(),
            camera,
            eye,
            shaderOverride: vs,
            depthBias: first.depthBias,
          );
        pass.bindVertexBuffer(
          instanceTransients.emplace(ByteData.sublistView(bases)),
          slot: geometry.vertexStreamCount,
        );
      } else {
        geometry.bindGeometryBuffers(pass);
        bindUnskinnedFrameInfo(
          pass,
          transients,
          vs,
          camera,
          eye,
          depthBias: first.depthBias,
        );
        // The world transform and a white colour per instance, as a single
        // draw's one-element buffer holds them.
        final records = Float32List(20 * n);
        for (var i = 0; i < n; i++) {
          records
            ..setAll(20 * i, items[start + i].worldTransform.storage)
            ..fillRange(20 * i + 16, 20 * i + 20, 1.0);
        }
        pass.bindVertexBuffer(
          instanceTransients.emplace(ByteData.sublistView(records)),
          slot: geometry.vertexStreamCount,
        );
      }
      final blocksView = transients.emplace(blockView);
      pass
        ..bindUniform(vs.cachedUniformSlot('TtMeshInstances'), blocksView)
        ..bindUniform(
          _fragment.cachedUniformSlot('TtMeshInstances'),
          blocksView,
        )
        ..bindUniform(
          vs.cachedUniformSlot('VertexKeepAlive'),
          transients.emplace(_zero),
        )
        ..bindUniform(
          _fragment.cachedUniformSlot('FragmentKeepAlive'),
          transients.emplace(_zero),
        );
      EngineLightingUniforms.bindViewInfo(
        pass,
        _fragment,
        transients,
        lighting,
      );
      final p = first.parameters;
      for (final name in p.samplerNames) {
        p.bindSampler(pass, _fragment.cachedUniformSlot(name), name);
      }
      drawOrRejectPipeline(pass, geometry, pipeline, instanceCount: n);
      draws++;
      instances += n;
    }
  }

  static final _zero = ByteData(16);
}

/// What draws must share to merge (compared by value, then canonical per
/// pass). Not the items' punctual-light slices: TtMesh is unlit and lights
/// from its own constants, which differ per instance anyway.
class _RunKey {
  _RunKey(
    this.geometry,
    this.pipeline,
    this.skinned,
    this.cull,
    this.flipped,
    this.renderOrder,
    this.depthLayer,
    this.tieBreak,
    this.depthBias,
    this.blockBytes,
    this.textures,
  ) : hashCode = Object.hash(
        identityHashCode(geometry),
        identityHashCode(pipeline),
        skinned,
        cull,
        flipped,
        renderOrder,
        depthLayer,
        tieBreak,
        depthBias,
        blockBytes,
        Object.hashAll([
          for (final t in textures) t is int ? t : identityHashCode(t),
        ]),
      );
  final Object geometry, pipeline;
  final bool skinned, flipped;
  final gpu.CullMode cull;
  final double renderOrder, depthBias;
  final int depthLayer, tieBreak;
  final int blockBytes;
  final List<Object> textures;
  @override
  final int hashCode;

  @override
  bool operator ==(Object other) {
    if (other is! _RunKey ||
        other.hashCode != hashCode ||
        !identical(other.geometry, geometry) ||
        !identical(other.pipeline, pipeline) ||
        other.skinned != skinned ||
        other.cull != cull ||
        other.flipped != flipped ||
        other.renderOrder != renderOrder ||
        other.depthLayer != depthLayer ||
        other.tieBreak != tieBreak ||
        other.depthBias != depthBias ||
        other.blockBytes != blockBytes ||
        other.textures.length != textures.length) {
      return false;
    }
    for (var i = 0; i < textures.length; i++) {
      final a = other.textures[i], b = textures[i];
      if (a is int ? a != b : !identical(a, b)) return false;
    }
    return true;
  }
}

/// An item's cached key and what it was computed from.
class _ItemKey {
  _ItemKey(
    this.material,
    this.geometry,
    this.pipeline,
    this.samplerRevision,
    this.flipped,
    this.renderOrder,
    this.cull,
    this.depthLayer,
    this.tieBreak,
    this.depthBias,
    this.pooled,
    this.morph,
    this.instances,
    this.key,
  );
  final Object material, geometry, pipeline;
  final int samplerRevision, depthLayer, tieBreak;
  final bool flipped, pooled;
  final double renderOrder, depthBias;
  final gpu.CullMode cull;
  final Object? morph, instances, key;
}
