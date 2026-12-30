part of 'look_passes.dart';

/// One shadow map of a frame: its light (index among the shadow lights), its
/// cascade (−1: a type-3 caster's), fit, casters and eye (flutter_scene
/// frame); kept and refilled each frame.
final class _ShadowMap {
  int k = 0, cascade = -1;
  late ShadowFit fit;

  /// The fit of a type-3 light's caster, written each frame.
  final casterFit = ShadowFit.zero();
  final casters = KeptList<_ShadowAgent>();
  final eye = Vector3.zero();
}

/// What the shadow passes fill each frame, kept from frame to frame (the one
/// builder's spec, fold 3b). One call of [_TtShadowPlan._shadowPasses] reads
/// it whole before the next, as a frame's scenes are built one at a time.
final class _ShadowScratch {
  final lights = KeptList<TtLight>();

  /// The groups of [lights], of [gobos] and of the view's lights that cast
  /// (LookPasses._castLights) as bits.
  final lightMasks = _GroupMasks(), goboMasks = _GroupMasks();
  final castMasks = _GroupMasks();
  final maps = <_ShadowMap>[];

  /// The agents in the view that take the shadows of the maps.
  final receivers = KeptList<_ShadowAgent>();
  final casters = KeptList<_ShadowAgent>();
  final gobos = KeptList<TtLight>();
  final goboAfter = KeptList<bool>();
  final receiving = KeptSet<_ShadowSet>.identity();
  final casterDraws = KeptList<DrawPlan>();

  /// Each caster draw's skin once record, at its place in [casterDraws].
  final casterOnces = KeptList<_DrawOnce>();
  final occlusion = KeptList<DrawPlan>();

  /// The occlusion pass's surface draws, after its depth draws in
  /// [occlusion].
  final occlusionSurfaces = KeptList<DrawPlan>();

  /// The depth draws of the sets with such a surface, which follow the ones
  /// that write the linear depth themselves.
  final occlusionDepths = KeptList<DrawPlan>();

  /// The depth draws of the sets with an alpha test, which follow whole ones.
  final occlusionCuts = KeptList<DrawPlan>();
  final passes = KeptList<PassPlan>();
  final mid = Vector3.zero(), mn = Vector3.zero(), mx = Vector3.zero();
  final sample = Matrix4.zero(), toSample = Matrix4.zero();
  final toNdc = Matrix4.zero();
  final row = Vector4.zero();

  /// Each projector texture's stem when the slice has its picture, else
  /// null: the file is looked for once.
  final goboStems = <String, String?>{};

  /// The atlas's target names by its grid (columns · 1024 + rows).
  final atlasNames = <int, (String, String)>{};

  /// Target specs by format and size, made once.
  final specs = <String, Map<int, TargetSpec>>{};

  /// The screen camera of the last view transform, while the transform's
  /// values hold.
  ScreenCamera? camera;
  final cameraAt = Float32List(16);

  /// Each view's blocks and attachments (by its label).
  final views = <String, _ShadowView>{};

  /// The map at [i], made the first time.
  _ShadowMap map(int i) {
    // alloc: once per map index
    while (maps.length <= i) {
      maps.add(_ShadowMap());
    }
    return maps[i];
  }
}

/// Whether [name] is a pass that S1's pulled layout draws for a view beside the
/// shown scene's, a UI scene or a render texture.
bool _rowPassOfView(String name) =>
    name.startsWith('main ') ||
    name.startsWith('rtt ') ||
    name.startsWith('shadow_maps ') ||
    name.startsWith('occlusion ');

/// A view's shadow blocks, written in place each frame and bound by role
/// (the plan codec sends a role's bytes again when they change), and its
/// occlusion pass's attachments while their targets hold.
final class _ShadowView {
  // alloc-cold: once per view
  _ShadowView(this.rows, String view)
    // alloc: once per view
    : cellTarget = 'occlusion_cells $view',
      // alloc: once per view
      cellRole = FrameRole('S1 OcclusionCells $view'),
      // alloc: once per view
      mapsPass = view == 'main' ? 'shadow_maps' : 'shadow_maps $view',
      // alloc: once per view
      occlusionPass = view == 'main' ? 'occlusion' : 'occlusion $view';

