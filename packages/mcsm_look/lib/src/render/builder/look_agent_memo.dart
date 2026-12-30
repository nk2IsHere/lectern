part of 'look_passes.dart';

/// An agent's lit objects, one for each light group and family of its sets
/// in the order of the sets, and their entities in the view's rows of the
/// look store ([SetBounds], [Lit] and [LitHeld]).
final class _Bounds {
  // alloc-cold: once per agent's sets
  _Bounds(List<(String, TtMaterial, int, LookObject, _Prim)> sets)
    : objects = [
        for (final o in {for (final (_, _, _, o, _) in sets) o}) o,
      ] {
    ids = Int32List(objects.length);
  }

  final List<LookObject> objects;
  late final Int32List ids;

  /// The count of stores of the look store that [ids] are of, -1 for none.
  int store = -1;

  /// The place of [o] in [objects].
  int indexOf(LookObject o) {
    for (var i = 0; i < objects.length; i++) {
      if (identical(objects[i], o)) return i;
    }
    throw StateError('no bound of ${o.runtimeType}');
  }

  /// The entity of [o].
  int idOf(LookObject o) => ids[indexOf(o)];
}

/// An agent's sets and bounds as made under [look], [textures] and [world],
/// and its draws as made under the rest. The rows of its objects whose
/// [LitHeld] it holds carry its [stamp].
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
    this.draws,
  }) : stamp = ++_stamps,
       textureEpoch = look.textureEpoch;
  final AgentLook look;

  /// The look's texture epoch when the memo was made: a texture's UV or
  /// instance keys that moved since make its draws again.
  final int textureEpoch;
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
  final _KeptDraws? draws;

  /// A number of each memo's own.
  final int stamp;
  static int _stamps = 0;

  /// The agent object, its sets object and its pose version that the bounds,
  /// lighting and view test were last found under.
  SceneAgent? agent;
  _AgentSets? agentSets;
  int poseVersion = -1;

  /// [_AgentWalk.unrest] of the last frame.
  int unrest = 0;

  /// The view's camera stamp and the agent's exclusion of the last view test
  /// with its answer.
  int viewStamp = -1;
  bool excluded = false, lastInView = false;

  /// Notes the [sets], the view's [stamp], the [pose] version, the
  /// exclusion [out], the view test's answer [inView] and the [unrest] that this
  /// frame found [a] under.
  void found(
    SceneAgent a,
    _AgentSets sets,
    int stamp,
    int pose, {
    required bool out,
    required bool inView,
    required int unrest,
  }) {
    this.unrest = unrest;
    agent = a;
    agentSets = sets;
    poseVersion = pose;
    viewStamp = stamp;
    excluded = out;
    lastInView = inView;
  }
}

/// An agent's draws as made, kept with what they need each frame.
typedef _KeptDraws = ({
  List<DrawPlan> out,
  List<(double, DrawPlan)> translucent,
  // Each translucent draw's set, -1 for a set's depth before it.
  List<int> translucentSubs,
  List<_GlowSet> glow,
  // The caster, whose first [casterSets] sets are the sets' own. The hulls'
  // sets follow them.
  _ShadowAgent caster,
  int casterSets,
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
  TtMaterial tt,
  // An opaque set that casts, the one kind an agent out of the view draws.
  bool castsOut,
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

  /// The words of the shadow members of [params] and their bits before this
  /// frame's first write of them alone, in the frame [shadowIn].
  // alloc: once per set and view
  late final Int64List shadowWords = params.buffer.asInt64List(
    _TtShadowPlan._shadow * 16,
    8,
  );
  // alloc: once per set and view that receives
  Int64List? lastShadow;
  int shadowIn = -1;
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
  Uint8List? vertexKey, objectKey, viewInfo;
  Map<String, TextureRef>? textures;
  Map<int, SamplerState>? samplers;
}

/// An agent's S1Object block in a view, which the sets without a placement
/// of their own bind by [role]. [frame] is the frame of the slots that last
/// gave it.
final class _AgentObject {
  // alloc-cold: once per agent and view
  _AgentObject(String key) : role = FrameRole('S1 S1Object $key');
  final object = Float32List(20);
  // alloc: once per agent and view
  late final Uint8List bytes = object.buffer.asUint8List();
  final FrameRole role;
  int frame = -1;
}

/// A view's camera as last built and its stamp, which moves when the
/// camera's transform, position or forward changes bit for bit.
final class _ViewCamera {
  // alloc: once per view
  final _bits = Float32List(22);

  /// The block `ViewInfo` of the view, written in place each frame.
  // alloc: once per view
  final info = Float32List(12);
  // alloc: once per view
  late final Uint8List infoBytes = info.buffer.asUint8List();
  int _stamp = -1;
  static int _stamps = 0;

  /// The stamp of [c], a new one when [c] differs from the last camera.
  int stampOf(MirroredCamera c) {
    final b = _bits, m = c.transform.storage;
    var same = _stamp >= 0;
    for (var i = 0; i < 16; i++) {
      same = _put(b, i, m[i]) && same;
    }
    final p = c.position, f = c.forward;
    same = _put(b, 16, p.x) && same;
    same = _put(b, 17, p.y) && same;
    same = _put(b, 18, p.z) && same;
    same = _put(b, 19, f.x) && same;
    same = _put(b, 20, f.y) && same;
    same = _put(b, 21, f.z) && same;
    if (!same) _stamp = ++_stamps;
    return _stamp;
  }

  /// Writes [v] at [i]. Returns true when [i] held the same float.
  static bool _put(Float32List b, int i, double v) {
    final had = b[i];
    b[i] = v;
    final now = b[i];
    return had == now && had.isNegative == now.isNegative;
  }
}

extension _TtAgentNames on LookPasses {
  /// [source]'s agents by lower-case name, made again when its agent list is
  /// another object. A frame source gives the same list object while it
  /// holds the same agents.
  KeptMap<String, SceneAgent> _agentsByName(FrameSource source) {
    // alloc: once per frame source
    final names = _namesOf[source] ??= _AgentNames();
    final list = source.agents;
    if (identical(list, names.list)) return names.byName;
    names.byName.clear();
    for (final a in list) {
      names.byName[lowerName(a.name)] = a;
    }
    names.list = list;
    return names.byName;
  }
}

final _namesOf = Expando<_AgentNames>('agents by name');

/// A frame source's agents by lower-case name and the list they were read
/// from.
final class _AgentNames {
  // alloc: once per frame source
  final byName = KeptMap<String, SceneAgent>();
  List<SceneAgent>? list;
}
