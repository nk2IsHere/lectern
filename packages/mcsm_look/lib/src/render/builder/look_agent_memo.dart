part of 'look_passes.dart';

/// An agent's bounds: one sphere for each object of its sets, in the order
/// of the sets.
final class _Bounds {
  // alloc-cold: once per agent's sets
  _Bounds(List<(String, TtMaterial, int, LookObject, _Prim)> sets)
    : objects = [
        for (final o in {for (final (_, _, _, o, _) in sets) o}) o,
      ] {
    centers = [for (final _ in objects) Vector3.zero()];
    radii = Float64List(objects.length);
  }

  final List<LookObject> objects;
  late final List<Vector3> centers;
  late final Float64List radii;

  /// The place of [o] in [objects].
  int indexOf(LookObject o) {
    for (var i = 0; i < objects.length; i++) {
      if (identical(objects[i], o)) return i;
    }
    throw StateError('no bound of ${o.runtimeType}');
  }

  /// Sets every sphere back to the merge's start.
  void reset() {
    for (var i = 0; i < objects.length; i++) {
      centers[i].setZero();
      radii[i] = 0;
    }
  }
}

/// An agent's sets and bounds as made under [look], [textures] and [world],
/// and its draws as made under the rest (the lighting [lit] as packed).
final class _AgentMemo {
  _AgentMemo(
    this.look,
    this.textures,
    this.world,
    this.sets,
    this.hulls,
    this.setIndex,
    this.bounds,
    this.meshBounds, {
    this.inView = false,
    this.level = 0,
    this.q = 0,
    this.scene,
    this.exposure = 0,
    this.plane,
    this.size = (0, 0),
    Float32List? lit,
    this.draws,
  }) : lit = lit ?? Float32List(0);
  final AgentLook look;
  final TextureSwaps? textures;
  final Float32List world;
  final List<(String, TtMaterial, int, LookObject, _Prim)> sets;
  final List<(String, TtMaterial, _Prim, String)> hulls;
  final Map<String, int> setIndex;
  final _Bounds bounds;
  final Map<String, MeshBounds> meshBounds;
  final bool inView;

  /// Its stage duplicate level when its draws were made.
  final int level;
  int q;
  final SceneLook? scene;
  final double exposure;
  final Vector4? plane;
  final (int, int) size;
  Float32List lit;
  final _KeptDraws? draws;
}

/// An agent's draws as made, kept with what they need each frame.
typedef _KeptDraws = ({
  List<DrawPlan> out,
  List<(double, DrawPlan)> translucent,
  // Each translucent draw's set, -1 for a set's depth before it.
  List<int> translucentSubs,
  List<_GlowSet> glow,
  _ShadowAgent caster,
  List<_SetParams> params,
  // The render textures its draws sample.
  List<_RenderTexture> rtts,
});

/// A set's MaterialParams as made: its constants block ([base]) and its
/// object's lighting, and the specular state they were made under.
typedef _SetParams = ({
  Float32List params,
  Float32List base,
  LookObject object,
  SpecParams spec,
  bool specOn,
  _SetState state,
});

/// A set's kept state in a view: its MaterialParams and S1Object bytes,
/// rewritten in place each frame and bound by their roles, and its draw
/// with what the draw was made from. A set's draw stays the same object
/// while those hold (the one builder's spec: S1's agent draws kept).
final class _SetState {
  // alloc-cold: once per set and view, its buffers and roles
  _SetState(String key, int floats)
    : params = Float32List(floats),
      paramsRole = FrameRole('S1 MaterialParams $key'),
      objectRole = FrameRole('S1 S1Object $key');
  final Float32List params;
  // alloc: once per set and view
  late final Uint8List paramsBytes = params.buffer.asUint8List();

  /// [params]' bits as words. The block's floats are always a whole number
  /// of vectors of four.
  // alloc: once per set and view
  late final Int64List paramsWords = params.buffer.asInt64List();

  /// [paramsWords] before this frame's first write.
  // alloc: once per set and view
  Int64List? lastWords;

  /// The frame of [lastWords].
  int writtenIn = -1;
  // alloc: once per set and view
  final object = Float32List(20);
  // alloc: once per set and view
  late final Uint8List objectBytes = object.buffer.asUint8List();
  final FrameRole paramsRole, objectRole;
  DrawPlan? draw;
  String? vs, ps;
  _Prim? prim;
  DrawState? drawState;
  List<double>? viewport;
  Uint8List? vertexKey, viewInfo;
  Map<String, TextureRef>? textures;
  Map<int, SamplerState>? samplers;
}