  /// The names of the view's passes. The runner keeps the buffers of a pulled
  /// pass by its name, so two views of a frame must not share one.
  final String mapsPass, occlusionPass;
  final Float32List rows;
  late final Uint8List rowsBytes = rows.buffer.asUint8List();

  /// The maps listed per cell of each light's plane, built each frame. The
  /// cells' target has one row of texels per light. It is filled from the
  /// bytes of [cellRole], which a ring of three blocks gives the plan.
  // alloc: once per view
  final cells = OcclusionCells(_TtShadowPlan._maxLights);
  final String cellTarget;
  final FrameRole cellRole;
  // alloc: once per view
  late final cellTexture = TargetTexture(cellTarget);
  // alloc: once per view
  final cellRing = BlockRing();
  // alloc: once per view
  final cellBytes = <Uint8List?>[];
  // alloc: once per view
  final cellSpecs = <TargetSpec?>[];
  final prepass = Float32List(12);
  late final Uint8List prepassBytes = prepass.buffer.asUint8List();
  List<Attachment>? colors;
  Attachment? depth;
  double far = double.nan;
  String? occA, linearDepth, occCentre, depthName;
  final filters = <String, _FilterMemo>{};
  final atlas = <String, (List<Attachment>, Attachment)>{};
}

/// An occlusion filter pass's draw, kept while its size and inputs hold;
/// its OcclusionFilterInfo written in place and bound by [role].
final class _FilterMemo {
  _FilterMemo(this.draw, this.info, this.role, this.width, this.height);
  final DrawPlan draw;
  final Float32List info;
  late final Uint8List infoBytes = info.buffer.asUint8List();
  final FrameRole role;
  final int width, height;
  List<Attachment>? colors;
  String? target;
}

/// A set's caster draw into one map tile, kept while the set's draw, the
/// tile and its roles hold.
final class _CasterMemo {
  DrawPlan? draw, setDraw;

  /// [draw]'s skin once record.
  _DrawOnce? once;
  _CasterInfo? info;
  int tx = -1, ty = -1;
}

/// A map's FrameInfo for the casters whose own FrameInfo is one block: that
/// block's bytes with the light's camera in place of the view's, written once
/// a frame and bound by [role]. The casters of a map share it.
final class _CasterInfo {
  _CasterInfo(this.info, this.role);
  final Float32List info;
  late final Uint8List bytes = info.buffer.asUint8List();
  final FrameRole role;

  /// The frame of the slots that last wrote [info].
  int frame = -1;
}

extension _TtShadowKeep on LookPasses {
  /// [format]'s target spec of [w] × [h], one object per size.
  TargetSpec _spec(int w, int h, String format) =>
      // alloc: once per format and size
      (_shadowScratch.specs[format] ??= {})[w * 65536 + h] ??= TargetSpec(
        w,
        h,
        format,
      );

  /// The screen camera of [vp]: last frame's while [vp]'s values hold.
  ScreenCamera _screenCamera(Matrix4 vp) {
    final k = _shadowScratch, at = k.cameraAt, m = vp.storage;
    final had = k.camera;
    if (had != null) {
      var same = true;
      for (var i = 0; i < 16; i++) {
        if (at[i] != m[i]) {
          same = false;
          break;
        }
      }
      if (same) return had;
    }
    at.setAll(0, m);
    // alloc: a camera that moved
    return k.camera = ScreenCamera.fromViewProjection(vp);
  }

  /// The view's shadow blocks, made the first time.
  _ShadowView _shadowView(int rows) =>
      // alloc: once per view
      _shadowScratch.views[_view] ??= _ShadowView(Float32List(rows), _view);

  /// Declares [v]'s target of the cells of its first [lights] lights,
  /// filled with this frame's cells.
  void _cellTarget(_ShadowView v, Map<String, TargetSpec> targets, int lights) {
    final n = math.max(lights, 1);
    while (v.cellBytes.length <= n) {
      // alloc: once per light count
      v.cellBytes.add(null);
      v.cellSpecs.add(null);
    }
    final words = v.cells.words;
    // alloc: once per light count
    final bytes = v.cellBytes[n] ??= words.buffer.asUint8List(
      0,
      n * OcclusionCells.cells * 8,
    );
    giveRole(_frameBlocks, v.cellRole, v.cellRing.give(bytes, _slots.frame)!);
    // alloc: once per light count
    targets[v.cellTarget] = v.cellSpecs[n] ??= TargetSpec(
      OcclusionCells.cells ~/ 2,
      n,
      'R32G32B32A32_UINT',
      initial: v.cellRole.block,
    );
  }

