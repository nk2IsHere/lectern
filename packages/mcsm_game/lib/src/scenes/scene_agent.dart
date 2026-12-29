part of 'scenes.dart';

/// The writer of the anchors of the sim's frame store. A [GameAgent] with
/// an entity gives it each new local transform, position x, y, z, then
/// rotation x, y, z, w.
abstract interface class AnchorSink {
  void anchorMoved(int entity, Float64List transform);
}

/// A live agent: created by its scene's activation, destroyed by its close.
class GameAgent {
  GameAgent(this.data, this.scene)
    : hidden = data.json['startVisible'] == false {
    position = _vec(data.json['translation'], const [0, 0, 0]);
    rotation = _vec(data.json['rotation'], const [0, 0, 0, 1]);
  }

  final SliceAgent data;
  final GameScene scene;

  /// Its Footsteps2 monitor, when its props have the module.
  Footsteps2? footsteps;

  /// Creation order across scenes: the AnimationManager the agent's setup
  /// creates joins the engine's global list at its tail, and the
  /// chore-value apply walks that list from the head (see formats/telltale/
  /// engine-api/properties.md, "Order of the agents").
  int serial = nextSerial++;

  /// The next agent's [serial] (process-wide; snapshots carry it).
  static int nextSerial = 0;

  /// A snapshot of the agent's state (its entry and scene are its
  /// identity; the selectable-box memos start fresh).
  void snapWrite(SnapWriter w) {
    w
      ..int_(serial)
      ..list(keyCallbacks, (e) {
        w.int_(e.$1);
        w.value(e.$2);
      })
      ..boolean(alive)
      ..boolean(hidden)
      ..doubles(position)
      ..doubles(rotation)
      ..ref(parent)
      ..int_(parentNode)
      ..list(children, w.ref)
      ..values(destroyCallbacks)
      ..map(additionalNodes, w.str, w.ref)
      ..map(baseLayers, w.str, w.ref)
      ..ref(textLine);
  }

  void snapRead(SnapReader r) {
    serial = r.int_();
    r.listInto(keyCallbacks, () => (r.int_(), r.value()!));
    alive = r.boolean();
    hidden = r.boolean();
    position = r.doubles();
    rotation = r.doubles();
    parent = r.ref<GameAgent?>();
    parentNode = r.int_();
    r.listInto(children, r.ref<GameAgent>);
    r.listInto(destroyCallbacks, r.ref<Object>);
    r.mapInto(additionalNodes, r.str, r.ref<Vec>);
    r.mapInto(baseLayers, r.str, r.ref<ChoreHandle>);
    textLine = r.ref<ResourceBinding?>();
    selectableSet = null;
    selectableBoxKept = null;
    placedBox = null;
  }

  /// The key callbacks the engine bound on this agent's props (WalkAnimator,
  /// visibility, Location Info, camera push, NavCam, Text2, Style): they go
  /// when the agent does, so a revisited scene's agent doesn't pile them up
  /// on its persistent sets.
  final keyCallbacks = <(int, Object)>[];

  /// The name as stored (original case).
  String get name => data.name;

  /// [name] lower-cased (made once: the scans that compare names case-
  /// insensitively run per agent of a scene, e.g. at each scene's setup).
  late final String nameLower = name.toLowerCase();

  /// [name]'s Symbol (made once: a lookup by Symbol, `AgentFindInScene`
  /// with a Symbol, hashed every agent of the scene per call).
  late final int nameSymbol = symbolOfLua(name);

  bool alive = true;

  /// The game session's god mode answer for this agent: 1 or 2 for a
  /// combat player of S1's or S2's prop, 0 for none. It holds while the
  /// session's generation is [godAt].
  int godKind = 0, godAt = -1;

  /// The key of the agent's anchor that the extractor's anchor visit gave
  /// it ([AnchorWriter.visitKey]).
  AnchorKey? anchorKey;

  /// [selectableBox]'s last answer: the props set, its deep version then,
  /// and the box.
  Object? selectableSet;
  int selectableVersion = -1;
  (Vec, Vec)? selectableBoxKept;

  /// Its Selectable box placed in the world for the triggers' current
  /// stamp (boxesOverlap).
  PlacedBox? placedBox;

  /// The hidden flag (+0xb0): `AgentHide`, `Runtime: Visible`.
  bool hidden;

