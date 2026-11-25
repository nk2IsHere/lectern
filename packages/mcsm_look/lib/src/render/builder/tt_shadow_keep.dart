part of 'tt_frame_builder.dart';

/// One shadow map of a frame: its light (index among the shadow lights), its
/// cascade (−1: a type-3 caster's), fit, casters and eye (flutter_scene
/// frame); kept and refilled each frame.
final class _ShadowMap {
  int k = 0, cascade = -1;
  late ShadowFit fit;
  final casters = KeptList<_ShadowAgent>();
  final eye = Vector3.zero();
}

/// What the shadow passes fill each frame, kept from frame to frame (the one
/// builder's spec, fold 3b). One call of [_TtShadowPlan._shadowPasses] reads
/// it whole before the next, as a frame's scenes are built one at a time.
final class _ShadowScratch {
  final lights = KeptList<TtLight>();
  final maps = <_ShadowMap>[];
  final casters = KeptList<_ShadowAgent>();
  final gobos = KeptList<TtLight>();
  final goboAfter = KeptList<bool>();
  final receiving = KeptSet<_ShadowSet>.identity();
  final casterDraws = KeptList<DrawPlan>();
  final occlusion = KeptList<DrawPlan>();
  final passes = KeptList<PassPlan>();
  final mid = Vector3.zero(), mn = Vector3.zero(), mx = Vector3.zero();
  final sample = Matrix4.zero(), toSample = Matrix4.zero();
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

/// A view's shadow blocks, written in place each frame and bound by role
/// (the plan codec sends a role's bytes again when they change), and its
/// occlusion pass's attachments while their targets hold.
final class _ShadowView {
  _ShadowView(this.rows);
  final Float32List rows;
  late final Uint8List rowsBytes = rows.buffer.asUint8List();
  final prepass = Float32List(4);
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

/// A set's caster draw into one map tile, kept while the set's draw and the
/// tile hold; its FrameInfo (the light's camera) and TtDepthParams written
/// in place and bound by role.
final class _CasterMemo {
  _CasterMemo(this.info, this.infoRole, this.depthRole);
  final Float32List info;
  late final Uint8List infoBytes = info.buffer.asUint8List();
  final depth = Float32List(24);
  late final Uint8List depthBytes = depth.buffer.asUint8List();
  final FrameRole infoRole, depthRole;
  DrawPlan? draw, setDraw;
  int tx = -1, ty = -1;
}

extension _TtShadowKeep on TtFrameBuilder {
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
      _shadowScratch.views[_view] ??= _ShadowView(Float32List(rows));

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
    return File(sliceFile(slice, 'textures/$stem.png')).existsSync()
        ? stem
        : null;
  }

  /// The atlas's colour and depth target names for a grid of [cols] ×
  /// [rows] tiles, named by the grid whatever the view's size: a scene
  /// drawn after this one in the frame (S1's views, its render textures'
  /// views) reuses it only at the same grid.
  (String, String) _atlasNames(int cols, int rows) =>
      _shadowScratch.atlasNames[cols * 1024 + rows] ??= _atlasNamesOf(
        cols,
        rows,
      );

  // alloc-cold: once per grid.
  (String, String) _atlasNamesOf(int cols, int rows) {
    final n = 'shadow_atlas_${cols}x$rows';
    return (n, '${n}_depth');
  }

  /// [set]'s caster draw into map [i]'s tile ([tx], [ty]) seen from [vp]
  /// and [eye]: last frame's while the set's draw and the tile hold, its
  /// camera and depth parameters this frame's by its roles.
  DrawPlan _casterDraw(
    _ShadowSet set,
    int i,
    int tx,
    int ty,
    Matrix4 vp,
    Vector3 eye,
  ) {
    // By the set's params (its set state's, kept while the set is), then
    // the view and the map: a set's roles are made once.
    final byView = _casterMemos[set.params] ??= {};
    // alloc: once per set and view
    final list = byView[_view] ??= [];
    while (list.length <= i) {
      // alloc: once per set, view and map index
      list.add(null);
    }
    final from = set.draw.vertexResources;
    final block = from.blocks['FrameInfo']!;
    final bytes = _frameBlocks[block] ?? block;
    var m = list[i];
    if (m == null || m.info.length * 4 != bytes.length) {
      m = list[i] = _newCasterMemo(bytes.length ~/ 4);
    }
    // This frame's FrameInfo: the set's own with the camera members
    // replaced (unskinned: from float 0, skinned: after the model matrix).
    final info = m.info, at = info.length == 44 ? 16 : 0;
    m.infoBytes.setRange(0, bytes.length, bytes);
    info
      ..setRange(at, at + 16, vp.storage)
      ..[at + 16] = eye.x
      ..[at + 17] = eye.y
      ..[at + 18] = eye.z;
    _frameBlocks[m.infoRole.block] = m.infoBytes;
    _TtShadowPlan._depthParamsInto(set.params, m.depth);
    _frameBlocks[m.depthRole.block] = m.depthBytes;
    if (!identical(m.setDraw, set.draw) || m.tx != tx || m.ty != ty) {
      m
        ..setDraw = set.draw
        ..tx = tx
        ..ty = ty
        ..draw = _casterDrawOf(set, tx, ty, m);
    }
    return m.draw!;
  }

  // alloc-cold: once per set, view and map index.
  _CasterMemo _newCasterMemo(int floats) {
    final n = _casterRoles++;
    return _CasterMemo(
      Float32List(floats),
      FrameRole('S1 caster FrameInfo $n'),
      FrameRole('S1 caster TtDepthParams $n'),
    );
  }

  // alloc-cold: a set whose caster draw changed.
  DrawPlan _casterDrawOf(_ShadowSet set, int tx, int ty, _CasterMemo m) {
    const tile = _TtShadowPlan._tile;
    final r = set.draw.vertexResources;
    return DrawPlan(
      label: 'caster ${set.draw.label}',
      vertex: set.draw.vertex,
      pixel: 'S1/TtShadowCasterFragment.frag',
      geometry: set.draw.geometry,
      state: DrawState(
        cull: set.doubleSided ? 'none' : 'back',
        frontCounterClockwise: true,
        blends: const [Blend()],
      ),
      viewport: [
        tx * tile + 1.0,
        ty * tile + 1.0,
        tile - 2.0,
        tile - 2.0,
        0,
        1,
      ],
      vertexResources: StageResources(
        blocks: {...r.blocks, 'FrameInfo': m.infoRole.block},
        textures: r.textures,
        samplers: r.samplers,
      ),
      pixelResources: StageResources(
        blocks: {'TtDepthParams': m.depthRole.block},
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
  RenderPassPlan _filterPass(
    _ShadowView v,
    String name,
    String source,
    String target,
    double ax,
    double ay,
    double scale,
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
      ..[3] = 0
      ..[4] = width.toDouble()
      ..[5] = height.toDouble()
      ..[6] = 1 / width
      ..[7] = 1 / height;
    _frameBlocks[m.role.block] = m.infoBytes;
    return _pass(name, m.colors!, null, const [])..draws.add(m.draw);
  }

  // alloc-cold: once per view and size.
  _FilterMemo _filterMemoOf(String name, TextureRef from) {
    final role = FrameRole('S1 OcclusionFilterInfo $_view $name');
    return _FilterMemo(
      DrawPlan(
        label: name,
        vertex: 'S1/FullscreenVertex.vert',
        pixel: 'S1/TtShadowFilter8Fragment.frag',
        geometry: InlineGeometry(TtFrameBuilder._quad, 8, const {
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
