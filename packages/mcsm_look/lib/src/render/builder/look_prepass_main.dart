part of 'look_passes.dart';

/// The opaque draws of the main pass over the prepass.
final _prepassDraws = KeptList<DrawPlan>();

/// The twins of the set draws and of their draw states with an equal depth
/// test and no depth write.
final _equalTwins = Expando<DrawPlan>('equal twin');
final _equalStates = HashMap<DrawState, DrawState>.identity();

/// S1's main pass over the occlusion pass's depth. The occlusion pass draws
/// the depth of every opaque set in view with the vertex stages of the main
/// pass. Its opaque sets then test equal and write no depth, which shades one
/// surface a pixel. The outline hulls, the blended sets and the particles keep
/// their own states over that depth.
extension _TtPrepassMain on LookPasses {
  /// The main pass's opaque draws over the prepass of [agents]: each set's
  /// equal twin and each hull as it is, in the order of [draws]. Null when
  /// [draws] are not the sets and hulls of the agents in view in their order,
  /// or a set draws with other depth or blend states. The pass then keeps its
  /// own depth.
  List<DrawPlan>? _overPrepass(
    List<DrawPlan> draws,
    List<_ShadowAgent> agents,
  ) {
    final out = _prepassDraws..clear();
    var i = 0;
    for (var ai = 0; ai < agents.length; ai++) {
      final c = agents[ai];
      if (!c.inView) continue;
      for (var si = 0; si < c.sets.length; si++) {
        final s = c.sets[si];
        if (i == draws.length || !identical(draws[i], s.draw)) return null;
        i++;
        if (s.hull) {
          out.add(s.draw);
        } else if (_equalsPrepass(s.draw)) {
          out.add(_equalTwins[s.draw] ??= _equalTwinOf(s.draw));
        } else {
          return null;
        }
      }
    }
    return i == draws.length ? out : null;
  }

  /// Returns true when [d] draws as the depth draw of its set in the
  /// occlusion pass does (`_occlusionDepthOf`). It covers the full view. It
  /// tests its depth less or equal and writes it. It has no bias, no stencil
  /// and no colour blend.
  bool _equalsPrepass(DrawPlan d) {
    final s = d.state, v = d.viewport;
    return s.depthTest &&
        s.depthWrite &&
        s.depthFunc == 'lessEqual' &&
        s.depthBias == 0 &&
        s.slopeScaledDepthBias == 0 &&
        s.stencil == null &&
        s.topology == 'triangleList' &&
        s.blends.length == 1 &&
        !s.blends[0].enabled &&
        s.blends[0].writeMask != 0 &&
        v[0] == 0 &&
        v[1] == 0 &&
        v[2] == width &&
        v[3] == height &&
        v[4] == 0 &&
        v[5] == 1;
  }

  // alloc-cold: a set draw's first frame over the prepass.
  static DrawPlan _equalTwinOf(DrawPlan d) => DrawPlan(
    label: d.label,
    vertex: d.vertex,
    pixel: d.pixel,
    geometry: d.geometry,
    state: _equalStates[d.state] ??= _equalStateOf(d.state),
    viewport: d.viewport,
    vertexResources: d.vertexResources,
    pixelResources: d.pixelResources,
    stencilRef: d.stencilRef,
    constants: d.constants,
  );

  // alloc-cold: a draw state's first set over the prepass.
  static DrawState _equalStateOf(DrawState s) => DrawState(
    cull: s.cull,
    frontCounterClockwise: s.frontCounterClockwise,
    depthWrite: false,
    depthFunc: 'equal',
    blends: s.blends,
  );

  /// Moves the glow mask of [passes] in front of [main]. The mask tests the
  /// prepass's depth, which [main] then writes where its hulls and blended
  /// sets draw.
  static void _maskBeforeMain(List<PassPlan> passes, RenderPassPlan main) {
    final at = passes.indexOf(main);
    for (var i = at + 1; i < passes.length; i++) {
      if (passes[i].name != 'glow_mask') continue;
      passes.insert(at, passes.removeAt(i));
      return;
    }
  }
}
