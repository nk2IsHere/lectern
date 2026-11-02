// The glow pass's mask (REPORT-glow §5.1 S0) with S1's emissive term: an
// adaptation of flutter_scene 0.24.3's `renderObjectMask` /
// `_ObjectMaskEncoder` (lib/src/render/object_filter.dart, MIT, © 2023
// Brandon DeRosier), trimmed to what TtGlow uses (every layer, no filter) and
// with a per-item fragment: an item [GlowMaskEmissive] describes draws
// SceneGlow's emissive variants (ps 3949–3951), g = constant +
// emissive.r · I/2 (× the alpha factor); the rest draw their flat g.
// The encoder reproduces flutter_scene's own mask encoder, so it uses the
// engine members that one does (0.24.3 is pinned).
// ignore_for_file: invalid_use_of_internal_member
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/depth_raster.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/instance_packing.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_warm.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/uniform_slots.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/viewport_camera.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
import 'package:vector_math/vector_math.dart';

/// A material's SceneGlow emissive variant: g = [constant] + emissive.r ·
/// [emissiveScale], × ⌈sat(diffuse.a − 0.5)⌉ ([alphaTest]) or × diffuse.a
/// ([variableAlpha]); [diffuse] is needed for those two. Without an
/// [emissive] map it is SceneGlow's plain / ALPHA_TEST / VAR_ALPHA variant
/// (a white map with [emissiveScale] 0).
class GlowMaskEmissive {
  GlowMaskEmissive({
    this.emissive,
    required this.constant,
    required this.emissiveScale,
    this.diffuse,
    this.alphaTest = false,
    this.variableAlpha = false,
    this.uvXform,
    this.diffuseSampler,
  });

  /// The diffuse texture's sampler as the colour pass binds it (nearest,
  /// the T3Texture's own wrap): a flipbook's Move V takes its V past 1 and
  /// wraps (fx_mcFireLarge, repeat), where the default clamp read the
  /// strip's last row for whole faces.
  final gpu.SamplerOptions? diffuseSampler;

  /// The diffuse texture's UV keys (xy scale, zw move), as the colour pass
  /// samples it; null for none (1, 1, 0, 0).
  final Vector4? uvXform;
  final gpu.Texture? emissive;
  final gpu.Texture? diffuse;
  final double constant, emissiveScale;
  final bool alphaTest, variableAlpha;
}

/// The mask over [renderScene]: every included item writes its g over its own
/// depth, cut to its coverage; the nearest wins. Then the [translucent]
/// items (the alpha path's: not in S1's G-buffer, so they neither write
/// depth nor hide what is behind them) add theirs over that depth with no
/// depth write: SceneGlow blends with MAX [EXE 0x987920–0x987bd7], which
/// Flutter GPU lacks; `g + m − g·m` is exact over a pixel whose mask is 0
/// (or a glow of 0) and above MAX where two glows overlap (INFERRED close).
void renderGlowMask({
  required gpu.Texture target,
  required gpu.Texture depth,
  required Matrix4 cameraTransform,
  required Vector3 cameraPosition,
  required RenderScene renderScene,
  required TransientWriter transientsBuffer,
  required double Function(RenderItem item) glowOf,
  required GlowMaskEmissive? Function(RenderItem item) emissiveOf,
  required bool Function(RenderItem item) include,
  bool Function(RenderItem item)? translucent,
  bool Function(RenderItem item, Frustum frustum)? culled,
  required gpu.Shader emissiveShader,
  required gpu.Texture white,
  bool Function(Material material)? engineVertex,
}) {
  const raster = DepthRaster.standard;
  final commandBuffer = gpu.gpuContext.createCommandBuffer();
  final renderPass = commandBuffer.createRenderPass(
    gpu.RenderTarget.singleColor(
      gpu.ColorAttachment(texture: target, clearValue: Vector4.zero()),
      depthStencilAttachment: gpu.DepthStencilAttachment(
        texture: depth,
        depthClearValue: raster.clearDepth,
      ),
    ),
  );
  final encoder = _GlowMaskEncoder(
    renderPass,
    transientsBuffer,
    cameraTransform,
    cameraPosition,
    glowOf,
    emissiveOf,
    include,
    culled,
    emissiveShader,
    white,
    cullingFrustum(cameraTransform),
    engineVertex,
  );
  // A warm-up frame (flutter_scene P6) draws every item: a pipeline doesn't
  // depend on where the item is.
  void each(void Function(RenderItem) f) => PipelineWarm.active
      ? renderScene.items.forEach(f)
      : renderScene.cull(encoder.frustum, f);
  each(encoder.submit);
  if (translucent != null) {
    encoder.beginTranslucent(translucent);
    each(encoder.submit);
  }
  rendererSubmissions.submit(commandBuffer);
}

