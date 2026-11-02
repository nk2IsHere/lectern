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
part 'shadow_binding.dart';
part 'shadow_render.dart';
part 'shadow_occlusion.dart';
part 'shadow_casters.dart';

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

  static final _depthBlockBytes = depthParams.length * 16;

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

  final _prepassForward = Float32List(4);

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

  final _filterRun = PassRun();

  bool _tilesStaged = false;

  /// How far behind its caster a shadow is followed when culling: the map's
  /// receivers past the box's far plane read the caster's depth (the
  /// reference saturates), so a shadow reaches without limit along the
  /// light; 1 km is past every S1 camera's far plane (600).
  static const _shadowReach = 1000.0;

  static final _corner = Vector4.zero();

  /// A look swapped a material (a variant): the opaque items may differ.
  void noteMaterials() => _materialsVersion++;
  int _materialsVersion = 0;
  Object? _keptScene;
  int _keptBounds = -1,
      _keptMaterials = -1,
      _keptStructure = -1,
      _keptChanges = -1;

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