  /// A projector texture's stem (Spot Texture without `.d3dtx`) when the
  /// slice has its picture, else null.
  String? _goboStem(String tex) {
    final stems = _shadowScratch.goboStems;
    if (stems.containsKey(tex)) return stems[tex];
    return stems[tex] = _goboStemOf(tex);
  }

  // alloc-cold: once per projector texture.
  String? _goboStemOf(String tex) {
    final stem = tex.replaceAll(RegExp(r'\.d3dtx$', caseSensitive: false), '');
    return sliceGameFile(slice, 'textures/$stem.ktx2') != null ? stem : null;
  }

  /// The atlas's colour and depth target names for a grid of [cols] ×
  /// [rows] tiles, named by the grid and the tile whatever the view's size: a
  /// scene drawn after this one in the frame (S1's views, its render textures'
  /// views) reuses it only at the same ones.
  (String, String) _atlasNames(int cols, int rows) =>
      _shadowScratch.atlasNames[(_tile + cols) * 1024 + rows] ??= _atlasNamesOf(
        cols,
        rows,
      );

  // alloc-cold: once per grid.
  (String, String) _atlasNamesOf(int cols, int rows) {
    final n = 'shadow_atlas_${cols}x${rows}_$_tile';
    return (n, '${n}_depth');
  }

  /// The memo of [set]'s caster draw into map [i]'s tile ([tx], [ty]) seen
  /// from [vp] and [eye]: last frame's draw while the set's draw, the tile
  /// and its roles hold. Its FrameInfo is the map's ([_casterInfo]). Its
  /// pixel stage reads the members of the set's MaterialParams that it needs
  /// from the material rows of the pulled pass. With [size] it covers a map of
  /// that many texels a side instead.
  _CasterMemo _casterDraw(
    _ShadowSet set,
    int i,
    int tx,
    int ty,
    Matrix4 vp,
    Vector3 eye, {
    int? size,
  }) {
    // By the set's params (its set state's, kept while the set is), then
    // the view and the map.
    var list = set.memos;
    if (list == null || set.memosView != _view) {
      // alloc: once per set and view
      list = (_casterMemos[set.params] ??= {})[_view] ??= [];
      set
        ..memos = list
        ..memosView = _view;
    }
    while (list.length <= i) {
      // alloc: once per set, view and map index
      list.add(null);
    }
    // alloc: once per set, view and map index
    final m = list[i] ??= _CasterMemo();
    final info = _casterInfo(set, i, vp, eye);
    if (!identical(m.setDraw, set.draw) ||
        !identical(m.info, info) ||
        m.tx != tx ||
        m.ty != ty) {
      m
        ..setDraw = set.draw
        ..info = info
        ..tx = tx
        ..ty = ty
        ..draw = _casterDrawOf(set, tx, ty, info.role, size)
        ..once = null;
    }
    return m;
  }

  /// Map [i]'s FrameInfo for the casters whose own FrameInfo is [set]'s,
  /// written the first time a frame asks: the block's bytes with the
  /// camera members replaced by [vp] and [eye] (unskinned: from float 0,
  /// skinned: after the model matrix).
  _CasterInfo _casterInfo(_ShadowSet set, int i, Matrix4 vp, Vector3 eye) {
    final block = set.frameInfo;
    var list = set.infos;
    if (list == null || set.infosView != _view) {
      // alloc: once per view and FrameInfo block
      list = (_casterInfos[_view] ??= HashMap.identity())[block] ??= [];
      set
        ..infos = list
        ..infosView = _view;
    }
    while (list.length <= i) {
      // alloc: once per view, block and map index
      list.add(null);
    }
    final frame = _slots.frame;
    var c = list[i];
    if (c != null && c.frame == frame) return c;
    final bytes = _frameBlocks[block] ?? block;
    if (c == null || c.info.length * 4 != bytes.length) {
      c = list[i] = _newCasterInfo(bytes.length ~/ 4);
    }
    c.frame = frame;
    final info = c.info, at = info.length == 44 ? 16 : 0;
    c.bytes.setRange(0, bytes.length, bytes);
    info
      ..setRange(at, at + 16, vp.storage)
      ..[at + 16] = eye.x
      ..[at + 17] = eye.y
      ..[at + 18] = eye.z;
    giveRole(_frameBlocks, c.role, c.bytes);
    return c;
  }