/// The mask as the exe draws it (REPORT-glow §1.4, §2.1): S1's G-buffer pass
/// writes alpha 0 on every G-buffer mesh, then the scene "Glow" pass draws
/// only the glow meshes over the G-buffer's depth (LESSEQUAL, no depth
/// write). [depth] is this frame's depth prepass (mcsm's occlusion pass draws
/// it for the opaque TtMesh items, the prepass the rest: hulls, other opaque
/// materials, as the exe's G-buffer holds them), loaded, with its
/// [depthCompare]; [target] is cleared to 0. Each glow item draws with the
/// occlusion pass's camera ([cameraTransform], [cameraPosition]) and no depth
/// offsets, so an opaque one finds its own depth there: [depthDrawn] must
/// accept every opaque glow item (drawn by that pass through the same vertex
/// stage), else nothing is drawn and this returns false (the caller draws
/// [renderGlowMask] instead). [warm]: a warm-up frame's pipelines only ([depth] cleared).
/// Opaque glow items overwrite (the last drawn wins where two meet at one
/// depth, as in [renderGlowMask]); the translucent ones blend as there.
bool renderGlowMaskOverDepth({
  required gpu.Texture target,
  required gpu.Texture depth,
  required gpu.CompareFunction depthCompare,
  required Matrix4 cameraTransform,
  required Vector3 cameraPosition,
  required RenderScene renderScene,
  required TransientWriter transientsBuffer,
  required double Function(RenderItem item) glowOf,
  required GlowMaskEmissive? Function(RenderItem item) emissiveOf,
  required bool Function(RenderItem item) include,
  required bool Function(RenderItem item) translucent,
  required bool Function(RenderItem item) depthDrawn,
  bool Function(RenderItem item, Frustum frustum)? culled,
  required gpu.Shader emissiveShader,
  required gpu.Texture white,
  bool Function(Material material)? engineVertex,
  bool warm = false,
}) {
  final frustum = cullingFrustum(cameraTransform);
  // As [renderGlowMask] takes them: an opaque item with a glow or an
  // emissive term, a translucent one only with an emissive term.
  bool emits(RenderItem item) {
    final e = emissiveOf(item);
    return e != null && (e.constant > 0 || e.emissiveScale > 0);
  }

  // The items to draw, before any pass opens: an opaque glow item whose
  // depth the prepass doesn't hold from the same vertex stage can't be
  // depth-tested against it.
  final opaque = <RenderItem>[], blended = <RenderItem>[];
  var ok = true;
  void take(RenderItem item) {
    if (!item.drawsColor) return;
    final t = translucent(item);
    if (!t && !include(item)) return;
    if (!warm && !(t ? emits(item) : glowOf(item) > 0 || emits(item))) return;
    if (!warm && (culled?.call(item, frustum) ?? false)) return;
    if (!t && !warm && !depthDrawn(item)) ok = false;
    (t ? blended : opaque).add(item);
  }

  if (warm) {
    renderScene.items.forEach(take);
  } else {
    renderScene.cull(frustum, take);
  }
  if (!ok) return false;
  final commandBuffer = gpu.gpuContext.createCommandBuffer();
  final renderPass = commandBuffer.createRenderPass(
    gpu.RenderTarget.singleColor(
      gpu.ColorAttachment(texture: target, clearValue: Vector4.zero()),
      depthStencilAttachment: gpu.DepthStencilAttachment(
        texture: depth,
        depthLoadAction: warm ? gpu.LoadAction.clear : gpu.LoadAction.load,
        depthStoreAction: gpu.StoreAction.dontCare,
      ),
    ),
  );
  final encoder = _GlowMaskEncoder(
    renderPass,
    transientsBuffer,
    cameraTransform,
    cameraPosition,
    glowOf,
    emissiveOf,
    include,
    null,
    emissiveShader,
    white,
    frustum,
    engineVertex,
    overDepth: depthCompare,
  );
  // Opaque glow items overwrite, as [renderGlowMask]'s nearest-wins does
  // where they meet at one depth (the last drawn wins); then the translucent
  // phase blends.
  for (final item in opaque) {
    warm ? encoder.warmOverDepth(item) : encoder.draw(item);
  }
  encoder.beginTranslucent(translucent, depthCompare: depthCompare);
  for (final item in blended) {
    warm ? encoder.warmOverDepth(item) : encoder.draw(item);
  }
  rendererSubmissions.submit(commandBuffer);
  return true;
}