  /// The node's local translation and rotation (node +0x2c, +0x1c;
  /// `AgentGetPos`), kept in place: position x, y, z, then rotation x, y,
  /// z, w (perf: two lists of boxed numbers, a vector, a quaternion and an
  /// anchor value per moved agent a frame). [position] and [rotation] are
  /// views of them (read at once, or copied to keep).
  final _tr = Float64List(7);
  late final List<double> _posView = Float64List.sublistView(_tr, 0, 3);
  late final List<double> _rotView = Float64List.sublistView(_tr, 3, 7);

  /// The seven numbers themselves (position x, y, z, rotation x, y, z, w),
  /// to read typed: a read through [position] or [rotation] boxes each
  /// number (perf: seven per agent a frame in the anchors' walk).
  Float64List get localTransform => _tr;

  List<double> get position => _posView;
  List<double> get rotation => _rotView;

  set position(List<double> v) {
    final t = _tr;
    t[0] = v[0];
    t[1] = v[1];
    t[2] = v[2];
    _pos = null;
    _anchor = null;
    _moved();
  }

  set rotation(List<double> v) {
    final t = _tr;
    t[3] = v[0];
    t[4] = v[1];
    t[5] = v[2];
    t[6] = v[3];
    _rot = null;
    _anchor = null;
    _moved();
  }

  /// The entity of the sim's frame store while the agent's name finds this
  /// agent, 0 for none. The store that takes its moves.
  int storeEntity = 0;
  AnchorSink? anchorSink;

  /// Gives the new local transform to the store. Every write of [_tr] ends
  /// with it.
  void _moved() {
    if (storeEntity != 0) anchorSink!.anchorMoved(storeEntity, _tr);
  }

  /// Sets both from numbers ([localPos] and [localQuat] are made when
  /// asked).
  void setLocal(
    double px,
    double py,
    double pz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    _tr
      ..[0] = px
      ..[1] = py
      ..[2] = pz
      ..[3] = qx
      ..[4] = qy
      ..[5] = qz
      ..[6] = qw;
    _pos = null;
    _rot = null;
    _anchor = null;
    _moved();
  }

  /// [setLocal], which keeps [localPos], [localQuat] and [anchorValue]
  /// while the seven numbers hold bit for bit.
  void placeLocal(
    double px,
    double py,
    double pz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    final t = _tr;
    if (_bitSame(t[0], px) &&
        _bitSame(t[1], py) &&
        _bitSame(t[2], pz) &&
        _bitSame(t[3], qx) &&
        _bitSame(t[4], qy) &&
        _bitSame(t[5], qz) &&
        _bitSame(t[6], qw)) {
      return;
    }
    setLocal(px, py, pz, qx, qy, qz, qw);
  }

  static bool _bitSame(double a, double b) =>
      a == b && a.isNegative == b.isNegative;

  /// The node it is attached to: [parent]'s root, or its node [parentNode]
  /// (a Symbol; 0 = the root). Children are newest-first.
  GameAgent? parent;
  int parentNode = 0;
  final children = <GameAgent>[];

  /// The line a Text2 agent shows as a subtitle (Text +0xb0): the
  /// subtitle's resource controller, set by `SubtitleBindDisplayAgent`,
  /// cleared by the unbind (see formats/telltale/engine-api/dialog.md,
  /// "Subtitles"). Its time and
  /// length pace the text's playback ([textLineProgress]).
  ResourceBinding? textLine;

  /// `AgentAddOnDestroyCallback` functions (agent +0x24).
  final destroyCallbacks = <Object>[];

  /// Skeleton "additional nodes" (FindOrCreateAdditionalNode) by
  /// lower-cased name: positions local to the agent's root (LookHere).
  final additionalNodes = <String, Vec>{};

  /// [position] and [rotation] as values, made when asked after a change
  /// (a value set through [localPos] or [localQuat] is the one given): the
  /// world and the scripts ask many times a frame (perf).
  Vec get localPos => _pos ??= Vec(_tr[0], _tr[1], _tr[2]);
  Quat get localQuat => _rot ??= Quat(_tr[3], _tr[4], _tr[5], _tr[6]);

  Vec? _pos;
  Quat? _rot;

  /// [position] and [rotation] as the world's anchor value, made again
  /// only after a change (a new object: the world keeps one across frames
  /// as the Mover's last write): the world reads anchors many times a
  /// frame. Kept here, not in an Expando, whose weak entries cost every
  /// young collection (perf).
  JointValue get anchorValue => _anchor ??= JointValue(
    Quaternion(_tr[3], _tr[4], _tr[5], _tr[6]),
    Vector3(_tr[0], _tr[1], _tr[2]),
  );

  JointValue? _anchor;

