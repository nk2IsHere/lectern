// The occlusion pass swaps TtMesh's shadow depth surface through
// flutter_scene's internals (0.24.3 is pinned), as materials.dart does.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
// Per-caster shadow maps reuse flutter_scene's own shadow-map encoder and
// frame transients (0.24.3 is pinned; research/2026-10-10/sp3e2/
// REPORT-shadow-feasibility.md §1c).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat_ast.dart' show DepthSurfaceKind;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show
        GpuWriteHazards,
        TransientWriter,
        instanceTransients,
        rendererSubmissions,
        uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart'
    show RenderItem, RenderScene;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_warm.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_stats.dart'
    show activeRenderCounters;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/shadow_encoder.dart'
    show ShadowCasterFilter, ShadowEncoder, shadowCasterAccepted;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/uniform_slots.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/depth_raster.dart'
    show clearCurrentDrawDepthOffset;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/instance_packing.dart'
    show kInstanceRecordFloats, packSingleInstanceData;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/mesh_draw_selection.dart'
    show hasMeshDrawSelector;
// ignore: implementation_imports
import 'package:flutter_scene/src/geometry/geometry.dart'
    show kSkinnedVertexBuffer;
// ignore: implementation_imports
import 'package:flutter_scene/src/material/vertex_attributes.dart'
    show VertexAttributeSchema;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart'
    show cachedRenderPipeline, drawOrRejectPipeline, resolvePipeline;
// ignore: implementation_imports
import 'package:flutter_scene/src/shader_uniform_bindings.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

import 'agent_bounds.dart';
import 'materials.dart';
import 'shared_targets.dart';

part 'retained_occlusion.dart';
part 'shadow_instancing.dart';

/// A receiving TtMesh material and its static shadow constants: which
/// shadow lights it receives ([lightMask], bit k = [TtShadows]' light k)
/// and which projectors ([goboMask], bit i = [TtShadows]' projector i).
class _Receiver {
  _Receiver(
    this.agent,
    this.material,
    this.doublesided,
    this.intensity, {
    this.lightMask = 1,
    this.goboMask = 0,
  });
  final String agent;
  final PreprocessedMaterial material;
  final double doublesided, intensity;
  final int lightMask;
  final int goboMask;
  bool get shadowLight => lightMask != 0;
}

/// One shadow light of the scene with its casters (Cast Shadow and the
/// cast-group test against it, 0x680450 → 0x6a7100): a type-3 light draws a
/// map per caster (0x681a00), a type-9 light its cascades, each holding
/// every caster (0x6819a0 → 0x681250).
class _ShadowLight {
  _ShadowLight(this.light, this.casters);
  final TtLight light;
  final List<AgentBody> casters;
  bool get cascaded => light.type == 9;
}

/// A type-5 projector (Gobo Shadows) drawn into the occlusion buffer.
class _Gobo {
  _Gobo(this.light, {required this.afterShadow});
  final TtLight light;

  /// Whether it follows the shadow light in the scene's light list (its
  /// apply pass runs later and its RGB wins).
  final bool afterShadow;
}

/// S1's per-caster shadow maps (research/2026-10-10/sp3e2/
/// REPORT-shadows-specular.md §1a–1b): for the type-3 light, one 1024²
/// orthographic depth map per caster, fitted to that caster's box, rendered
/// into a tile of an r32Float atlas between `Scene.update` and
/// `Scene.render`. [info] holds each caster's flutter_scene world → (tile u,
/// tile v, light depth − bias′) rows plus its tile, and the render camera.
///
/// Receivers don't sample the maps themselves: as the exe does, the
/// occlusion is computed per screen pixel into an occlusion buffer (RT10:
/// the G-buffer and the per-caster apply passes; here one forward pass of
/// the opaque TtMesh surfaces, `tt_shadow_occlusion.frag`), blurred by
/// FX_OcclusionFilter (post pass 22: `tt_shadow_filter.frag`, horizontal then
/// vertical), and read back by each receiver at its own pixel.
class TtShadows {
  TtShadows(
    this.light,
    Iterable<(String, Node, List<MeshBounds>)> casters, {
    Set<Node> agentNodes = const {},
    Vector3 Function(String agent)? scaleOf,
    this.warn,
    AgentBounds? bounds,
    List<(TtLight, Iterable<(String, Node, List<MeshBounds>)>)> more = const [],
  }) : _ownsBounds = bounds == null,
       bounds =
           bounds ??
           AgentBounds(
             {
               for (final c in [...casters, for (final (_, cs) in more) ...cs])
                 c.$1: c,
             }.values,
             agentNodes: agentNodes,
             scaleOf: scaleOf,
           ),
       _ring = [
         for (var i = 0; i < 3; i++)
           gpu.gpuContext.createTexture(
             gpu.StorageMode.hostVisible,
             4,
             infoRows,
             format: gpu.PixelFormat.r32g32b32a32Float,
           ),
       ],
       _tileRing = [for (var i = 0; i < 3; i++) _newTileTexture()] {
    List<AgentBody> bodies(Iterable<(String, Node, List<MeshBounds>)> cs) => [
      for (final (a, _, _) in cs)
        this.bounds.byAgent[a] ??
            (throw ArgumentError('caster $a has no body in the bounds')),
    ];
    _casters.addAll(bodies(casters));
    _lights.add(_ShadowLight(light, _casters));
    for (final (l, cs) in more) {
      if (_lights.length == maxLights) {
        warn?.call(
          'look: more than $maxLights shadow lights; ${l.name} is not drawn',
        );
        continue;
      }
      _lights.add(_ShadowLight(l, bodies(cs)));
    }
  }

  /// The scene's shadow lights: [light] first, then the others given
  /// (`more`), each with its casters.
  final _lights = <_ShadowLight>[];

  /// Whether an agent casts into a light's maps this frame (its current
  /// `Cast Shadow` and cast group, [castsFor]): chores key `Cast Shadow`
  /// (Ep108's `amb_leapOverMoat_1` turns Em's and Nell's off from 6.0 to
  /// 9.5 s), and the caster lists are built once. Null: every listed agent.
  bool Function(String agent, TtLight light)? castNow;

  /// The most shadow lights drawn (tt_shadow_info's light rows; the
  /// receivers' light bits 8..19 of `shadow_screen.w`). Ep106
  /// creepyMansionBasement has the most: 10 type-3 lights.
  static const maxLights = 12;

  /// The shadow lights [look]'s material in light group [group] receives
  /// (bit k = light k, [receivesFor]).
  int lightMaskFor(AgentLook look, String group) {
    var mask = 0;
    for (final (k, s) in _lights.indexed) {
      if (receivesFor(look, s.light, group)) mask |= 1 << k;
    }
    return mask;
  }

  /// The agents' render items and per-frame boxes (shared with the look's
  /// view culling; owned here when none was given).
  final AgentBounds bounds;
  final bool _ownsBounds;

  /// The map size (S2 §1a: 1024 at quality level 0).
  static const tile = 1024;

  /// The atlas layout, [cols] × [rows] tiles. The exe has no caster cap
  /// (0x680450 takes every Cast Shadow entry of the frame's render list) and
  /// renders each caster's 1024² map into one shared render target (0x681a00:
  /// target 0x2f/0x30 from 0x65fc20; 512² at Render Quality level 1), then
  /// applies it before the next caster's map. The port keeps every
  /// map of the frame for one occlusion pass, in an atlas sized to the
  /// casters in view: [minGrid]² for up to 9, else ⌈√n⌉ columns and as many
  /// rows as needed, up to [maxGrid]². It grows at once and shrinks once a
  /// smaller layout has sufficed for [shrinkAfter] drawn frames, so a crowd
  /// shot's atlas (Ep102 magnusInterior's Death Bowl: 21 casters, 5 × 5
  /// tiles, 100 MB) goes when the shot ends. Until 2026-10-21 the atlas held
  /// 3×3 and casters past the ninth were dropped in list order, so in a crowd
  /// a griefer's shadow went and came as others entered the frame (run
  /// 20261021-173527 dump 13 at 1060.00 s: Olivia, Lukas and Nohr took the
  /// slots of MaleGriefer09/10 and FemaleGriefer09); until 2026-10-22 it was
  /// square and never shrank. Each tile's map and sampling are the same in
  /// any layout (texel-centre reads, nearest).
  static const minGrid = 3, maxGrid = 8;

  /// Drawn frames a smaller layout must suffice before the atlas shrinks.
  static const shrinkAfter = 120;

  /// The most casters drawn ([maxGrid]²; tt_shadow_info's caster rows).
  static const maxCasters = maxGrid * maxGrid;
  int _cols = minGrid, _tileRows = minGrid;
  int get cols => _cols;
  int get rows => _tileRows;
  var _smallerFor = 0;

  /// The layout for [casters] maps: (columns, rows).
  static (int, int) layoutFor(int casters) {
    if (casters <= minGrid * minGrid) return (minGrid, minGrid);
    final n = math.min(casters, maxCasters);
    var c = minGrid;
    while (c * c < n) {
      c++;
    }
    return (c, (n + c - 1) ~/ c);
  }