class _GlowMaskEncoder {
  _GlowMaskEncoder(
    this._renderPass,
    this._transientsBuffer,
    this._cameraTransform,
    this._cameraPosition,
    this._glowOf,
    this._emissiveOf,
    this._include,
    this._culled,
    this._emissiveShader,
    this._white,
    this.frustum,
    this._engineVertex, {
    gpu.CompareFunction? overDepth,
  }) : _overDepth = overDepth != null {
    _renderPass.setDepthWriteEnable(overDepth == null);
    _renderPass.setColorBlendEnable(false);
    _renderPass.setDepthCompareOperation(
      overDepth ?? DepthRaster.standard.nearerOrEqual,
    );
    _renderPass.setCullMode(gpu.CullMode.backFace);
    _renderPass.setWindingOrder(gpu.WindingOrder.clockwise);
  }

  /// [renderGlowMaskOverDepth]: no depth offsets or bias (the occlusion
  /// pass's draws have none), every draw blended.
  final bool _overDepth;

  final gpu.RenderPass _renderPass;
  final TransientWriter _transientsBuffer;
  final Matrix4 _cameraTransform;
  final Vector3 _cameraPosition;
  final double Function(RenderItem item) _glowOf;
  final GlowMaskEmissive? Function(RenderItem item) _emissiveOf;
  final bool Function(RenderItem item) _include;
  final bool Function(RenderItem item, Frustum frustum)? _culled;
  final gpu.Shader _emissiveShader;
  final gpu.Texture _white;
  final Frustum frustum;

  /// Materials whose Vertex() moves no vertex: drawn through the geometry's
  /// engine vertex shader (the same position, no material block per draw).
  final bool Function(Material material)? _engineVertex;

