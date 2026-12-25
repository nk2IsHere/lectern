part of 'look_passes.dart';

// The ambient occlusion of a scene that a look lights anew, from the depth of
// its prepass (post/view_occlusion.frag). The main pass reads it once per texel
// of a surface.

const _viewOpen = 'view_occlusion';

final class _ViewOcclusionState {
  static final role = FrameRole('S1 ViewOcclusion');
  final block = Float32List(ViewOcclusion.floats);
  late final bytes = block.buffer.asUint8List();
  late final blocks = {'ViewOcclusion': role.block};

  /// The names of the targets, of their attachments and of the textures of the
  /// tag [tag].
  String? tag;
  List<Attachment> raw = const [], colour = const [], half = const [];
  Map<String, TextureRef> depth = const {}, source = const {};
  Map<String, TextureRef> halved = const {};
  int width = 0, height = 0;
  TargetSpec? size, halfSize;
}

extension _TtViewOcclusion on LookPasses {
  /// The passes of the occlusion of the view of [camera], or null in a scene
  /// whose look has none. They read the linear depth of the prepass.
  List<PassPlan>? _occlusionPasses(MirroredCamera camera) {
    final power = _sunlit?.light.occlusion ?? 0;
    if (power <= 0) return null;
    final o = _open;
    if (o.tag != _tag) _nameOpen();
    if (o.width != width || o.height != height) _sizeOpen();
    final c = _screenCamera(camera.transform);
    ViewOcclusion.write(
      o.block,
      tanX: 1 / c.p00,
      tanY: 1 / c.p11,
      width: width,
      height: height,
    );
    giveRole(
      _frameBlocks,
      _ViewOcclusionState.role,
      _slots.roleCopy(_ViewOcclusionState.role, o.bytes),
    );
    final all = _context.passes, at = all.length;
    final halves = ViewOcclusion.scaleOf(height) > 1;
    if (halves) {
      _context
        ..target(o.half[0].target, o.halfSize!)
        ..screenOf(
          ViewOcclusion.half,
          'post/screen.vert',
          ViewOcclusion.halving,
          colors: o.half,
          textures: o.depth,
          samplers: const {},
        );
    }
    _context
      ..target(o.raw[0].target, o.size!)
      ..target(o.colour[0].target, o.size!)
      ..screenOf(
        ViewOcclusion.raw,
        'post/screen.vert',
        ViewOcclusion.program,
        colors: o.raw,
        blocks: o.blocks,
        textures: halves ? o.halved : o.depth,
        samplers: const {},
      )
      ..screenOf(
        _viewOpen,
        'post/screen.vert',
        ViewOcclusion.blur,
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
      Attachment(_n(ViewOcclusion.raw), clear: const [1, 1, 1, 1]),
    ]
    ..colour = [
      Attachment(_n(_viewOpen), clear: const [1, 1, 1, 1]),
    ]
    ..half = [
      Attachment(_n(ViewOcclusion.half), clear: const [1, 1, 1, 1]),
    ]
    ..depth = {'depth': _tex('linear_depth')}
    ..halved = {'depth': _tex(ViewOcclusion.half)}
    ..source = {'source': _tex(ViewOcclusion.raw)};

  // alloc-cold: a change of the view's size.
  void _sizeOpen() => _open
    ..width = width
    ..height = height
    ..size = ViewOcclusion.specOf(width, height)
    ..halfSize = ViewOcclusion.halfOf(width, height);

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
    final keep = _shadowScratch;
    final draws = keep.occlusion..clear();
    for (var ai = 0; ai < agents.length; ai++) {
      final c = agents[ai];
      if (!c.inView) continue;
      for (var si = 0; si < c.sets.length; si++) {
        final set = c.sets[si];
        if (!set.hull) draws.add(_occlusionLinear(set, prepass));
      }
    }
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