  static gpu.Texture _atlasTexture(int cols, int rows) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        cols * tile,
        rows * tile,
        format: gpu.PixelFormat.r32Float,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );

  static gpu.Texture _depthTexture(int cols, int rows) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        cols * tile,
        rows * tile,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      );

  /// Sizes the atlas for this frame's [casters] maps.
  void _layout(int casters) {
    _layoutFrame++;
    if (_spareAtlases.isNotEmpty) _dropSpares();
    final (c, r) = layoutFor(casters);
    if (c == _cols && r == _tileRows) {
      _smallerFor = 0;
      return;
    }
    // A smaller layout: the larger atlas still holds every map (tile i at
    // (i % cols, i ~/ cols)); keep it a while (no churn at a shot's edge).
    if (math.min(casters, maxCasters) <= _cols * _tileRows &&
        ++_smallerFor < shrinkAfter) {
      return;
    }
    _smallerFor = 0;
    _cols = c;
    _tileRows = r;
    if (_atlas != null) _allocate();
  }

  /// The layouts the atlas has had (made or changed; the run log's summary),
  /// the last 16, and the largest number of tiles.
  final layouts = <String>[];
  var largestTiles = 0;

  /// Atlases of earlier layouts by (columns, rows), with the frame each was
  /// put aside: a layout that comes back within [spareFrames] takes its
  /// atlas again (perf4: TownFairHall's crowd moves between 7×7, 6×6 and
  /// 7×6 every few seconds, and each change made a new 150–200 MB atlas;
  /// GPU memory goes only when the Dart object is collected, so it piled up
  /// between collections). At most [maxSpares] are kept. Every frame that
  /// reads the atlas clears it first (the pass opens with the first map
  /// drawn; a frame with none reads no caster row), so an atlas taken again
  /// draws as a new one.
  final _spareAtlases = <(int, int), (gpu.Texture, int)>{};
  (int, int)? _atlasSize;
  var _layoutFrame = 0;
  static const spareFrames = 600, maxSpares = 2;

  void _dropSpares() {
    _spareAtlases.removeWhere((_, v) => _layoutFrame - v.$2 > spareFrames);
  }

  void _allocate() {
    if ((_atlas, _atlasSize) case (final old?, final size?)) {
      _spareAtlases[size] = (old, _layoutFrame);
      if (_spareAtlases.length > maxSpares) {
        (int, int)? oldest;
        var at = 0;
        _spareAtlases.forEach((k, v) {
          if (oldest == null || v.$2 < at) {
            oldest = k;
            at = v.$2;
          }
        });
        _spareAtlases.remove(oldest);
      }
    }
    final size = (_cols, _tileRows);
    _atlas = _spareAtlases.remove(size)?.$1 ?? _atlasTexture(_cols, _tileRows);
    _atlasSize = size;
    _depth = _depthTexture(_cols, _tileRows);
    if (layouts.length == 16) layouts.removeAt(0);
    layouts.add('$_cols×$_tileRows');
    largestTiles = math.max(largestTiles, _cols * _tileRows);
  }

  /// B = Scale(s, s, 1) of the sample matrix: the map fills texels
  /// [1, 1023)² (the viewport's 1-texel gutter, sp3e3 Q4), sampled over
  /// [0, s] (S2 §1a step 5).
  static const gutterScale = 1022 / 1024;

  final TtLight light;

  final void Function(String)? warn;
  final _warnedDegenerate = <String>{};
  final _casters = <AgentBody>[];

  /// The geometry of triangle sets without CastShadows (mFlags 0x100): a
  /// caster's pass skips them (0x6a3cfa..0x6a3d8a adds a set to the caster
  /// step only with the object's Cast Shadow and the set's 0x100). The
  /// geometry, not the material: a material swap keeps it.
  final nonCasting = Set<Object>.identity();
  final _receivers = <_Receiver>[];
  Vector4? _lastShadow;
  Vector3? _lastToward;

  /// The maps' atlas, made when the first map is drawn: a scene host that
  /// is preloaded, or never has a caster in view, holds none (36 MB at
  /// 3 × 3). Until then a placeholder stands in; no caster row reads it.
  gpu.Texture get atlas => _atlas ?? Material.whitePlaceholder(null);
  gpu.Texture? _atlas;
  gpu.Texture? _depth;
  final List<gpu.Texture> _ring;
  var _cursor = 0;

  // Per [_ring] slot, the newest submission when the ring moved past it (the
  // last that may read the slot's rows, tiles and retained draws' buffer).
  final List<int> _ringReadThrough = [];

  /// The apply passes' screen tiles (shadow_tiles.dart; 0x989bc0 …
  /// 0x6804e0): per map row, 20 × 10 cells of two texels, the cell's
  /// rectangle (u0, v0, u1, v1; empty when the map has no quad there) and
  /// the quad's depth max(cell min, a). One per [_ring] slot.
  final List<gpu.Texture> _tileRing;
  static const tileTexels = 2 * tileColumns * tileRows;
  final _tiles = Float32List(4 * tileTexels * maxCasters);

  /// Whether the apply passes are limited to their screen tiles
  /// (`MCSM_SHADOW_TILES=off` draws every map wherever it reaches, as
  /// before fx4).
  static bool tilesEnabled =
      io.Platform.environment['MCSM_SHADOW_TILES'] != 'off';

  static gpu.Texture _newTileTexture() => gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    tileTexels,
    maxCasters,
    format: gpu.PixelFormat.r32g32b32a32Float,
  );

  /// This frame's tiles ([_tileRing] at the info ring's cursor).
  gpu.Texture get tilesTexture => _tileRing[_cursor];

  // This frame's maps for the tiles: (row, light, the type-3 caster, the
  // map's [a, b]); the type-9 lights' casters (centre, corners).
  final _tileJobs = <(int, int, AgentBody?, double, double)>[];
  final _cascadeCasters = <int, List<(Vector3, List<Vector3>)>>{};

  var _warnedOverflow = false;
  final _rows = Float32List(4 * infoRows * 4);

  /// Each tile's light matrix this frame (16 floats a tile; the instanced
  /// maps' TileInfo).
  final _tileMatrices = Float32List(16 * maxCasters);

  /// tt_shadow_info's rows: 0..[maxCasters] − 1 the casters, [cameraRow]
  /// the render camera, then two per projector from [goboRow].
  static const infoRows = 96;

  /// tt_shadow_info's row with the render camera (the occlusion pass).
  static const cameraRow = maxCasters;

  /// The first projector row and the most projectors the buffer holds.
  static const goboRow = cameraRow + 1;
  static const maxGobos = 8;

  /// The shadow lights' rows ([maxLights], one each): texel 0 = toward the
  /// light (Telltale frame) and Light Intensity, texel 1 = (1 for a type-9
  /// light, its Light Shadow Max Distance).
  static const lightRow = goboRow + 2 * maxGobos;

  /// The type-5 projectors ([addGobo]), in the scene's light order.
  final _gobos = <_Gobo>[];
  gpu.Texture? _goboMap;
  String? _goboTexture;

  /// Whether a projector is drawn this frame.
  bool get _goboOn => _gobos.any((g) => goboDrawn(g.light));

  /// Every opaque TtMesh material: its own depth surfaces and the same with
  /// the occlusion pass in the shadow slot.
  final _opaque =
      <
        PreprocessedMaterial,
        (Map<DepthSurfaceKind, gpu.Shader>, Map<DepthSurfaceKind, gpu.Shader>)
      >{};

  /// [_opaque]'s materials with the merged pass's occlusion shader
  /// ([ttShadowOcclusion8Depth]) in the shadow slot.
  final _opaqueDepth =
      <PreprocessedMaterial, Map<DepthSurfaceKind, gpu.Shader>>{};
  gpu.Shader? _casterShader, _occlusionShader, _filterShader;

  /// The instanced skinned vertex stages (perf3, shadow_instancing.dart):
  /// the maps' across tiles and the G-buffer pass's.
  gpu.Shader? _tiledVertex, _instancedVertex;

  /// Instanced draws in the maps and G-buffer pass (the player's
  /// `--instancing`; also needs the joint pool and, for the maps, viewport
  /// arrays).
  static bool instancingDefault = true;

  /// Which of the two passes instance (the player's `--instancing` list).
  static bool instanceMaps = true, instanceGBuffer = false;

  /// The fewest tiles (maps) or sets (G-buffer) a mesh's instanced draw
  /// takes; fewer draw as before (perf3, measured: a chunk's set up, its
  /// viewports and tile matrices, costs more than a few draws; a crowd's
  /// mesh is in 20 or more tiles).
  static int minMapGroup = 6, minGBufferGroup = 3;

  /// The maps' and the G-buffer pass's instanced draws and the instances
  /// they drew (the run log).
  int mapsInstancedDraws = 0, mapsInstances = 0;
  int gbufferInstancedDraws = 0, gbufferInstances = 0;

  /// Items the G-buffer pass draws on their own, never instanced: the glow
  /// sets (the Glow pass finds their depth from the vertex stage it draws
  /// them with; LookBinding sets it).
  bool Function(RenderItem item)? keepSingle;
  gpu.Shader? _occlusionDepthShader;

  /// The occlusion buffer at the render size: the pass's output (A), the
  /// horizontal filter's (B) and the vertical one's (C, what receivers read).
  _OcclusionTargets? _occ;
  static final _sharedOcclusion =
      SharedBySize<(int, int, bool, bool), _OcclusionTargets>();

  /// Whether the last [render] drew the occlusion buffer (tests).
  bool occlusionDrawn = false;

  /// The casters drawn this frame.
  int count = 0;

  /// This frame's caster rows (sample matrix rows u, v, z; then the tile).
  gpu.Texture get info => _ring[_cursor];

  /// Whether the occlusion surfaces read the rows as a uniform block
  /// (TtShadowInfo: Metal, tt_shadow_occlusion8*.frag) instead of [info]:
  /// the same float32 values, each [info] ring slot with a buffer of its own.
  bool _infoBlock = false;
  final _infoBuffers = <gpu.BufferView>[];

  /// The rows a non-receiver reads (the black placeholder texture's zeros).
  static gpu.BufferView? _zeroInfo;

  /// The rows the surfaces read: casters, the camera, the projectors
  /// (TtShadowInfo's 81 of the texture's 96; impellerc caps a shader's
  /// uniforms at 6208 bytes).
  static const _infoBlockRows = lightRow + maxLights;
  static const _infoBytes = 4 * _infoBlockRows * 16;

  /// [info]'s rows as a uniform block (its ring slot's buffer).
  gpu.BufferView get _infoView {
    while (_infoBuffers.length < _ring.length) {
      _infoBuffers.add(
        gpu.BufferView(
          gpu.gpuContext.createDeviceBuffer(
            gpu.StorageMode.hostVisible,
            _infoBytes,
          ),
          offsetInBytes: 0,
          lengthInBytes: _infoBytes,
        ),
      );
    }
    return _infoBuffers[_cursor];
  }

  static gpu.BufferView get _zeroInfoView => _zeroInfo ??= gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData(_infoBytes)),
    offsetInBytes: 0,
    lengthInBytes: _infoBytes,
  );

  /// Binds the caster rows for [fragment] (a receiver's, else zeros), as a
  /// uniform block or the [info] texture; [epoch] as [_bindShared] takes it
  /// (-2: bound unconditionally, the retained draws' recording).
  void _bindInfo(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    bool receives,
    int epoch,
  ) {
    if (_infoBlock) {
      final view = receives ? _infoView : _zeroInfoView;
      if (epoch >= 0 && identical(_boundInfo, view)) return;
      pass.bindUniform(fragment.cachedUniformSlot('TtShadowInfo'), view);
      _boundInfo = epoch >= 0 ? view : null;
      return;
    }
    if (epoch == -2) {
      pass.bindTexture(
        fragment.cachedUniformSlot('tt_shadow_info'),
        receives ? info : Material.getBlackPlaceholderTexture(),
        sampler: receives ? _infoSampler : _defaultSampler,
      );
      return;
    }
    _bindShared(
      pass,
      fragment,
      epoch,
      1,
      'tt_shadow_info',
      receives ? info : Material.getBlackPlaceholderTexture(),
      receives ? _infoSampler : _defaultSampler,
    );
  }

  Object? _boundInfo;

  int get casters => _casters.length;

  /// Each caster's last local box (Telltale agent space; tests).
  Map<String, (Vector3, Vector3)> get debugBoxes => bounds.debugBoxes;

  /// Each caster's last fit (tests).
  final debugFits = <String, ShadowFit>{};

  /// The casters the last [render] drew, in atlas tile order (the frame
  /// recorder's log).
  final drawn = <String>[];
  int get receivers => _receivers.length;

  /// Whether any of [agent]'s materials receive (tests).
  bool receives(String agent) => _receivers.any((r) => r.agent == agent);

  /// Registers an opaque TtMesh material of [agent] that receives this
  /// light's shadows (S2 §1d) with its doublesided flag and
  /// sMaterialShadowIntensity; [atlas] and [randomLookup] are bound now.
  void addReceiver(
    String agent,
    PreprocessedMaterial m, {
    required bool doublesided,
    required double intensity,
    required gpu.Texture randomLookup,
    bool shadowLight = true,
    int? lightMask,
    int goboMask = 0,
  }) {
    // The occlusion pass binds the atlas, this frame's info and sRandomLookup
    // to a receiver's draws itself ([_bindOcclusionSurface]).
    _randomLookup = randomLookup;
    _receiving.add(m);
    _receivers.add(
      _Receiver(
        agent,
        m,
        doublesided ? 1 : 0,
        intensity,
        lightMask: lightMask ?? (shadowLight ? 1 : 0),
        goboMask: goboMask,
      ),
    );
    if (_occ case final o?) {
      m.parameters.setTexture('tt_occlusion', o.c, sampler: _nearestClamp);
    }
    // The next push writes its `shadow` and `shadow_light` too: a receiver
    // registered after the first frame (a set turning opaque, a mesh built
    // late) kept the block's zeros and took no shadow.
    _lastShadow = null;
    _lastToward = null;
  }

  /// Adds a type-5 projector (Gobo Shadows) whose `Light Spot Texture` is
  /// [map] ([texture] its file); returns its bit for the receivers' masks, or
  /// null (with a warning) when the buffer is full or it projects a second
  /// texture (one projector texture per scene: every Ep101 one projects
  /// fx_bridgeShadow2_GOBO). [afterShadow]: it follows the shadow light in
  /// the scene's light list.
  int? addGobo(
    TtLight l,
    gpu.Texture map,
    String texture, {
    required bool afterShadow,
  }) {
    if (_gobos.length == maxGobos) {
      warn?.call(
        'look: more than $maxGobos projectors; ${l.name} is not drawn',
      );
      return null;
    }
    if (_goboTexture != null &&
        _goboTexture!.toLowerCase() != texture.toLowerCase()) {
      warn?.call(
        'look: projector ${l.name} projects $texture besides $_goboTexture; '
        'only one projector texture is drawn',
      );
      return null;
    }
    _goboTexture = texture;
    _goboMap = map;
    _gobos.add(_Gobo(l, afterShadow: afterShadow));
    return _gobos.length - 1;
  }

  /// The receivers' materials ([addReceiver]) and their sRandomLookup.
  final _receiving = Set<PreprocessedMaterial>.identity();
  gpu.Texture? _randomLookup;

  static final _atlasSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  static final _randomSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );
  static final _infoSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
  );

  /// The TtDepthParams members (tt_shadow_caster.frag,
  /// tt_shadow_occlusion.frag), in block order: each draw gathers them from
  /// its material's MaterialParams block.
  static const depthParams = [
    'mode',
    'lm',
    'uv_xform',
    'shadow',
    'shadow_light',
    'shadow_screen',
  ];
  final _depthBlock = ByteData(depthParams.length * 16);
  late final _depthBytes = _depthBlock.buffer.asUint8List();
  final _depthOffsets = Map<PreprocessedMaterial, List<int>>.identity();

  /// The depth surfaces' TtDepthParams (gathered from [m]'s block) and
  /// diffuse map, as the material would bind them.
  /// [m]'s TtDepthParams block, gathered from its MaterialParams (the same
  /// bytes every call until the next gather).
  Uint8List _gatherDepthParams(PreprocessedMaterial m) {
    final p = m.parameters;
    final offsets = _depthOffsets[m] ??= [
      for (final n in depthParams) p.offsetOf(n),
    ];
    final raw = p.rawBlock;
    final src = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
    for (var i = 0; i < offsets.length; i++) {
      _depthBytes.setRange(i * 16, i * 16 + 16, src, offsets[i]);
    }
    return _depthBytes;
  }

  static final _depthBlockBytes = depthParams.length * 16;

  void _bindDepthCommon(
    PreprocessedMaterial m,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    _gatherDepthParams(m);
    final p = m.parameters;
    pass.bindUniform(
      fragment.cachedUniformSlot('TtDepthParams'),
      transients.emplace(_depthBlock),
    );
    final (texture, sampler) = p.resolvedSampler('diffuse_map');
    // Consecutive sets often share their diffuse map (the block atlas).
    _bindShared(
      pass,
      fragment,
      _syncBindCache(),
      4,
      'diffuse_map',
      texture,
      sampler,
    );
  }

  /// tt_shadow_caster.frag's inputs (the maps); other surfaces (not TtMesh)
  /// bind as their material does.
  bool _bindCasterSurface(
    RenderItem item,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    if (!identical(fragment, _casterShader)) return false;
    _bindDepthCommon(
      item.material as PreprocessedMaterial,
      pass,
      fragment,
      transients,
    );
    return true;
  }

  /// tt_shadow_occlusion.frag's inputs: a receiver's atlas, this frame's info
  /// and sRandomLookup; other materials get the placeholders their (former)
  /// default_white / default_black samplers bound.
  bool _bindOcclusionSurface(
    RenderItem item,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    final merged = identical(fragment, _occlusionDepthShader);
    if (!merged && !identical(fragment, _occlusionShader)) return false;
    final m = item.material as PreprocessedMaterial;
    _bindDepthCommon(m, pass, fragment, transients);
    // What the pass's slots hold since the encoder last cleared them (a new
    // pipeline, flutter_scene P20): the frame's shared inputs are bound once
    // per pipeline run, not per draw (perf).
    final epoch = _syncBindCache();
    if (merged && !_prepassBound) {
      pass.bindUniform(
        fragment.cachedUniformSlot('TtPrepassInfo'),
        transients.emplace(ByteData.sublistView(_prepassForward)),
      );
      _prepassBound = epoch >= 0;
    }
    final receives = _receiving.contains(m);
    _bindShared(
      pass,
      fragment,
      epoch,
      0,
      'tt_shadow_atlas',
      receives ? atlas : Material.whitePlaceholder(null),
      receives ? _atlasSampler : _defaultSampler,
    );
    _bindInfo(pass, fragment, receives, epoch);
    _bindShared(
      pass,
      fragment,
      epoch,
      2,
      'random_lookup',
      receives ? _randomLookup! : Material.getBlackPlaceholderTexture(),
      receives ? _randomSampler : _defaultSampler,
    );
    _bindShared(
      pass,
      fragment,
      epoch,
      3,
      'tt_gobo_map',
      receives ? _goboMap ?? whitePlaceholder : whitePlaceholder,
      _goboSampler,
    );
    _bindShared(
      pass,
      fragment,
      epoch,
      5,
      'tt_shadow_tiles',
      receives ? tilesTexture : Material.getBlackPlaceholderTexture(),
      receives ? _infoSampler : _defaultSampler,
    );
    return true;
  }

  /// The occlusion surface's shared textures, as [_bindOcclusionSurface]
  /// binds them, each bound (retained draws record every binding).
  void _bindOcclusionTextures(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    bool receives,
  ) {
    void bind(String name, gpu.Texture t, gpu.SamplerOptions s) =>
        pass.bindTexture(fragment.cachedUniformSlot(name), t, sampler: s);
    bind(
      'tt_shadow_atlas',
      receives ? atlas : Material.whitePlaceholder(null),
      receives ? _atlasSampler : _defaultSampler,
    );
    _bindInfo(pass, fragment, receives, -2);
    bind(
      'random_lookup',
      receives ? _randomLookup! : Material.getBlackPlaceholderTexture(),
      receives ? _randomSampler : _defaultSampler,
    );
    bind(
      'tt_gobo_map',
      receives ? _goboMap ?? whitePlaceholder : whitePlaceholder,
      _goboSampler,
    );
    bind(
      'tt_shadow_tiles',
      receives ? tilesTexture : Material.getBlackPlaceholderTexture(),
      receives ? _infoSampler : _defaultSampler,
    );
  }

  void _bindShared(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    int epoch,
    int i,
    String name,
    gpu.Texture texture,
    gpu.SamplerOptions sampler,
  ) {
    if (identical(_boundTextures[i], texture) &&
        identical(_boundSamplers[i], sampler)) {
      return;
    }
    pass.bindTexture(
      fragment.cachedUniformSlot(name),
      texture,
      sampler: sampler,
    );
    if (epoch < 0) return;
    _boundTextures[i] = texture;
    _boundSamplers[i] = sampler;
  }

  /// The current encoder's bindings epoch (-1 without one: nothing is
  /// cached), the cache cleared when it moved.
  int _syncBindCache() {
    final enc = _encoder;
    final epoch = enc?.bindingsEpoch ?? -1;
    if (!identical(enc, _boundEncoder) || epoch != _boundEpoch || epoch < 0) {
      _boundEncoder = enc;
      _boundEpoch = epoch;
      _boundTextures.fillRange(0, _boundTextures.length, null);
      _boundSamplers.fillRange(0, _boundSamplers.length, null);
      _boundInfo = null;
      _prepassBound = false;
    }
    return epoch;
  }

  /// The encoder drawing a caster or occlusion pass now (the depth
  /// surfaces' bind cache), and what it last bound within its current
  /// bindings epoch.
  ShadowEncoder? _encoder;
  ShadowEncoder? _boundEncoder;
  int _boundEpoch = -1;
  bool _prepassBound = false;
  final _boundTextures = List<gpu.Texture?>.filled(6, null);
  final _boundSamplers = List<gpu.SamplerOptions?>.filled(6, null);

  static gpu.Texture get whitePlaceholder => Material.whitePlaceholder(null);

  /// The projector texture's sampler: linear, wrap (fx_bridgeShadow2_GOBO's
  /// header: filter linear, wrap repeat).
  static final _goboSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );

  static final _defaultSampler = gpu.SamplerOptions();

  /// The filter's taps on the RGBA32F layout: LINEAR, CLAMP
  /// (FX_OcclusionFilter's sampler).
  static final _linearClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  static final _nearestClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  /// Loads the occlusion and filter passes' shaders; until then (or when they
  /// fail to load) receivers get no shadow.
  Future<void> loadOcclusion() async {
    _casterShader = await ttShadowCaster();
    _tiledVertex = await ttSkinnedTiledVertex();
    _instancedVertex = await ttSkinnedInstancedVertex();
    // The exe's layout needs several render targets bound in one pass:
    // Metal; GLES on the mcsm7+ engine (bit 128); Vulkan (mcsm8). Then the
    // occlusion pass is also the depth prepass (the merged G-buffer pass),
    // and the exe's RGBA8 + R32F targets where pipelines take mixed formats.
    _exeLayout = gpu.mcsmMultipleColorAttachments;
    // The caster rows as a uniform block where the backend binds a block as
    // one buffer (Metal, Vulkan), else from the info texture (GLES).
    _infoBlock = _exeLayout && gpu.mcsmUniformArraysInBlocks;
    _rgba8 = _exeLayout && gpu.mcsmMixedColorAttachmentFormats;
    _occlusionShader = await (!_exeLayout
        ? ttShadowOcclusion()
        : _infoBlock
        ? ttShadowOcclusion8()
        : ttShadowOcclusion8t());
    _filterShader = await (_exeLayout ? ttShadowFilter8() : ttShadowFilter());
    if (_exeLayout) {
      _occlusionDepthShader = await (_infoBlock
          ? ttShadowOcclusion8Depth()
          : ttShadowOcclusion8tDepth());
    }
  }

  /// Whether the occlusion buffer has the exe's layout (Metal: the packed
  /// depth's bytes in r, g, the unpacked depth in a target of its own,
  /// tt_shadow_occlusion8*.frag, tt_shadow_filter8.frag), else one RGBA32F
  /// target holding the unpacked depth in r (GLES, tt_shadow_occlusion.frag).
  bool get exeLayoutOcclusion => _exeLayout;
  bool _exeLayout = false;

  /// Whether the exe's layout is RGBA8 (+ R32F) as the exe's ([loadOcclusion];
  /// the mcsm6 engine); else every target RGBA32F holding the same bytes'
  /// values (Flutter's engine builds every target of a pass with the first
  /// one's format). The frames are the same.
  bool get rgba8Occlusion => _rgba8;
  bool _rgba8 = false;

  /// Registers an opaque material that draws into the occlusion buffer: a
  /// TtMesh one (its shadow depth surface is [ttShadowCaster]); others are
  /// ignored. Receivers among them get their occlusion there; the rest only
  /// hide what is behind them (the G-buffer's depth).
  void addOpaque(PreprocessedMaterial m) {
    final caster = _casterShader;
    final occlusion = _occlusionShader;
    if (caster == null || occlusion == null) return;
    if (!identical(m.depthSurfaceShader(DepthSurfaceKind.shadow), caster)) {
      return;
    }
    final own = {
      for (final kind in DepthSurfaceKind.values)
        kind: ?m.depthSurfaceShader(kind),
    };
    _opaque[m] = (own, {...own, DepthSurfaceKind.shadow: occlusion});
    _materialsVersion++;
    if (_occlusionDepthShader case final d?) {
      _opaqueDepth[m] = {...own, DepthSurfaceKind.shadow: d};
    }
  }

  /// The render size: sRandomLookup is read at screen pixel × 20 / size.
  void setScreen(double width, double height) {
    final w = width.round(), h = height.round();
    if (w > 0 && h > 0 && (_occ?.width != w || _occ?.height != h)) {
      // One buffer per size for every host (shared_targets.dart): the
      // receivers bind its filtered target.
      final o = _occ = _sharedOcclusion.get((
        w,
        h,
        _exeLayout,
        _rgba8,
      ), () => _OcclusionTargets(w, h, exeLayout: _exeLayout, rgba8: _rgba8));
      for (final r in _receivers) {
        r.material.parameters.setTexture(
          'tt_occlusion',
          o.c,
          sampler: _nearestClamp,
        );
      }
    }
    // The same size, tile and receivers write the same values (perf: the
    // render-to-texture views restore the screen every frame, a vec4 per
    // receiver material; 4.5 % of the UI thread in EllieWitherstorm).
    if (width == _screenW &&
        height == _screenH &&
        tile == _screenTile &&
        _receivers.length == _screenReceivers) {
      return;
    }
    _screenW = width;
    _screenH = height;
    _screenTile = tile;
    _screenReceivers = _receivers.length;
    for (final r in _receivers) {
      r.material.parameters.setVec4(
        'shadow_screen',
        Vector4(
          20 / width,
          20 / height,
          tile.toDouble(),
          r.goboMask + 256.0 * r.lightMask,
        ),
      );
    }
  }

  double _screenW = double.nan, _screenH = double.nan;
  int _screenTile = -1, _screenReceivers = -1;

  int itemsOf(int i) => _casters[i].items.length;
  int skinsOf(int i) => _casters[i].skins.length;

  /// Makes room for [views] [render] calls a frame (the frame's view and
  /// its render-to-texture views, LookBinding.renderTextures): each call
  /// writes the next info-ring texture from the CPU, and a texture must not
  /// be rewritten while a frame in flight may still read it, so the ring
  /// holds three per view (as it held three for one view).
  void reserveViews(int views) {
    final want = 3 * views;
    if (_ring.length >= want) return;
    while (_ring.length < want) {
      _ring.add(
        gpu.gpuContext.createTexture(
          gpu.StorageMode.hostVisible,
          4,
          infoRows,
          format: gpu.PixelFormat.r32g32b32a32Float,
        ),
      );
      _tileRing.add(_newTileTexture());
    }
    _retainedMerged?.grow(_ring.length);
    _retainedApart?.grow(_ring.length);
  }

  /// One frame's maps; call after `Scene.update` (transforms and joints are
  /// final) and before `Scene.render`.
  /// CPU microseconds spent in [render] and the frames counted.
  int timedUs = 0, timedFrames = 0;

  /// [viewProjection]: the render camera's (flutter_scene frame), to skip
  /// casters out of its view ([cullToView]) and to draw the occlusion buffer
  /// the receivers read; null draws every visible caster and no shadow is
  /// received.
  void render(Scene scene, {Matrix4? viewProjection, bool cullToView = true}) {
    final sw = Stopwatch()..start();
    _lapWatch
      ..reset()
      ..start();
    _lapDraws = activeRenderCounters.draws;
    // The look opens the frame (LookBinding.beforeRender); called on its
    // own (tests, or bounds of its own) this render opens it.
    if (_ownsBounds || !bounds.live) bounds.beginFrame(scene.renderScene);
    // This render's claims in the joint pool start in a slot of their own
    // (flutter_scene P36; the maps, the G-buffer and the colour pass claim).
    if (JointPool.enabled) JointPool.instance.beginRender();
    _checkPending();
    try {
      _render(scene, viewProjection, cullToView);
    } finally {
      timedUs += sw.elapsedMicroseconds;
      timedFrames++;
    }
  }

  /// Each frame's sections for the player's profiler, in ms
  /// (`shadows.select`, `shadows.maps`, `shadows.occlusion`,
  /// `shadows.filter`), and their draw calls (`draws.shadows.maps`,
  /// `draws.shadows.occlusion`).
  void Function(String name, double ms)? onLap;
  final _lapWatch = Stopwatch();
  int _lapDraws = 0;

  void _lap(String name) {
    final f = onLap;
    if (f == null) return;
    f('shadows.$name', _lapWatch.elapsedMicroseconds / 1000);
    final draws = activeRenderCounters.draws;
    if (draws != _lapDraws) f('draws.shadows.$name', (draws - _lapDraws) * 1.0);
    _lapDraws = draws;
    _lapWatch.reset();
  }

  void _render(Scene scene, Matrix4? viewProjection, bool cullToView) {
    // Items come and go as agents attach props, swap meshes or are created
    // at run time (each mount and unmount bumps the render layer's revision),
    // so the casters' items and skins follow it ([AgentBounds.beginFrame]).
    count = 0;
    _visibleMemo.clear();
    drawn.clear();
    final goboOn = _goboOn;
    if (!_lights.any((s) => s.light.on) && !goboOn) {
      _push();
      return;
    }
    // Each skin a pass here draws uploads this frame's pose when the pass
    // first binds it (flutter_scene P4, RenderItem.flushJoints), before the
    // pass is submitted: the occlusion pass draws skinned non-casters too
    // (grass, characters outside the cast group). Call [render] only for
    // frames that draw ([sceneHoldsFrame]).
    // The atlas pass opens with the first map drawn: a frame with none
    // leaves the atlas as it was (perf: a 3072²-or-more clear and store), unread
    // with a caster count of 0.
    gpu.CommandBuffer? cb;
    gpu.RenderPass? atlasPass;
    gpu.RenderPass passOf() {
      if (_atlas == null) _allocate();
      return atlasPass ??= (cb = gpu.gpuContext.createCommandBuffer())
          .createRenderPass(
            gpu.RenderTarget.singleColor(
              gpu.ColorAttachment(
                texture: _atlas!,
                clearValue: Vector4(1, 1, 1, 1),
              ),
              depthStencilAttachment: gpu.DepthStencilAttachment(
                texture: _depth!,
                depthClearValue: 1.0,
              ),
            ),
          );
    }

    final camera = viewProjection == null
        ? null
        : ScreenCamera.fromViewProjection(viewProjection);
    // The exe takes casters from the frame's render list (0x680450): Cast
    // Shadow set and visible (flag 0x10000 at 0x68049b; INFERRED: the
    // agent's visibility, the camera-culled list). `Runtime: Visible` hides
    // an agent's drawables, not its node, so a caster is its visible items;
    // hidden agents (Petra, Reuben off stage) took atlas slots and
    // self-shadowed the others, flickering with their idles' boxes.
    // A texture-hidden set (MeshPrimitive.visible false: an unused
    // mouth/eye variant, a toggled prop) isn't drawn by the mesh pass
    // (0x6a1ed4) and casts nothing here either.
    final visible = <(AgentBody, List<RenderItem>)>[];
    // Each type-3 map's light (its index in [_lights]), in [visible]'s order.
    final visibleLight = <int>[];
    // The type-9 cascades: light index, cascade index, fit and every
    // caster's items.
    final cascades =
        <(int, int, ShadowFit, List<RenderItem>, double, double)>[];
    _tileJobs.clear();
    _cascadeCasters.clear();
    _opaqueBoxFrame = null;
    List<RenderItem> castingItems(AgentBody c) => [
      for (final it in c.items)
        if (!it.primitiveVisible ||
            nonCasting.contains(it.geometry) ||
            (it.sourceNode is Node && !_visible(it.sourceNode! as Node)))
          ...const <RenderItem>[]
        else
          it,
    ];
    for (final (k, s) in _lights.indexed) {
      // An off shadow light builds no pass (0x682f50); the projectors still
      // do.
      if (!s.light.on) continue;
      // The light's travel direction (its rotation·(0,0,1), S2 §1a step 2).
      final travel = s.light.direction;
      if (s.cascaded) {
        if (camera != null) _cascades(k, s, camera, castingItems, cascades);
        continue;
      }
      for (final c in s.casters) {
        if (!_visible(c.node)) continue;
        if (castNow?.call(c.agent, s.light) == false) continue;
        final items = castingItems(c);
        if (items.isEmpty) continue;
        if (cullToView &&
            viewProjection != null &&
            _outOfView(c, viewProjection, travel, scene)) {
          continue;
        }
        visible.add((c, items));
        visibleLight.add(k);
      }
    }
    _lap('select');
    if (!PipelineWarm.active) _layout(visible.length + cascades.length);
    // perf3: where the backend has viewport arrays, the casters' skinned
    // TtMesh sets are drawn as instanced draws across the tiles
    // (shadow_instancing.dart); the rest, and every set elsewhere, per tile.
    // Meshes drawn by at least [minMapGroup] casters (only those can share an
    // instanced draw); with none the maps draw per tile as before.
    final shared = _mapsInstanced ? _sharedGeometries(visible) : null;
    final instanced = shared != null && shared.isNotEmpty;
    final pool = instanced ? JointPool.instance.texture : null;
    final groups = <Geometry, List<_MapGroup>>{};
    final groupOrder = <_MapGroup>[];
    final tileMatrices = instanced ? _tileMatrices : null;
    // Per tile drawn: its place, light matrix, eye and the sets it draws on
    // its own.
    final perTile = <(int, int, Matrix4, Vector3, List<RenderItem>)>[];
    final scratch = Aabb3();
    void drawTile(
      int tx,
      int ty,
      Matrix4 toNdc,
      Vector3 eye,
      List<RenderItem> items,
    ) {
      final pass = passOf();
      // The map is drawn by a viewport of texels [1, 1023)² (sp3e3 Q4): the
      // 1-texel gutter keeps the clear depth, so a saturated tap past the box
      // reads lit even where a neighbouring caster crosses the box edge.
      pass
        ..setViewport(
          gpu.Viewport(
            x: tx * tile + 1,
            y: ty * tile + 1,
            width: tile - 2,
            height: tile - 2,
          ),
        )
        ..setScissor(
          gpu.Scissor(
            x: tx * tile + 1,
            y: ty * tile + 1,
            width: tile - 2,
            height: tile - 2,
          ),
        );
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        toNdc,
        eye,
        ShadowCasterFaces.front,
        surfaceBinder: _bindCasterSurface,
        engineVertexFor: (item, f) => identical(f, _casterShader),
      );
      _encoder = enc;
      // The map holds only this caster's own sets. 0x681a00 appends the
      // map's pass to the caster's own render-list entry alone (entry+0x10,
      // 0x681c54), and each render object submits its sets only to the
      // passes on its own entry's list (0x481810 calls vtable slot 2 with
      // &entry+0x10; 0x6aa970 → 0x6a4540 → 0x6a1ba0). Other casters inside
      // the box are not in it: drawn there, a large static caster's coarse
      // map (templeHubNight's treeHutA, ~2 cm per texel) put self-shadow
      // bands on the characters standing inside its box.
      for (final it in items) {
        enc.submit(it);
      }
      enc.flush();
      _encoder = null;
    }

    // A warm-up frame (flutter_scene P6) skips the per-caster maps: it draws
    // one item per pipeline below.
    for (final (v, (c, items))
        in PipelineWarm.active ? const <Never>[] : visible.indexed) {
      final shadowLight = _lights[visibleLight[v]].light;
      if (count == maxCasters) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than $maxCasters shadow casters; the '
            'rest are not drawn',
          );
        }
        break;
      }
      final corners = _corners(c);
      if (corners == null) continue;
      final fit = debugFits[c.agent] = fitCaster(
        corners,
        shadowLight.direction,
        shadowLight.shadowBias,
      );
      final toNdc = lightNdc(fit);
      const s = gutterScale;
      // Sampled without the intended 1-texel offset (an integer division in
      // 0x680250): u, v ∈ [0, s], a 1-texel shift toward −u/−v.
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % _cols, ty = count ~/ _cols;
      final c3 = (corners[0] + corners[7]) * 0.5;
      final eye = Vector3(c3.x, c3.y, -c3.z);
      if (instanced) {
        final frustum = Frustum.matrix(toNdc);
        final rest = <RenderItem>[];
        for (final it in items) {
          if (!shared!.contains(it.geometry)) {
            rest.add(it);
            continue;
          }
          if (!_casterAccepted(it, frustum, scratch)) continue;
          if (!_instanceable(it, pool!) ||
              !_addToGroup(groups, groupOrder, it, count)) {
            rest.add(it);
          }
        }
        tileMatrices!.setRange(count * 16, count * 16 + 16, toNdc.storage);
        perTile.add((tx, ty, toNdc, eye, rest));
      } else {
        drawTile(tx, ty, toNdc, eye, items);
      }
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [
        tx.toDouble(),
        ty.toDouble(),
        _cols.toDouble(),
        _tileTag(visibleLight[v], -1),
      ]);
      if (camera != null) {
        _tileJobs.add((count, visibleLight[v], c, camera.near, camera.far));
      }
      drawn.add(c.agent);
      count++;
    }
    // The type-9 cascades: every caster's sets in one map each (0x6818c7
    // appends the cascade's pass to every caster's render-list entry).
    for (final (k, j, fit, items, a, b)
        in PipelineWarm.active ? const <Never>[] : cascades) {
      if (count == maxCasters) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than $maxCasters shadow maps; the rest are not drawn',
          );
        }
        break;
      }
      final l = _lights[k].light;
      debugFits['${l.name}#$j'] = fit;
      final toNdc = lightNdc(fit);
      const s = gutterScale;
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % _cols, ty = count ~/ _cols;
      final eye = Vector3.zero();
      if (instanced) {
        perTile.add((tx, ty, toNdc, eye, [...items]));
      } else {
        drawTile(tx, ty, toNdc, eye, items);
      }
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [
        tx.toDouble(),
        ty.toDouble(),
        _cols.toDouble(),
        _tileTag(k, j),
      ]);
      _tileJobs.add((count, k, null, a, b));
      drawn.add('${l.name}[cascade $j]');
      count++;
    }
    // A mesh drawn into fewer tiles than [minMapGroup] costs more through
    // the instanced path than drawn per tile.
    final kept = <_MapGroup>[];
    for (final g in groupOrder) {
      if (g.items.length >= TtShadows.minMapGroup) {
        kept.add(g);
        continue;
      }
      for (var i = 0; i < g.items.length; i++) {
        perTile[g.tiles[i]].$5.add(g.items[i]);
      }
    }
    if (kept.isNotEmpty) {
      _drawGroups(
        passOf(),
        kept,
        tileMatrices!,
        pool!,
        JointPool.instance.edge,
      );
    }
    for (final (tx, ty, toNdc, eye, rest) in perTile) {
      if (rest.isNotEmpty) drawTile(tx, ty, toNdc, eye, rest);
    }
    // A warm-up frame (flutter_scene P6) draws one opaque item per vertex
    // stage and culling into the maps instead, cast-shadow or not (an agent
    // may start casting later), so each caster pipeline builds now.
    if (PipelineWarm.active) {
      final enc = ShadowEncoder(
        passOf(),
        uniformTransients,
        Matrix4.identity(),
        Vector3.zero(),
        ShadowCasterFaces.front,
        surfaceBinder: _bindCasterSurface,
        engineVertexFor: (item, f) => identical(f, _casterShader),
      );
      _encoder = enc;
      final seen = <(Object, bool)>{};
      for (final it in scene.renderScene.items) {
        if (_opaque.containsKey(it.material) &&
            seen.add((it.geometry.vertexShader, it.material.doubleSided))) {
          enc.submit(it);
        }
      }
      enc.flush();
      _encoder = null;
      // And the instanced caster pipeline (perf3), once, with one item.
      if (TtShadows.instancingDefault &&
          _tiledVertex != null &&
          JointPool.enabled &&
          gpu.mcsmViewportArrays) {
        final pool = JointPool.instance.texture;
        for (final it in scene.renderScene.items) {
          final order = <_MapGroup>[];
          if (!_instanceable(it, pool) || !_addToGroup({}, order, it, 0)) {
            continue;
          }
          _tileMatrices.setRange(0, 16, Matrix4.identity().storage);
          _drawGroups(
            passOf(),
            order,
            _tileMatrices,
            pool,
            JointPool.instance.edge,
          );
          break;
        }
      }
    }
    // A tracked submit: the transient arenas upload their staged blocks first.
    if (cb case final c?) rendererSubmissions.submit(c);
    _lap('maps');
    // The shadow lights' rows: toward the light and its intensity (the apply
    // pass's sShadowDirection and sShadowLightIntensity, 0x6834e0), and a
    // type-9 light's Max Distance: its apply passes reach only pixels nearer
    // than that (0x6830b0 marks the receivers' stencil with a quad at that
    // depth, ZFUNC GREATEREQUAL).
    for (final (k, sl) in _lights.indexed) {
      final r = (lightRow + k) * 4;
      final l = sl.light;
      final toward = -l.direction;
      _rows
        ..setAll(r * 4, [toward.x, toward.y, toward.z, l.intensity])
        ..setAll((r + 1) * 4, [sl.cascaded ? 1 : 0, l.shadowMaxDistance, 0, 0]);
    }
    if (camera != null) {
      const r = cameraRow * 4;
      final d = camera.depthRow;
      final up = viewProjection!.getRow(1);
      final u = Vector3(up.x, up.y, up.z)..normalize();
      final tiles = tilesEnabled && _tileJobs.isNotEmpty;
      _rows
        ..setAll(r * 4, [
          camera.right.x,
          camera.right.y,
          camera.right.z,
          -camera.right.dot(camera.eye),
        ])
        ..setAll((r + 1) * 4, [d.x, d.y, d.z, d.w])
        // z, w: the view's tan(fov/2)·aspect and tan(fov/2), 0 when the
        // maps aren't limited to their tiles.
        ..setAll((r + 2) * 4, [
          1 / camera.far,
          count.toDouble(),
          tiles ? 1 / camera.p00 : 0,
          tiles ? 1 / camera.p11 : 0,
        ])
        ..setAll((r + 3) * 4, [u.x, u.y, u.z, -u.dot(camera.eye)]);
      if (tiles) _writeTiles(camera, u, count);
    }
    // The projectors' rows (0x682100 → 0x6800e0, 0x6834e0 → 0x67c620).
    for (var i = 0; i < _gobos.length; i++) {
      final g = _gobos[i];
      final r = (goboRow + 2 * i) * 4;
      final on = goboDrawn(g.light);
      if (on) {
        final rows = goboClipRows(g.light);
        for (var k = 0; k < 3; k++) {
          final v = rows[k];
          _rows.setAll((r + k) * 4, [v.x, v.y, v.z, v.w]);
        }
        final m = goboTextureMatrix(g.light.spotTextureKeys);
        _rows
          ..setAll((r + 4) * 4, [m[0], m[1], m[2], m[3]])
          ..setAll((r + 5) * 4, [m[4], m[5], 0, 0]);
      }
      _rows.setAll((r + 3) * 4, [
        g.light.intensity,
        on ? 1 : 0,
        g.afterShadow ? 1 : 0,
        0,
      ]);
    }
    while (_ringReadThrough.length < _ring.length) {
      _ringReadThrough.add(0);
    }
    _ringReadThrough[_cursor] = rendererSubmissions.latestSubmission;
    _cursor = (_cursor + 1) % _ring.length;
    if (GpuWriteHazards.unsafe(_ringReadThrough[_cursor])) {
      GpuWriteHazards.note('shadow info ring');
    }
    if (_infoBlock) {
      _infoView.buffer.overwrite(
        ByteData.sublistView(_rows, 0, 4 * _infoBlockRows * 4),
      );
    } else {
      _ring[_cursor].overwrite(ByteData.sublistView(_rows));
    }
    if (_tilesStaged) {
      _tilesStaged = false;
      _tileRing[_cursor].overwrite(ByteData.sublistView(_tiles));
    }
    _push();
    _lap('push');
    occlusionDrawn = false;
    if (camera != null && (count > 0 || goboOn || PipelineWarm.active)) {
      // With the depth prepass running this frame, the occlusion pass is
      // drawn in its place, writing the prepass's linear depth too
      // ([prepassOverride]).
      if (mergeWithPrepass &&
          !_mergeBroken &&
          _occlusionDepthShader != null &&
          !PipelineWarm.active) {
        _pending = (scene, camera);
        return;
      }
      _occlusion(scene, camera);
    }
    // Without this frame's buffer (no render camera, no render size or no
    // shaders), receivers take no shadow rather than a stale one.
    if (!occlusionDrawn && (count > 0 || goboOn)) _push(drawn: false);
  }

  /// Whether the scene runs the depth prepass the next render (the look
  /// sets it before [render]: `Scene.customPassesWantDepth`); the
  /// occlusion pass then waits for [prepassOverride].
  bool mergeWithPrepass = false;

  /// Retained occlusion draws (the mcsm6 engine's draw lists, patch 0008):
  /// each static TtMesh item's draw recorded once per info-ring slot and
  /// replayed after (retained_occlusion.dart). The player's `--retained`.
  static bool retainedDefault = true;

  _RetainedOcclusion? _retainedMerged, _retainedApart;

  /// Draws recorded and replayed (the run log).
  int get retainedRecorded =>
      (_retainedMerged?.recorded ?? 0) + (_retainedApart?.recorded ?? 0);
  int get retainedReplayed =>
      (_retainedMerged?.replayed ?? 0) + (_retainedApart?.replayed ?? 0);

  _RetainedOcclusion? _retainedFor({required bool merged}) {
    if (!retainedDefault || !gpu.mcsmRetainedDraws || PipelineWarm.active) {
      return null;
    }
    return merged
        ? _retainedMerged ??= _RetainedOcclusion(this, _ring.length)
        : _retainedApart ??= _RetainedOcclusion(this, _ring.length);
  }

  /// Called after a frame's merged occlusion pass and prepass ([prepassOverride])
  /// with their depth (stored for it), as the exe's G-buffer depth: TtGlow
  /// draws its mask over it.
  void Function(PrepassDepth depth)? afterPrepass;

  /// The frame's occlusion pass, waiting for the depth prepass.
  (Scene, ScreenCamera)? _pending;

  /// A frame deferred its occlusion pass and the prepass never came: the
  /// prediction is wrong for this scene, so the pass is no longer deferred.
  bool _mergeBroken = false;

  /// flutter_scene P15's depth prepass override (`Scene.depthPrepassOverride`):
  /// the occlusion pass [render] deferred, drawn with the prepass's linear
  /// depth as a second target, then the prepass's own draws of the items
  /// it didn't draw (hulls, other opaque materials). Where it can't match
  /// the prepass exactly (another size, camera or item set) the occlusion
  /// pass and the prepass run apart as before.
  bool prepassOverride(DepthPrepassRun run) {
    final p = _pending;
    _pending = null;
    if (p == null) {
      _miss('no occlusion pass this frame');
      return false;
    }
    final (scene, camera) = p;
    if (_occlusionMerged(scene, camera, run)) {
      mergedFrames++;
      return true;
    }
    _occlusion(scene, camera);
    if (!occlusionDrawn && (count > 0 || _goboOn)) _push(drawn: false);
    return false;
  }

  /// Called before each render: a deferral the last render never took up
  /// stops deferring (and that frame's receivers read last frame's buffer).
  void _checkPending() {
    if (_pending == null) return;
    _pending = null;
    _mergeBroken = true;
    warn?.call(
      'look: the shadow occlusion pass waited for a depth prepass that did '
      'not run; it is drawn on its own from now on',
    );
  }

  /// Frames the occlusion pass drew the prepass's depth, and why the
  /// others didn't (the player's run log).
  int mergedFrames = 0;
  final mergeMisses = <String, int>{};
  void _miss(String why) => mergeMisses[why] = (mergeMisses[why] ?? 0) + 1;

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    final x = a.storage, y = b.storage;
    for (var i = 0; i < 16; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  final _mergedItems = Set<RenderItem>.identity();
  final _mergedDraws = <RenderItem>[];

  /// While an occlusion pass encodes: the shadow depth surface a material
  /// draws with there in place of its own (null: its own); the encoder and
  /// the retained draws ask it.
  gpu.Shader? Function(Material m)? _surfaceFor;

  bool _occlusionMerged(Scene scene, ScreenCamera camera, DepthPrepassRun run) {
    final o = _occ;
    final filter = _filterShader;
    final depthShader = _occlusionDepthShader;
    if (o == null || filter == null || depthShader == null || _opaque.isEmpty) {
      _miss('no targets or shaders');
      return false;
    }
    // One depth buffer for both: the same size, view, clear and compare.
    if (o.width != run.width ||
        o.height != run.height ||
        run.depthClear != 1.0 ||
        run.depthCompare != gpu.CompareFunction.lessEqual ||
        !_sameMatrix(run.viewProjection, camera.viewProjection)) {
      _miss(
        o.width != run.width || o.height != run.height
            ? 'size ${o.width}x${o.height} vs ${run.width}x${run.height}'
            : !_sameMatrix(run.viewProjection, camera.viewProjection)
            ? 'view-projection'
            : 'depth clear or compare',
      );
      return false;
    }
    // Every item the occlusion pass may draw must be one the prepass takes,
    // or its depth would hide the prepass's items behind it.
    // (Agents wholly out of view are left out by both: their boxes.)
    // The items this pass draws, in scene order, kept for its loop below
    // (perf: one walk over every item, not two).
    final frustum = Frustum.matrix(camera.viewProjection);
    final drawn = _mergedDraws..clear();
    for (final it in _opaqueItemsIn(scene.renderScene)) {
      if (!it.primitiveVisible || it.layers == 0) continue;
      if (bounds.ownerOf(it) case final ob? when bounds.outside(ob, frustum)) {
        continue;
      }
      drawn.add(it);
      // What ShadowEncoder.submit takes before its frustum test.
      if (!shadowCasterAccepted(it, ShadowCasterFilter.all, 0xFF) ||
          !it.material.isOpaque() ||
          it.material.displayReferred) {
        continue;
      }
      if (!run.takes(it)) {
        _miss(
          'an item the prepass does not take '
          '(drawsColor ${it.drawsColor}, layers ${it.layers}, '
          'participates ${it.material.depthPrepassParticipates})',
        );
        return false;
      }
    }
    final linearDepth = run.acquireLinearDepth(
      // Flutter's engine builds a pass's pipelines with its first target's
      // format for every target, so there both are RGBA32F; the mcsm6
      // engine takes each one's own (the prepass's R32F).
      _rgba8 ? gpu.PixelFormat.r32Float : gpu.PixelFormat.r32g32b32a32Float,
    );
    final depthStencil = run.acquireDepthStencil();
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget(
        colorAttachments: [
          gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
          gpu.ColorAttachment(
            texture: linearDepth,
            clearValue: run.linearDepthClear,
          ),
          if (o.centre case final centre?)
            gpu.ColorAttachment(texture: centre, clearValue: Vector4.zero()),
        ],
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depthStencil,
          depthClearValue: run.depthClear,
          depthStoreAction: gpu.StoreAction.store,
        ),
      ),
    );
    pass.setColorBlendEnable(false, colorAttachmentIndex: 1);
    if (o.centre != null)
      pass.setColorBlendEnable(false, colorAttachmentIndex: 2);
    // The opaque TtMesh materials draw the merged occlusion surface (an
    // encoder override, not a rewrite of every material's set and back).
    final surfaceFor = _surfaceFor = (Material m) =>
        _opaqueDepth[m]?[DepthSurfaceKind.shadow];
    _prepassForward
      ..[0] = run.cameraForward.x
      ..[1] = run.cameraForward.y
      ..[2] = run.cameraForward.z;
    _mergedItems.clear();
    try {
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        camera.viewProjection,
        // The prepass's camera position: the linear depth reads
        // v_viewvector (the occlusion doesn't).
        run.cameraPosition,
        ShadowCasterFaces.front,
        surfaceBinder: _bindOcclusionSurface,
        engineVertexFor: (item, f) => identical(f, depthShader),
        shadowSurfaceFor: surfaceFor,
      );
      _encoder = enc;
      final ret = _retainedFor(merged: true);
      if (ret != null) {
        ret.begin(
          _cursor,
          pass,
          depthShader,
          camera.viewProjection,
          run.cameraPosition,
          prepassForward: _prepassForward,
        );
        enc
          ..retainedDraw = ret.draw
          ..beforeOwnDraw = ret.flush;
      }
      // perf3: skinned sets that differ only by skeleton, as instanced
      // draws first (shadow_instancing.dart); the encoder then draws the
      // rest with its own state again.
      if (_gbufferInstanced) {
        final pending = [...drawn];
        final groups = _gbufferGroups(pending, enc.frustum, _opaqueDepth);
        if (groups.isNotEmpty) {
          _drawGBufferGroups(
            pass,
            groups,
            depthShader,
            camera.viewProjection,
            run.cameraPosition,
          );
          enc.invalidatePassState();
          for (final g in groups) {
            _mergedItems.addAll(g.items);
          }
        }
        for (final it in pending) {
          enc.submit(it);
        }
      } else {
        for (final it in drawn) {
          enc.submit(it);
        }
      }
      _mergedItems.addAll(enc.recordedItems);
      enc.flush();
      ret?.end();
    } finally {
      _encoder = null;
      _surfaceFor = null;
    }
    // mcsm7: on an engine that allows it, the prepass's second pass goes on
    // the same command buffer (one created and committed instead of two).
    final shareCb = gpu.mcsmPassesPerCommandBuffer;
    if (!shareCb) rendererSubmissions.submit(cb);
    _lap('occlusion');
    // The prepass's draws of everything else, over the same targets.
    final cb2 = shareCb ? cb : gpu.gpuContext.createCommandBuffer();
    final pass2 = cb2.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(
          texture: linearDepth,
          loadAction: gpu.LoadAction.load,
        ),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depthStencil,
          depthLoadAction: gpu.LoadAction.load,
          depthStoreAction: run.keepDepthStencil || afterPrepass != null
              ? gpu.StoreAction.store
              : gpu.StoreAction.dontCare,
        ),
      ),
    );
    run.encode(pass2, skip: _mergedItems.contains);
    rendererSubmissions.submit(cb2);
    run.publish(linearDepth, depthStencil);
    afterPrepass?.call(
      PrepassDepth(
        depthStencil,
        run.depthCompare,
        camera.viewProjection,
        run.cameraPosition,
        _mergedItems,
      ),
    );
    _filterPasses(o, filter, camera);
    _lap('filter');
    occlusionDrawn = true;
    return true;
  }

  final _prepassForward = Float32List(4);

  /// The occlusion buffer for this frame's maps, seen by [camera]: every
  /// opaque TtMesh item's occlusion (receivers) or clear value (the rest)
  /// over its own depth, then FX_OcclusionFilter's two passes.
  void _occlusion(Scene scene, ScreenCamera camera) {
    final o = _occ;
    final filter = _filterShader;
    if (o == null || filter == null || _opaque.isEmpty) return;
    final cb = gpu.gpuContext.createCommandBuffer();
    final depthStencil = gpu.DepthStencilAttachment(
      texture: o.depth,
      depthClearValue: 1.0,
    );
    final pass = cb.createRenderPass(
      o.centre == null
          ? gpu.RenderTarget.singleColor(
              gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
              depthStencilAttachment: depthStencil,
            )
          : gpu.RenderTarget(
              colorAttachments: [
                gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
                gpu.ColorAttachment(
                  texture: o.centre!,
                  clearValue: Vector4.zero(),
                ),
              ],
              depthStencilAttachment: depthStencil,
            ),
    );
    if (o.centre != null)
      pass.setColorBlendEnable(false, colorAttachmentIndex: 1);
    // The encoder draws each item's shadow depth surface with the camera in
    // place of the light, culled by the camera's frustum, with the
    // material's own culling (a depth-surface caster keeps it).
    final surfaceFor = _surfaceFor = (Material m) =>
        _opaque[m]?.$2[DepthSurfaceKind.shadow];
    try {
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        camera.viewProjection,
        camera.eye,
        ShadowCasterFaces.front,
        surfaceBinder: _bindOcclusionSurface,
        engineVertexFor: (item, f) => identical(f, _occlusionShader),
        shadowSurfaceFor: surfaceFor,
      );
      _encoder = enc;
      final ret = _retainedFor(merged: false);
      if (ret != null) {
        ret.begin(
          _cursor,
          pass,
          _occlusionShader!,
          camera.viewProjection,
          camera.eye,
        );
        enc
          ..retainedDraw = ret.draw
          ..beforeOwnDraw = ret.flush;
      }
      // The G-buffer holds what the mesh pass draws: hidden sets write no
      // occlusion (they would hide the receivers behind them).
      // A skinned agent wholly outside the view writes no pixel
      // (AgentBounds).
      final taken = <RenderItem>[];
      for (final it in _opaqueItemsIn(scene.renderScene)) {
        // An item the view leaves out (its camera's Exclude Agents, or wholly
        // out of view: LookBinding.beforeRender) isn't in the G-buffer.
        if (it.primitiveVisible && it.layers != 0) {
          if (bounds.ownerOf(it) case final o?
              when !PipelineWarm.active && bounds.outside(o, enc.frustum)) {
            continue;
          }
          taken.add(it);
        }
      }
      // perf3: as in the merged pass.
      if (_gbufferInstanced) {
        final groups = _gbufferGroups(taken, enc.frustum, _opaque);
        if (groups.isNotEmpty) {
          _drawGBufferGroups(
            pass,
            groups,
            _occlusionShader!,
            camera.viewProjection,
            camera.eye,
          );
          enc.invalidatePassState();
        }
      }
      for (final it in taken) {
        enc.submit(it);
      }
      enc.flush();
      ret?.end();
    } finally {
      _encoder = null;
      _surfaceFor = null;
    }
    rendererSubmissions.submit(cb);
    _lap('occlusion');
    _filterPasses(o, filter, camera);
    _lap('filter');
    occlusionDrawn = true;
  }

  /// FX_OcclusionFilter over [o]'s pass output.
  void _filterPasses(
    _OcclusionTargets o,
    gpu.Shader filter,
    ScreenCamera camera,
  ) {
    // Post pass 22: horizontal (ps 5556) into B, vertical (ps 5557) into C.
    final w = o.width.toDouble(), h = o.height.toDouble();
    _filter(
      filter,
      o.a,
      o.b,
      1,
      0,
      occlusionFilterScale(w, camera.p00, camera.far),
      o.centre,
    );
    _filter(
      filter,
      o.b,
      o.c,
      0,
      1,
      occlusionFilterScale(h, camera.p11, camera.far),
      o.centre,
    );
    _filterRun.submit();
  }

  static final gpu.Shader _fullscreen = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList([
          -1, -1, 1, -1, -1, 1, //
          -1, 1, 1, -1, 1, 1, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );

  /// One FX_OcclusionFilter pass along (ax, ay) from [source] into [target]
  /// with that axis's [occlusionFilterScale].
  void _filter(
    gpu.Shader fragment,
    gpu.Texture source,
    gpu.Texture target,
    double ax,
    double ay,
    double scale,
    gpu.Texture? centre,
  ) {
    final cb = _filterRun.next(); // mcsm7: both passes on one command buffer
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: target)),
    );
    pass.bindPipeline(resolvePipeline(_fullscreen, fragment));
    pass.setColorBlendEnable(false);
    bindVertexBufferCompat(pass, _quad, 6);
    final b = ShaderUniformBindings()
      ..setUniformBlockFromFloats('OcclusionFilterInfo', [
        ax,
        ay,
        scale,
        0,
        target.width.toDouble(),
        target.height.toDouble(),
        1 / target.width,
        1 / target.height,
      ])
      // The exe's layout: NEAREST, the shader reads whole texels and does
      // the bilinear taps itself (tt_shadow_filter.glsl); else LINEAR, CLAMP
      // (FX_OcclusionFilter's sampler).
      ..setTexture(
        'occlusion_in',
        source,
        sampler: centre != null ? _nearestClamp : _linearClamp,
      );
    if (centre != null) {
      b.setTexture('centre_depth', centre, sampler: _nearestClamp);
    }
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    _filterRun.done(cb);
  }

  final _filterRun = PassRun();

  /// This frame's values to the receivers: the caster count, light intensity
  /// and direction when they change (the occlusion pass binds the info
  /// texture itself).
  void _push({bool? drawn}) {
    // x: whether receivers read this frame's buffer (casters drawn or a
    // projector on); the occlusion pass reads the caster count from the
    // info texture.
    final shadow = Vector4(
      (drawn ?? (count > 0 || _goboOn)) ? 1 : 0,
      1,
      light.intensity,
      0,
    );
    final toward = -light.direction;
    final shadowChanged = _lastShadow != shadow;
    final towardChanged = _lastToward != toward;
    _lastShadow = shadow;
    _lastToward = toward;
    if (!shadowChanged && !towardChanged) return;
    for (final r in _receivers) {
      final p = r.material.parameters;
      if (shadowChanged) {
        p.setVec4(
          'shadow',
          Vector4(
            shadow.x,
            r.shadowLight ? 1 : 2,
            light.intensity,
            r.doublesided,
          ),
        );
      }
      if (towardChanged) {
        p.setVec4(
          'shadow_light',
          Vector4(toward.x, toward.y, toward.z, r.intensity),
        );
      }
    }
  }

  /// This frame's screen tiles of every map row into [_tiles] (staged for
  /// [_tileRing]): the receivers of each light rasterised by their spheres,
  /// each type-3 map's caster or each type-9 light's casters swept along
  /// the light ([LightGrid]), each map's [a, b] (shadow_tiles.dart).
  void _writeTiles(ScreenCamera camera, Vector3 up, int rows) {
    final r = camera.right, d = camera.depthRow, e = camera.eye;
    // Telltale world → the exe's view space (x right, y up, z depth):
    // flutter_scene's rows with z mirrored.
    final view = Matrix4.zero()
      ..setRow(0, Vector4(r.x, r.y, -r.z, -r.dot(e)))
      ..setRow(1, Vector4(up.x, up.y, -up.z, -up.dot(e)))
      ..setRow(2, Vector4(d.x, d.y, -d.z, d.w))
      ..setRow(3, Vector4(0, 0, 0, 1));
    final cam = TileCamera(
      view: view,
      near: camera.near,
      far: camera.far,
      tanHalfFovY: 1 / camera.p11,
      aspect: camera.p11 / camera.p00,
    );
    final receivers = <int, ReceiverGrid>{};
    ReceiverGrid receiversOf(int k) => receivers[k] ??= () {
      final g = ReceiverGrid(cam);
      final seen = <String>{};
      for (final rc in _receivers) {
        if (rc.lightMask & (1 << k) == 0 || !seen.add(rc.agent)) continue;
        final b = bounds.byAgent[rc.agent];
        if (b != null && !_visible(b.node)) continue;
        // No body or no mesh bounds (not in the shared bounds, a mesh
        // without its sliced box): it receives everywhere, uncull'd.
        final sphere = b == null ? null : bounds.receiverSphere(b);
        if (sphere case (final c, final rad)) {
          g.addSphere(c, rad);
        } else {
          g.addEverywhere();
        }
      }
      return g;
    }();
    final lightGrids = <int, LightGrid>{};
    for (final (row, k, caster, a, b) in _tileJobs) {
      if (row >= rows) continue;
      final travel = _lights[k].light.direction;
      LightGrid grid;
      if (caster != null) {
        grid = LightGrid(receiversOf(k), travel);
        final corners = _corners(caster);
        if (corners != null) {
          grid.markCaster((corners[0] + corners[6]) * 0.5, corners);
        }
      } else {
        grid = lightGrids[k] ??= () {
          final g = LightGrid(receiversOf(k), travel);
          for (final (c, corners)
              in _cascadeCasters[k] ?? const <(Vector3, List<Vector3>)>[]) {
            g.markCaster(c, corners);
          }
          return g;
        }();
      }
      grid.writeRow(_tiles, row * tileTexels * 4, a, b);
    }
    _tilesStaged = true;
  }

  bool _tilesStaged = false;

  /// A map's tag in its row's tile texel w: the atlas's rows plus 16 × its
  /// light's index plus 256 × (its cascade + 1) (0 for a type-3 caster's
  /// map); tt_shadow_occlusion.glsl takes it apart.
  double _tileTag(int light, int cascade) =>
      _tileRows + 16.0 * light + 256.0 * (cascade + 1);

  /// Light [k]'s cascades this frame into [out] (0x681250): the casters
  /// drawn (visible, with sets to cast), their world box, the camera's
  /// cascade intervals ([cascadeSplits]) and each cascade's fit
  /// ([fitCascade]), from the last cascade to the first as the exe walks
  /// them; a cascade whose window misses the casters' box draws nothing. No
  /// caster drawn: no cascade (0x6819b6). Every cascade holds every caster's
  /// sets.
  void _cascades(
    int k,
    _ShadowLight s,
    ScreenCamera camera,
    List<RenderItem> Function(AgentBody c) castingItems,
    List<(int, int, ShadowFit, List<RenderItem>, double, double)> out,
  ) {
    final l = s.light;
    Vector3? mn, mx;
    final items = <RenderItem>[];
    for (final c in s.casters) {
      if (!_visible(c.node)) continue;
      if (castNow?.call(c.agent, l) == false) continue;
      final its = castingItems(c);
      if (its.isEmpty) continue;
      final corners = _corners(c);
      if (corners == null) continue;
      items.addAll(its);
      (_cascadeCasters[k] ??= []).add((
        (corners[0] + corners[6]) * 0.5,
        corners,
      ));
      for (final p in corners) {
        if (mn == null || mx == null) {
          mn = p.clone();
          mx = p.clone();
        } else {
          Vector3.min(mn, p, mn);
          Vector3.max(mx, p, mx);
        }
      }
    }
    if (mn == null || mx == null) return;
    final near = camera.near, far = camera.far;
    if (!(near > 0) || !(far > near)) return;
    final splits = cascadeSplits(
      near,
      far,
      l.shadowMaxDistance,
      l.shadowCascades,
    );
    for (var j = splits.length - 1; j >= 0; j--) {
      final (a, b) = splits[j];
      final slice = [
        // flutter_scene frame → Telltale frame (z mirrored).
        for (final p in camera.sliceCorners(a, b)) Vector3(p.x, p.y, -p.z),
      ];
      final fit = fitCascade(slice, mn, mx, l.direction, l.shadowBias);
      if (fit != null) out.add((k, j, fit, items, a, b));
    }
  }

  /// The caster's box corners in the Telltale frame this frame
  /// ([AgentBounds.corners]); null (with a warning once) for a degenerate
  /// transform.
  List<Vector3>? _corners(AgentBody c) {
    final corners = bounds.corners(c);
    if (corners == null &&
        bounds.degenerate(c) &&
        _warnedDegenerate.add(c.agent)) {
      warn?.call(
        'look: shadow caster ${c.agent} has a degenerate transform; '
        'its map is not drawn',
      );
    }
    return corners;
  }

  /// How far behind its caster a shadow is followed when culling: the map's
  /// receivers past the box's far plane read the caster's depth (the
  /// reference saturates), so a shadow reaches without limit along the
  /// light; 1 km is past every S1 camera's far plane (600).
  static const _shadowReach = 1000.0;

  /// Whether nothing [c] shadows can be in the camera's view: its box and the
  /// box moved [_shadowReach] along the light's [travel] (the convex volume
  /// its shadow can fall in) are wholly outside one plane of the view
  /// (left, right, bottom, top, or behind the eye). The exe culls no caster
  /// by the view: 0x680450 walks the frame's render list, which holds every
  /// render object (0x481860 adds the main view to each entry the camera's
  /// exclusion set doesn't name, 0x5f9d90), and the map pass has no frustum
  /// test (pass +0x48 = 0, 0x6aa970). So this only skips maps that change no
  /// pixel. Testing the box alone (until 2026-10-24) dropped casters standing
  /// just outside the frame whose shadows fall inside it: they popped in as
  /// the camera drifted (Ep103 sorenValleyDestroyed `cs_shellShock_12` at
  /// 12.26 s, Axel's shadow over Magnus; run 20261022-150129 dump 9).
  ///
  /// The shadow is followed only as far as a receiver can be: to the far
  /// side, along the light, of the box that holds every opaque item this
  /// frame ([_opaqueBox]); past it no surface reads the map, so that part
  /// of the volume changes no pixel either (perf: with the 1 km reach a
  /// caster anywhere above the ground and up-light of the view kept its map;
  /// TownFair's crowd drew 266 map items against 97 before 2026-10-24).
  bool _outOfView(AgentBody c, Matrix4 vp, Vector3 travel, Scene scene) {
    final corners = _corners(c);
    if (corners == null) return false;
    var left = 0, right = 0, below = 0, above = 0, behind = 0;
    final p = _corner;
    var reach = _shadowReach;
    if (_opaqueBox(scene) case final r?) {
      // The receivers' farthest extent along the light (Telltale frame: z
      // mirrored), less the caster's nearest.
      var far = double.negativeInfinity;
      for (var i = 0; i < 8; i++) {
        final x = i & 1 == 0 ? r.min.x : r.max.x;
        final y = i & 2 == 0 ? r.min.y : r.max.y;
        final z = -(i & 4 == 0 ? r.min.z : r.max.z);
        final d = x * travel.x + y * travel.y + z * travel.z;
        if (d > far) far = d;
      }
      var near = double.infinity;
      for (final t in corners) {
        final d = t.x * travel.x + t.y * travel.y + t.z * travel.z;
        if (d < near) near = d;
      }
      reach = (far - near).clamp(0.0, _shadowReach);
    }
    final dx = travel.x * reach, dy = travel.y * reach, dz = travel.z * reach;
    for (var i = 0; i < 2 * corners.length; i++) {
      final t = corners[i % corners.length];
      final k = i < corners.length ? 0.0 : 1.0;
      // Telltale frame → flutter_scene's (z mirrored); the clip-space
      // half-spaces x + w ≥ 0 … hold for points behind the eye too.
      vp.transform(
        p..setValues(t.x + k * dx, t.y + k * dy, -(t.z + k * dz), 1),
      );
      if (p.w <= 0) behind++;
      if (p.x + p.w < 0) left++;
      if (p.w - p.x < 0) right++;
      if (p.y + p.w < 0) below++;
      if (p.w - p.y < 0) above++;
    }
    final n = 2 * corners.length;
    return behind == n || left == n || right == n || below == n || above == n;
  }

  static final _corner = Vector4.zero();

  /// The world box (flutter_scene frame) holding every opaque item this
  /// frame: their bounds, and a skinned agent's culling box for its items;
  /// null when an opaque item has neither (then shadows reach the full
  /// [_shadowReach]). Made once per [render], when first asked. The bounded
  /// items' part, the agents and whether an item has neither are kept while
  /// no item's bounds or material changed (flutter_scene P29's
  /// boundsRevision, [noteMaterials]; perf: a walk over every item each
  /// frame); the agents' boxes are taken each frame.
  Aabb3? _opaqueBox(Scene scene) {
    if (identical(_opaqueBoxFrame, scene)) return _opaqueBoxNow;
    _opaqueBoxFrame = scene;
    final rs = scene.renderScene;
    // The opaque items, by agent box or own bounds, kept while the item set
    // and the materials stay (no lookup per item per frame); their bounds'
    // union kept while no item's bounds changed.
    if (!identical(_keptScene, rs) ||
        _keptStructure != rs.structureRevision ||
        _keptMaterials != _materialsVersion ||
        _keptChanges != RenderItem.materialChanges) {
      _keptScene = rs;
      _keptStructure = rs.structureRevision;
      _keptMaterials = _materialsVersion;
      _keptChanges = RenderItem.materialChanges;
      _keptBounds = -1;
      final owners = <AgentBody>{};
      final boxed = <RenderItem>[];
      var loose = false;
      for (final it in rs.items) {
        if (!_opaque.containsKey(it.material)) continue;
        if (it.worldBounds != null) {
          boxed.add(it);
        } else if (bounds.ownerOf(it) case final ob?) {
          owners.add(ob);
        } else {
          // Unbounded now; a later bounds change moves it to the boxed list
          // (the bounds revision covers bounded ↔ unbounded too: P29).
          boxed.add(it);
        }
      }
      _keptOwners = owners.toList();
      _keptItems = boxed;
      _keptLoose = loose;
    }
    if (_keptBounds != rs.boundsRevision) {
      _keptBounds = rs.boundsRevision;
      final kept = _keptBox;
      kept.min.setValues(double.infinity, double.infinity, double.infinity);
      kept.max.setValues(
        double.negativeInfinity,
        double.negativeInfinity,
        double.negativeInfinity,
      );
      var usable = !_keptLoose;
      for (final it in _keptItems) {
        final b = it.worldBounds;
        if (b == null) {
          // No bounds of its own: an agent's box must hold it.
          final ob = bounds.ownerOf(it);
          if (ob == null) {
            usable = false;
            break;
          }
          if (!_keptOwners.contains(ob)) _keptOwners = [..._keptOwners, ob];
          continue;
        }
        if (!b.min.x.isFinite ||
            !b.min.y.isFinite ||
            !b.min.z.isFinite ||
            !b.max.x.isFinite ||
            !b.max.y.isFinite ||
            !b.max.z.isFinite) {
          usable = false;
          break;
        }
        Vector3.min(kept.min, b.min, kept.min);
        Vector3.max(kept.max, b.max, kept.max);
      }
      _keptUsable = usable;
    }
    if (!_keptUsable) return _opaqueBoxNow = null;
    final box = _opaqueBoxScratch
      ..min.setFrom(_keptBox.min)
      ..max.setFrom(_keptBox.max);
    for (final ob in _keptOwners) {
      final b = bounds.cullBox(ob);
      if (b == null ||
          !b.min.x.isFinite ||
          !b.min.y.isFinite ||
          !b.min.z.isFinite ||
          !b.max.x.isFinite ||
          !b.max.y.isFinite ||
          !b.max.z.isFinite) {
        return _opaqueBoxNow = null;
      }
      Vector3.min(box.min, b.min, box.min);
      Vector3.max(box.max, b.max, box.max);
    }
    if (!box.min.x.isFinite) return _opaqueBoxNow = null;
    return _opaqueBoxNow = box;
  }

  /// A look swapped a material (a variant): the opaque items may differ.
  void noteMaterials() => _materialsVersion++;
  int _materialsVersion = 0;
  Object? _keptScene;
  int _keptBounds = -1,
      _keptMaterials = -1,
      _keptStructure = -1,
      _keptChanges = -1;

  /// The scene's items with an opaque TtMesh material ([_opaque]), in scene
  /// order: what the occlusion passes walk. Kept while the item set, the
  /// materials registered here and every item's material hold (flutter_scene
  /// P31; perf: no material lookup per scene item per frame).
  List<RenderItem> _opaqueItemsIn(RenderScene rs) {
    if (!identical(_listScene, rs) ||
        _listStructure != rs.structureRevision ||
        _listMaterials != _materialsVersion ||
        _listChanges != RenderItem.materialChanges) {
      _listScene = rs;
      _listStructure = rs.structureRevision;
      _listMaterials = _materialsVersion;
      _listChanges = RenderItem.materialChanges;
      _opaqueList = [
        for (final it in rs.items)
          if (_opaque.containsKey(it.material)) it,
      ];
    }
    return _opaqueList;
  }

  Object? _listScene;
  int _listStructure = -1, _listMaterials = -1, _listChanges = -1;
  List<RenderItem> _opaqueList = const [];
  List<RenderItem> _keptItems = const [];
  bool _keptLoose = false;
  final _keptBox = Aabb3();
  List<AgentBody> _keptOwners = const [];
  bool _keptUsable = false;

  Object? _opaqueBoxFrame;
  Aabb3? _opaqueBoxNow;
  final _opaqueBoxScratch = Aabb3();

  /// Whether [n] and its ancestors are visible, memoized for the frame.
  bool _visible(Node n) {
    final known = _visibleMemo[n];
    if (known != null) return known;
    final p = n.parent;
    final v = n.visible && (p == null || _visible(p));
    _visibleMemo[n] = v;
    return v;
  }

  final _visibleMemo = Map<Node, bool>.identity();
}