  static final gpu.Shader _maskShader = baseShaderLibrary['MaskFragment']!;
  static final gpu.Shader _maskedMaskShader =
      baseShaderLibrary['MaskMaskedFragment']!;
  static final Vector4 _whiteColor = Vector4(1, 1, 1, 1);
  static final _nearest = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
  );

  gpu.RenderPipeline? _boundPipeline;

  /// The translucent phase's items (null: the opaque phase).
  bool Function(RenderItem item)? _translucent;

  /// The second phase: only [translucent] items with a glow, blended over
  /// the mask (`g + m − g·m`, MAX's stand-in), depth-tested, no depth
  /// write.
  void beginTranslucent(
    bool Function(RenderItem item) translucent, {
    gpu.CompareFunction? depthCompare,
  }) {
    _translucent = translucent;
    if (depthCompare != null) {
      _renderPass.setDepthCompareOperation(depthCompare);
    }
    _renderPass.setDepthWriteEnable(false);
    _renderPass.setColorBlendEnable(true);
    _renderPass.setColorBlendEquation(
      gpu.ColorBlendEquation(
        colorBlendOperation: gpu.BlendOperation.add,
        sourceColorBlendFactor: gpu.BlendFactor.one,
        destinationColorBlendFactor: gpu.BlendFactor.oneMinusSourceColor,
        alphaBlendOperation: gpu.BlendOperation.add,
        sourceAlphaBlendFactor: gpu.BlendFactor.one,
        destinationAlphaBlendFactor: gpu.BlendFactor.oneMinusSourceAlpha,
      ),
    );
  }

  // One draw's 4-float block, copied by the transient writer on emplace.
  static final _scratch = Float32List(8);
  static final _scratchBytes = ByteData.sublistView(_scratch);
  static final _scratch4Bytes = ByteData.sublistView(_scratch, 0, 4);

  void submit(RenderItem item) {
    if (!item.drawsColor) return;
    if (PipelineWarm.active) {
      _warm(item);
      return;
    }
    final translucent = _translucent;
    if (translucent == null) {
      if (!_include(item)) return;
    } else {
      if (!translucent(item)) return;
      final e = _emissiveOf(item);
      if (e == null || (e.constant <= 0 && e.emissiveScale <= 0)) return;
    }
    if (_culled?.call(item, frustum) ?? false) return;
    _draw(item, _emissiveOf(item));
  }

  /// [renderGlowMaskOverDepth]'s draw of a glow item (taken by the caller).
  void draw(RenderItem item) => _draw(item, _emissiveOf(item));

  /// [renderGlowMaskOverDepth]'s warm-up: each item through the fragment
  /// its glow would take, and once per vertex stage the emissive one.
  void warmOverDepth(RenderItem item) {
    final own = _emissiveOf(item);
    _draw(item, own);
    final engine = _engineVertex?.call(item.material) ?? false;
    final key = (
      true,
      item.geometry.vertexShader,
      engine ? null : item.material,
    );
    if (_warmed.add(key)) _draw(item, own ?? _warmEmissive);
  }

  /// A warm-up frame (flutter_scene P6): every item the phase takes, culled
  /// or not, and once per vertex stage the emissive fragment too (an update
  /// may give a set an emissive map, or move it to the alpha path, later).
  void _warm(RenderItem item) {
    final translucent = _translucent;
    if (!(translucent == null ? _include(item) : translucent(item))) return;
    final own = _emissiveOf(item);
    if (translucent == null || own != null) _draw(item, own);
    final engine = _engineVertex?.call(item.material) ?? false;
    final key = (
      translucent != null,
      item.geometry.vertexShader,
      engine ? null : item.material,
    );
    if (_warmed.add(key)) _draw(item, own ?? _warmEmissive);
  }

  final _warmed = <(bool, Object, Object?)>{};
  static final _warmEmissive = GlowMaskEmissive(constant: 0, emissiveScale: 0);

  void _draw(RenderItem item, GlowMaskEmissive? emissive) {
    final geometry = item.geometry;
    item.applyJointsTexture(geometry);
    item.applyMorphWeights(geometry);
    // The full vertex stage throughout, as TtGlow's mask always drew
    // (`fullVertex`): the colour pass's depth, and the varyings the masked
    // and emissive fragments read. A material whose Vertex() moves no vertex
    // draws through the geometry's own (the same position and varyings).
    final materialVertex = _engineVertex?.call(item.material) ?? false
        ? null
        : item.material.materialVertexShader(geometry.materialVertexVariant);
    final activeVertex = materialVertex ?? geometry.vertexShader;
    final attributes = item.material.vertexAttributesFor(materialVertex);
    geometry.useVertexAttributes(attributes);
    final masked = emissive == null && item.material.depthAlphaMasked;
    final fragmentShader = emissive != null
        ? _emissiveShader
        : masked
        ? _maskedMaskShader
        : _maskShader;
    final pipeline = resolvePipeline(
      activeVertex,
      fragmentShader,
      vertexLayout: geometry.instancedVertexLayoutFor(null, attributes),
    );
    // The bindings are cleared only for a new pipeline (as flutter_scene's
    // shadow encoder does): a draw with the same one rebinds every slot its
    // shaders have.
    if (!identical(_boundPipeline, pipeline)) {
      _renderPass.clearBindings();
      _renderPass.bindPipeline(pipeline);
      _boundPipeline = pipeline;
    }
    _renderPass.setPrimitiveType(geometry.primitiveType);
    _renderPass.setCullMode(
      geometry.isDoubleSided ? gpu.CullMode.none : item.material.renderCullMode,
    );
    if (emissive != null) {
      final info = _scratch
        ..[0] = emissive.constant
        ..[1] = emissive.emissiveScale
        ..[2] = emissive.alphaTest
            ? 1
            : emissive.variableAlpha
            ? 2
            : 0
        ..[3] = 0;
      final uv = emissive.uvXform;
      info
        ..[4] = uv?.x ?? 1
        ..[5] = uv?.y ?? 1
        ..[6] = uv?.z ?? 0
        ..[7] = uv?.w ?? 0;
      _renderPass.bindUniform(
        fragmentShader.cachedUniformSlot('GlowEmissiveInfo'),
        _transientsBuffer.emplace(_scratchBytes),
      );
      _renderPass.bindTexture(
        fragmentShader.cachedUniformSlot('emissive_map'),
        emissive.emissive ?? _white,
        sampler: _nearest,
      );
      _renderPass.bindTexture(
        fragmentShader.cachedUniformSlot('diffuse_map'),
        emissive.diffuse ?? _white,
        sampler: emissive.diffuseSampler ?? _nearest,
      );
    } else {
      final g = _glowOf(item);
      _scratch
        ..[0] = g
        ..[1] = g
        ..[2] = g
        ..[3] = g == 0 ? 1.0 : g;
      _renderPass.bindUniform(
        fragmentShader.cachedUniformSlot(masked ? 'MaskColor' : 'MaskInfo'),
        _transientsBuffer.emplace(_scratch4Bytes),
      );
      if (masked) {
        item.material.bindDepthAlphaMask(
          _renderPass,
          fragmentShader,
          _transientsBuffer,
        );
      }
    }
    if (_overDepth) {
      clearCurrentDrawDepthOffset();
    } else {
      setCurrentDrawDepthOffset(
        DepthRaster.standard,
        item.material.depthLayer,
        item.material.tieBreakRank,
      );
    }

    void bindDraw(Matrix4 worldTransform) {
      geometry.bind(
        _renderPass,
        _transientsBuffer,
        worldTransform,
        _cameraTransform,
        _cameraPosition,
        shaderOverride: materialVertex,
        depthBias: _overDepth ? 0.0 : item.material.depthBias,
      );
      if (materialVertex != null) {
        item.material.bindVertexStage(
          _renderPass,
          materialVertex,
          _transientsBuffer,
        );
      }
    }

    final dataSlot =
        geometry.instancedVertexLayout != null &&
            geometry.bindsModelTransformInstance
        ? geometry.vertexStreamCount
        : null;
    final instances = item.instanceTransforms;
    if (instances != null) {
      if (dataSlot != null) {
        bindDraw(item.worldTransform);
        final packed = packInstanceData(
          item.worldTransform,
          instances,
          item.instanceColors ??
              List.filled(instances.length, _whiteColor, growable: false),
          nodeWindingFlipped: item.windingFlipped,
          scratch: transientInstancePackingScratch,
        );
        transientInstancePackingScratch.releaseSingleBatch();
        if (packed.ccwCount > 0) {
          bindInstanceData(_renderPass, packed.ccw, slot: dataSlot);
          _renderPass.setWindingOrder(gpu.WindingOrder.clockwise);
          geometry.draw(_renderPass, instanceCount: packed.ccwCount);
        }
        if (packed.cwCount > 0) {
          bindInstanceData(_renderPass, packed.cw, slot: dataSlot);
          _renderPass.setWindingOrder(gpu.WindingOrder.counterClockwise);
          geometry.draw(_renderPass, instanceCount: packed.cwCount);
        }
        return;
      }
      if (geometry.instancedVertexLayout == null) {
        for (final instanceTransform in instances) {
          bindDraw(item.worldTransform * instanceTransform);
          final flip =
              item.windingFlipped != (instanceTransform.determinant() < 0);
          _renderPass.setWindingOrder(
            flip
                ? gpu.WindingOrder.counterClockwise
                : gpu.WindingOrder.clockwise,
          );
          geometry.draw(_renderPass);
        }
        return;
      }
      bindDraw(item.worldTransform);
      final packed = packInstanceTransforms(
        item.worldTransform,
        instances,
        nodeWindingFlipped: item.windingFlipped,
        scratch: transientInstancePackingScratch,
      );
      if (packed.ccwCount > 0) {
        bindInstanceTransforms(_renderPass, packed.ccw);
        _renderPass.setWindingOrder(gpu.WindingOrder.clockwise);
        geometry.draw(_renderPass, instanceCount: packed.ccwCount);
      }
      if (packed.cwCount > 0) {
        bindInstanceTransforms(_renderPass, packed.cw);
        _renderPass.setWindingOrder(gpu.WindingOrder.counterClockwise);
        geometry.draw(_renderPass, instanceCount: packed.cwCount);
      }
      return;
    }

    bindDraw(item.worldTransform);
    if (dataSlot != null) {
      bindSingleInstanceData(_renderPass, item.worldTransform, slot: dataSlot);
    } else if (geometry.instancedVertexLayout != null &&
        geometry.bindsModelTransformInstance) {
      bindSingleInstanceTransform(_renderPass, item.worldTransform);
    }
    _renderPass.setWindingOrder(
      item.windingFlipped
          ? gpu.WindingOrder.counterClockwise
          : gpu.WindingOrder.clockwise,
    );
    geometry.draw(_renderPass);
  }
}