  set localPos(Vec v) {
    _tr
      ..[0] = v.x
      ..[1] = v.y
      ..[2] = v.z;
    _pos = v;
    _anchor = null;
    _moved();
  }

  set localQuat(Quat q) {
    _tr
      ..[3] = q.x
      ..[4] = q.y
      ..[5] = q.z
      ..[6] = q.w;
    _rot = q;
    _anchor = null;
    _moved();
  }

  /// The world transform: `P.pos + rotate(P.quat, local)`, `P.quat ⊗ local`.
  /// Under a node of the parent (a bone) P is that node: the attachment
  /// re-parents the node under the bone (see formats/telltale/ scene.md, "One
  /// attach channel"), so it follows the bone's current pose (the scene's
  /// [GameScene.nodeOf]; the parent's root without one).
  ///
  /// Computed in kept doubles ([worldInto]) and given as the last record
  /// while the values hold: a record, a vector and a quaternion only when
  /// the agent moved (perf: every level of an attachment chain made its
  /// own per ask while a parent's bone moved).
  (Vec, Quat) get world {
    final p = parent;
    final had = _world;
    if (p == null || !p.alive) {
      final lp = localPos, lq = localQuat;
      if (had != null &&
          !_worldValued &&
          identical(had.$1, lp) &&
          identical(had.$2, lq)) {
        return had;
      }
      _worldValued = false;
      return _world = (lp, lq);
    }
    final w = _worldOut;
    worldInto(w, 0);
    final at = _worldAt ??= Float64List(7);
    if (had != null && _worldValued && _same7(at, w)) return had;
    at.setAll(0, w);
    _worldValued = true;
    return _world = (Vec(w[0], w[1], w[2]), Quat(w[3], w[4], w[5], w[6]));
  }

  (Vec, Quat)? _world;
  Float64List? _worldAt;
  bool _worldValued = false;
  static final _worldOut = Float64List(7);

  /// The world transform of this agent's node [node] (a bone, posed; 0 for
  /// the agent's own root): the frame an agent attached there sits in.
  /// Kept by value as [world] is.
  (Vec, Quat) nodeFrame(int node) {
    if (node == 0) return world;
    final w = _nodeOut;
    if (!nodeFrameInto(node, w, 0)) return world;
    final at = _nodeAt ??= Float64List(7);
    if (_nodeFrame case final had? when node == _node && _same7(at, w)) {
      return had;
    }
    at.setAll(0, w);
    _node = node;
    return _nodeFrame = (Vec(w[0], w[1], w[2]), Quat(w[3], w[4], w[5], w[6]));
  }

  int _node = 0;
  Float64List? _nodeAt;
  (Vec, Quat)? _nodeFrame;
  static final _nodeScratch = Float64List(7), _nodeOut = Float64List(7);

  static bool _same7(Float64List a, Float64List b) {
    for (var i = 0; i < 7; i++) {
      if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
    }
    return true;
  }

  /// The world frame this agent's local transform is in: its parent's node
  /// when attached to one, else the parent; null without a parent. Every
  /// world-to-local conversion goes through it (AgentSetWorldPos, keep-world
  /// attachments, FacePoint), as the exe's node graph re-parents the
  /// attached node under the bone.
  (Vec, Quat)? get parentFrame {
    final p = parent;
    return p == null || !p.alive ? null : p.nodeFrame(parentNode);
  }

  /// [world] into out[at..at + 6] (position x, y, z, rotation x, y, z, w):
  /// the same float32 steps through the parent chain without the vectors,
  /// quaternions and records (perf: an agent under an animated parent made
  /// them each ask, several asks a frame).
  void worldInto(Float64List out, int at) {
    final p = parent;
    final t = _tr;
    if (p == null || !p.alive) {
      for (var i = 0; i < 7; i++) {
        out[at + i] = t[i];
      }
      return;
    }
    final f = _frameStack, b = _frameDepth;
    if (b + 7 > f.length) throw StateError('attachment chain too deep');
    _frameDepth = b + 7;
    try {
      p.nodeFrameInto(parentNode, f, b);
      _composeInto(f, b, t[0], t[1], t[2], t[3], t[4], t[5], t[6], out, at);
    } finally {
      _frameDepth = b;
    }
  }

  /// [nodeFrame] into out[at..at + 6], as [worldInto]; false when it is
  /// the agent's own world (no such posed node).
  bool nodeFrameInto(int node, Float64List out, int at) {
    worldInto(out, at);
    if (node == 0) return false;
    final v = _nodeScratch;
    if (!(scene.nodeInto?.call(this, node, v) ?? false)) return false;
    _composeInto(out, at, v[0], v[1], v[2], v[3], v[4], v[5], v[6], out, at);
    return true;
  }

