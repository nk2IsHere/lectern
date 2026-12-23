part of 'look_passes.dart';

// The ambient occlusion of a scene that a look lights anew, from the depth of
// its prepass (post/view_occlusion.frag). The main pass reads it once per texel
// of a surface.

const _viewOpen = 'view_occlusion', _viewOpenRaw = 'view_occlusion_raw';

/// The units of length in which a thing takes light from a place, the largest
/// reach as a share of the view's height and the steps to each side.
const _openReach = 1.1, _openMost = 0.3, _openSteps = 5.0;

/// The lines of a view from which on the pass has half of its size.
const _openHalf = 1500;

final class _ViewOcclusionState {
  static final role = FrameRole('S1 ViewOcclusion');
  final block = Float32List(8);
  late final bytes = block.buffer.asUint8List();
  late final blocks = {'ViewOcclusion': role.block};

  /// The names of the targets, of their attachments and of the textures of the
  /// tag [tag].
  String? tag;
  List<Attachment> raw = const [], colour = const [];
  Map<String, TextureRef> depth = const {}, source = const {};
  int width = 0, height = 0;
  TargetSpec? size;
}

extension _TtViewOcclusion on LookPasses {
  /// The pixels of the view to a side of a pixel of the occlusion.
  int get _openScale => height >= _openHalf ? 2 : 1;

  /// The passes of the occlusion of the view of [camera], or null in a scene
  /// whose look has none. They read the linear depth of the prepass.
  List<PassPlan>? _occlusionPasses(MirroredCamera camera) {
    final power = _sunlit?.light.occlusion ?? 0;
    if (power <= 0) return null;
    final o = _open, scale = _openScale;
    if (o.tag != _tag) _nameOpen();
    if (o.width != width || o.height != height) _sizeOpen(scale);
    final c = _screenCamera(camera.transform), b = o.block;
    _TtShadowPlan._put4(
      b,
      0,
      1 / c.p00,
      1 / c.p11,
      width.toDouble(),
      height.toDouble(),
    );
    _TtShadowPlan._put4(
      b,
      4,
      _openReach,
      scale.toDouble(),
      _openMost * height,
      _openSteps,
    );
    giveRole(
      _frameBlocks,
      _ViewOcclusionState.role,
      _slots.roleCopy(_ViewOcclusionState.role, o.bytes),
    );
    final all = _context.passes, at = all.length;
    _context
      ..target(o.raw[0].target, o.size!)
      ..target(o.colour[0].target, o.size!)
      ..screenOf(
        _viewOpenRaw,
        'post/screen.vert',
        LookPrograms.viewOcclusion,
        colors: o.raw,
        blocks: o.blocks,
        textures: o.depth,
        samplers: const {},
      )
      ..screenOf(
        _viewOpen,
        'post/screen.vert',
        LookPrograms.viewOcclusionBlur,
        colors: o.colour,
        textures: o.source,
        samplers: const {},
      );
    // alloc: the display steps are made each frame
    final passes = all.sublist(at);
    all.length = at;
    return passes;
  }

  // alloc-cold: once per target tag.
  void _nameOpen() => _open
    ..tag = _tag
    ..width = 0
    ..raw = [
      Attachment(_n(_viewOpenRaw), clear: const [1, 1, 1, 1]),
    ]
    ..colour = [
      Attachment(_n(_viewOpen), clear: const [1, 1, 1, 1]),
    ]
    ..depth = {'depth': _tex('linear_depth')}
    ..source = {'source': _tex(_viewOpenRaw)};

  // alloc-cold: a change of the view's size.
  void _sizeOpen(int scale) => _open
    ..width = width
    ..height = height
    ..size = TargetSpec(
      (width + scale - 1) ~/ scale,
      (height + scale - 1) ~/ scale,
      'R8G8B8A8_UNORM',
    );

  /// The prepass of a frame in which no light of the scene throws a shadow. It
  /// is the occlusion pass without receivers.
  List<PassPlan> _barePrepass(
    List<_ShadowAgent> agents,
    MirroredCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    if (_sunlit == null || _sunlit!.light.occlusion <= 0) return const [];
    final view = _shadowView(
      4 * 4 * (_TtShadowPlan._lightRow + _TtShadowPlan._maxLights),
    );
    targets
      ..[_n('occ_a')] = _spec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('occ_centre')] = _spec(width, height, 'R32_FLOAT')
      ..[_n('linear_depth')] = _spec(width, height, 'R32_FLOAT');
    final f = camera.forward;
    view.prepass
      ..[0] = f.x
      ..[1] = f.y
      ..[2] = f.z
      ..[3] = 0;
    final prepass = _viewRole(
      _prepassRoles,
      'S1 PrepassInfo',
      view.prepassBytes,
    );
    final size = view.rowsBytes.length, keep = _shadowScratch;
    // alloc: once per row count
    final zeroInfo = _zeroInfos[size] ??= Uint8List(size);
    final draws = keep.occlusion..clear();
    final surfaces = keep.occlusionSurfaces..clear();
    for (var ai = 0; ai < agents.length; ai++) {
      final c = agents[ai];
      if (!c.inView) continue;
      for (var si = 0; si < c.sets.length; si++) {
        final set = c.sets[si];
        if (set.hull) continue;
        final m = _occlusionDraw(set, zeroInfo, null, null, prepass, null);
        draws.add(m.depth);
        surfaces.add(m.draw);
      }
    }
    draws.addAll(surfaces);
    return keep.passes
      ..clear()
      ..add(
        _pass(
          'occlusion',
          _occlusionColors(view, camera.far),
          view.depth!,
          draws,
        ),
      );
  }
}