/// This frame's depth prepass, as the merged occlusion pass left it
/// ([TtShadows.afterPrepass]): the depth-stencil (stored), its compare, the
/// camera the occlusion pass drew with, and the items it drew (through the
/// geometry's vertex stage, no depth offsets).
class PrepassDepth {
  PrepassDepth(
    this.depthStencil,
    this.depthCompare,
    this.viewProjection,
    this.cameraPosition,
    this.items,
  );
  final gpu.Texture depthStencil;
  final gpu.CompareFunction depthCompare;
  final Matrix4 viewProjection;
  final Vector3 cameraPosition;
  final Set<RenderItem> items;
}

/// The occlusion buffer's targets at one render size: [a] the pass's output
/// (RGBA32F: depth, packed depth, n.x, occlusion), [b] the horizontal
/// filter's, [c] the vertical one's (RT10 as receivers read it: RGBA8).
/// [exeLayout]: [a] and [b] in the exe's RT10 layout (the packed depth's
/// bytes in r, g) and [centre] holds the unpacked depth the filter reads at
/// its centre (the exe's sLinearDepthMap); [rgba8] (the mcsm6 engine): RGBA8
/// as the exe's and R32F, else RGBA32F.
class _OcclusionTargets {
  _OcclusionTargets(
    this.width,
    this.height, {
    required bool exeLayout,
    required bool rgba8,
  }) : a = _target(width, height, rgba8 ? _rgba8 : _rgba32f),
       b = _target(width, height, rgba8 ? _rgba8 : _rgba32f),
       centre = !exeLayout
           ? null
           : _target(
               width,
               height,
               rgba8 ? gpu.PixelFormat.r32Float : _rgba32f,
             ),
       c = _target(width, height, gpu.PixelFormat.r8g8b8a8UNormInt),
       depth = gpu.gpuContext.createTexture(
         gpu.StorageMode.deviceTransient,
         width,
         height,
         format: gpu.gpuContext.defaultDepthStencilFormat,
         enableRenderTargetUsage: true,
         enableShaderReadUsage: false,
       );
  final int width, height;
  final gpu.Texture a, b, c, depth;
  final gpu.Texture? centre;