  // alloc-cold: once per view, FrameInfo block and map index.
  _CasterInfo _newCasterInfo(int floats) => _CasterInfo(
    Float32List(floats),
    FrameRole('S1 caster FrameInfo ${_casterRoles++}'),
  );

  // alloc-cold: a set whose caster draw changed.
  DrawPlan _casterDrawOf(
    _ShadowSet set,
    int tx,
    int ty,
    FrameRole info, [
    int? size,
  ]) {
    final tile = _tile;
    final r = set.draw.vertexResources;
    return DrawPlan(
      label: 'caster ${set.draw.label}',
      vertex: set.draw.vertex,
      pixel: set.caster,
      geometry: set.draw.geometry,
      state: DrawState(
        cull: set.doubleSided || size != null ? 'none' : 'back',
        frontCounterClockwise: true,
        blends: const [Blend()],
      ),
      viewport: size != null
          ? [0, 0, size.toDouble(), size.toDouble(), 0, 1]
          : [tx * tile + 1.0, ty * tile + 1.0, tile - 2.0, tile - 2.0, 0, 1],
      vertexResources: StageResources(
        blocks: {...r.blocks, 'FrameInfo': info.block},
        textures: r.textures,
        samplers: r.samplers,
      ),
      pixelResources: StageResources(
        blocks: {
          'MaterialParams': set.draw.pixelResources.blocks['MaterialParams']!,
        },
        textures: {
          'diffuse_map': set.draw.pixelResources.textures['diffuse_map']!,
        },
        samplers: {0: set.draw.pixelResources.samplers[0]!},
      ),
    );
  }

  /// One FX_OcclusionFilter pass from [source] into [target] along
  /// ([ax], [ay]), with the centre depth: its draw last frame's while the
  /// view's size holds, its OcclusionFilterInfo this frame's by its role.
  /// [scale] is the axis's step scale and [reach] the smooth filter's reach
  /// along an edge over the exe's, 0 for the exe's taps.
  RenderPassPlan _filterPass(
    _ShadowView v,
    String name,
    String source,
    String target,
    double ax,
    double ay,
    double scale,
    double reach,
  ) {
    var m = v.filters[name];
    final into = _n(target), from = _tex(source);
    if (m == null ||
        m.width != width ||
        m.height != height ||
        !identical(m.draw.pixelResources.textures['occlusion_in'], from) ||
        !identical(
          m.draw.pixelResources.textures['centre_depth'],
          _tex('occ_centre'),
        )) {
      m = v.filters[name] = _filterMemoOf(name, from);
    }
    if (m.target != into) {
      m
        ..target = into
        // alloc: a filter whose target changed
        ..colors = [Attachment(into)];
    }
    m.info
      ..[0] = ax
      ..[1] = ay
      ..[2] = scale
      ..[3] = reach
      ..[4] = width.toDouble()
      ..[5] = height.toDouble()
      ..[6] = 1 / width
      ..[7] = 1 / height;
    giveRole(_frameBlocks, m.role, m.infoBytes);
    return _pass(name, m.colors!, null, const [])..draws.add(m.draw);
  }

  // alloc-cold: once per view and size.
  _FilterMemo _filterMemoOf(String name, TextureRef from) {
    final role = FrameRole('S1 OcclusionFilterInfo $_view $name');
    return _FilterMemo(
      DrawPlan(
        label: name,
        vertex: LookPrograms.screen,
        pixel: LookPrograms.occlusionFilter,
        geometry: InlineGeometry(LookPasses._quad, 8, const {
          0: ('R32G32_FLOAT', 0),
        }, 6),
        state: const DrawState(
          cull: 'none',
          depthTest: false,
          depthWrite: false,
          blends: [Blend()],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        vertexResources: StageResources(),
        pixelResources: StageResources(
          blocks: {'OcclusionFilterInfo': role.block},
          textures: {'occlusion_in': from, 'centre_depth': _tex('occ_centre')},
          samplers: {
            0: _TtShadowPlan._nearestClamp,
            1: _TtShadowPlan._nearestClamp,
          },
        ),
      ),
      Float32List(8),
      role,
      width,
      height,
    );
  }
}