  /// Writes the world place of the agent, position x, y, z and rotation x, y,
  /// z, w, as the local transform under its parent.
  void placeWorld(
    double px,
    double py,
    double pz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    final p = parent;
    if (p == null || !p.alive) {
      placeLocal(px, py, pz, qx, qy, qz, qw);
      return;
    }
    final f = _placeFrame, r = _placeOut;
    p.nodeFrameInto(parentNode, f, 0);
    final x = -f[3], y = -f[4], z = -f[5], w = f[6];
    Quat.placeOf(x, y, z, w, 0, 0, 0, px - f[0], py - f[1], pz - f[2], r, 0);
    Quat.productOf(x, y, z, w, qx, qy, qz, qw, r, 3);
    placeLocal(r[0], r[1], r[2], r[3], r[4], r[5], r[6]);
  }

  static final _placeFrame = Float64List(7), _placeOut = Float64List(7);

  /// Parent frame [f] (at [b]) composed with a local position and rotation:
  /// `P.pos + rotate(P.quat, local)`, `P.quat ⊗ local`, into [out] (which
  /// may be [f] at the same place: every input is read first).
  static void _composeInto(
    Float64List f,
    int b,
    double vx,
    double vy,
    double vz,
    double qx,
    double qy,
    double qz,
    double qw,
    Float64List out,
    int at,
  ) {
    final px = f[b], py = f[b + 1], pz = f[b + 2];
    final x = f[b + 3], y = f[b + 4], z = f[b + 5], w = f[b + 6];
    Quat.placeOf(x, y, z, w, px, py, pz, vx, vy, vz, out, at);
    Quat.productOf(x, y, z, w, qx, qy, qz, qw, out, at + 3);
  }

  /// The frames [worldInto] composes through, by depth.
  static final _frameStack = Float64List(7 * 64);
  static int _frameDepth = 0;

  /// `Node::AttachTo`: out of the old parent's list, at the head of the new
  /// one's.
  void attachTo(GameAgent? p, {int node = 0}) {
    // A child attached again as the newest stays where it is.
    final kids = p?.children;
    if (kids == null ||
        !identical(parent, p) ||
        kids.isEmpty ||
        !identical(kids[0], this)) {
      parent?.children.remove(this);
      kids?.insert(0, this);
    }
    parent = p;
    parentNode = p == null ? 0 : node;
  }

  /// Has a Camera component.
  bool get isCamera => data.kind == 'camera';

  /// The WalkAnimator's base-layer chores (a character's), by key
  /// (`Walk Animation - Idle`, `- Idle Face`, `- Eyes`).
  final baseLayers = <String, ChoreHandle>{};

  /// The agent it is attached to in the scene data, if any.
  String? get attachedTo => data.json['attachAgent'] as String?;

  /// The scene data's attachment node (a Symbol): 0 for the target's root
  /// (`mAttachmentNode` = the target's own Symbol, or none), else a bone.
  int get attachedNode {
    final to = attachedTo;
    final n = data.json['attachNode'];
    if (to == null || n is! String || n.length != 16) return 0;
    final v =
        (int.parse(n.substring(0, 8), radix: 16) << 32) |
        int.parse(n.substring(8), radix: 16);
    return v == symbolKey(to) ? 0 : v;
  }

  /// The local transform as the scene's data has it (`Scene::RestoreAgent`;
  /// read in place: a script restores an agent every frame, and a whole
  /// agent was made to read it; perf).
  void restoreLocal() {
    _readInto(data.json['translation'], 0, 3, 0);
    _readInto(data.json['rotation'], 3, 4, 1);
    _pos = null;
    _rot = null;
    _anchor = null;
    _moved();
  }

  // [n] numbers of [v] into [_tr] at [at]; without a list, zeros and [last]
  // (the constructor's defaults).
  void _readInto(Object? v, int at, int n, double last) {
    final t = _tr;
    if (v is List) {
      for (var i = 0; i < n; i++) {
        t[at + i] = (v[i] as num).toDouble();
      }
    } else {
      for (var i = 0; i < n; i++) {
        t[at + i] = i == n - 1 && n == 4 ? last : 0;
      }
    }
  }

  static List<double> _vec(Object? v, List<double> d) =>
      v is List ? [for (final x in v) (x as num).toDouble()] : [...d];
}