  static const _rgba8 = gpu.PixelFormat.r8g8b8a8UNormInt;
  static const _rgba32f = gpu.PixelFormat.r32g32b32a32Float;

  static gpu.Texture _target(int w, int h, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w,
        h,
        format: f,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
}

/// Whether `Scene.render(camera, canvas, viewport: [viewport], pixelRatio:
/// [pixelRatio])`, called next in this paint, re-presents the previous image
/// instead of drawing: flutter_scene's GPU pacing, with
/// [Scene.maxGpuFramesInFlight] frames still running (0.24.3's `holdFrame`,
/// scene.dart 2246–2258, for one screen view). Such a frame draws nothing new,
/// so its shadow maps would be wasted, and [TtShadows.render] would advance
/// the info ring and upload the skins' joint rings under frames still in
/// flight. Exact within one synchronous paint: completions arrive through the
/// event loop, and submissions made in between can't lower the count.
bool sceneHoldsFrame(Scene scene, ui.Rect viewport, {double? pixelRatio}) {
  if (scene.maxGpuFramesInFlight <= 0) return false;
  // The display-frame key renderViews will begin with (renders sharing it
  // pace together); setting it early changes nothing else.
  final scheduler = SchedulerBinding.instance;
  rendererSubmissions.beginFrame(
    scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? scheduler.currentSystemFrameTimeStamp
        : null,
  );
  if (rendererSubmissions.priorFramesInFlight < scene.maxGpuFramesInFlight) {
    return false;
  }
  // It re-presents only a previous image of this frame's size.
  final dpr =
      pixelRatio ??
      ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ??
      1.0;
  final scale = dpr * scene.renderScale * scene.adaptiveRenderScale;
  final previous = scene.surface.lastSwapchainColorTexture(0);
  return previous != null &&
      previous.width == (viewport.width * scale).ceil() &&
      previous.height == (viewport.height * scale).ceil();
}
