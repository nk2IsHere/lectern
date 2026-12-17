part of 'runtime_frame_source.dart';

/// A scene entry's agent from frame to frame ([RuntimeFrameSource._update]
/// sets its frame values), placed when its frame is first asked for: most
/// agents (cameras, chores, triggers) draw nothing and are never asked, and
/// the world does not move while a frame is built.
final class _LiveAgent extends SceneAgent implements SkinTable {
  _LiveAgent(this._source, this._entry, String name, this.id)
    : super(
        name: name,
        keys: _noKeys,
        position: const [],
        rotation: const [],
        world: _noWorld,
      );
  final RuntimeFrameSource _source;
  final SliceAgent _entry;

  @override
  final int id;

  /// The walk that last made its frame values ([RuntimeFrameSource._update]).
  /// Its placement, pose version and texture swaps hold while they were
  /// made at or after it.
  int _changedAt = 0;
  int _poseAt = -1;

  /// The walk that last marked it changed. The next agents of the same
  /// lower-cased name, of the same parent and posed by the same agent in the
  /// source's indexes follow (runtime_frame_changes.dart).
  int _markAt = -1;
  _LiveAgent? _nextSameName, _nextChild, _nextSharer;

  /// The first agent attached to an agent of its name and the first posed by
  /// one, as the last walk of every agent indexed them.
  _LiveAgent? _children, _sharers;

  /// The lower-cased name of the agent that it hangs from in those indexes,
  /// null for none.
  String? _indexedParent;

  @override
  int get madeAt => _changedAt;

  /// What its keys gave its frame values ([RuntimeFrameSource._update]), the
  /// source's entry for its name.
  _Keyed? _keyed;

  /// Moves with each new world matrix ([RuntimeFrameSource._keepWorld]).
  int _placeVersion = -1;

  /// The rows' version, given for the bones function, the joint state of
  /// the agent that poses this one and that state's frame held here.
  int _poseVersion = -1, _poseFrame = -1, _skinGen = -1;
  Object? _poseBones, _poseSkin;

  /// The view [_keys] reads (made again when the name's view changes), and
  /// whether its entry is a Text2 agent ([RuntimeFrameSource._isText]).
  PropertyView? _view;

  /// The slice's agent epoch and snapshot reads that [_view] was found
  /// under (−1: not kept).
  int _viewEpoch = -1, _viewReads = -1;

  /// The agent's parent ([RuntimeFrameSource._parentOf]) and the attachment
  /// version, agent epoch and snapshot reads that it was found under.
  LocationInfo? _parent;
  int _parentAt = -1, _parentEpoch = -1, _parentReads = -1;

  /// The frame's agent that [_parent] attaches this one to, found once per
  /// [_parent] ([RuntimeFrameSource._attachedWorld]).
  _LiveAgent? _parentLive;
  bool _parentLiveRead = false;

  /// The list of the source that last listed this agent
  /// ([RuntimeFrameSource._listGen]). [_placing] is set while its world is
  /// being placed.
  int _listedIn = -1;
  bool _placing = false;

  /// The attached links under this agent's world as last placed: 0 for an
  /// unattached agent, [_unknownChain] for a world that the runtime's
  /// world made.
  int _chain = _unknownChain;
  bool? _isText;
  KeyValue _keys = _noKeys;

  /// Drawn camera facing (`Camera Facing`).
  bool facing = false;
  bool _visible = true;
  List<String> _meshes = const [];
  int? _version;
  Object? _set;

  /// The agent whose pose skins this one and its skeleton, which [_bones]
  /// was made for.
  String? _posed, _skeleton;
  Float32List? Function(List<String> palette)? _bones;
  String? _text;
  double? _textLine;
  TextureSwaps? Function(String name)? _texturesOf;
  TextureSwaps? _swaps;
  int _swapsAt = -1;
  int _placedAt = -1, _framedAt = -1;
  List<double> _position = const [], _rotation = const [];
  Float32List _world = _noWorld;

  @override
  KeyValue get keys => _keys;
  @override
  bool get visible => _visible;
  @override
  List<String> get meshes => _meshes;
  @override
  int? get keysVersion => _version;
  @override
  Object? get keysSet => _set;
  @override
  KeyMarks get keyMarks => _source.runtime.props.keyMarks;
  @override
  Float32List? Function(List<String> palette)? get bones => _bones;
  @override
  JointTable? get jointTable =>
      _bones == null ? null : _source._skinOf(_posed!);
  @override
  String? get text => _text;
  @override
  double? get textLine => _textLine;

  /// The agent's texture swaps, asked for when a draw first reads them in
  /// a frame: most agents of a frame draw nothing, and the lookup is by
  /// name.
  @override
  TextureSwaps? get textures {
    if (_swapsAt < _changedAt) {
      _swapsAt = _source._stamp;
      _swaps = _texturesOf?.call(name);
    }
    return _swaps;
  }

  /// The local transform that an unattached agent's world, position and
  /// rotation were last made from. [_localHeld] is set while they hold for
  /// it.
  // alloc: once per agent object
  final _local = Float64List(7);
  bool _localHeld = false;

  /// The parent's world that an attached agent's world was last made from
  /// with [_local]. [_attachedHeld] is set while that world holds for them.
  Float32List? _attachedFrom;
  bool _attachedHeld = false;

  /// Whether the parent of [_parent] is attached to by its root
  /// ([RuntimeFrameSource._attachedWorld]).
  bool _parentRoot = false;

  /// Its entity in the sim store and the reader's serial that it was found
  /// under ([RuntimeFrameSource._storeWorld]).
  int _entity = -1, _entityAt = -1;

  /// Whether this unattached agent's world, position and rotation were made
  /// from [local]'s values, bit for bit.
  bool _holdsLocal(JointValue local) => _localHeld && _sameLocal(local);

  /// Whether [_local] holds [local]'s values, bit for bit.
  bool _sameLocal(JointValue local) {
    final t = local.translation, r = local.rotation, k = _local;
    return _bitsSame(k[0], t.x) &&
        _bitsSame(k[1], t.y) &&
        _bitsSame(k[2], t.z) &&
        _bitsSame(k[3], r.x) &&
        _bitsSame(k[4], r.y) &&
        _bitsSame(k[5], r.z) &&
        _bitsSame(k[6], r.w);
  }

  /// Keeps [local]'s values as those of this agent's world and frame.
  void _keepLocal(JointValue local) {
    _setLocal(local);
    _localHeld = true;
    _attachedHeld = false;
  }

  void _setLocal(JointValue local) {
    final t = local.translation, r = local.rotation;
    _local
      ..[0] = t.x
      ..[1] = t.y
      ..[2] = t.z
      ..[3] = r.x
      ..[4] = r.y
      ..[5] = r.z
      ..[6] = r.w;
  }

  void _keepFrame(
    double px,
    double py,
    double pz,
    double rx,
    double ry,
    double rz,
    double rw,
  ) {
    final pos = _position, rot = _rotation;
    if (pos.length != 3 ||
        !_bitsSame(pos[0], px) ||
        !_bitsSame(pos[1], py) ||
        !_bitsSame(pos[2], pz)) {
      // alloc: a position that changed
      _position = [px, py, pz];
    }
    if (rot.length != 4 ||
        !_bitsSame(rot[0], rx) ||
        !_bitsSame(rot[1], ry) ||
        !_bitsSame(rot[2], rz) ||
        !_bitsSame(rot[3], rw)) {
      // alloc: a rotation that changed
      _rotation = [rx, ry, rz, rw];
    }
  }

  void _keepWorld(Float32List world) {
    final w = _world;
    var held = w.length == 16;
    for (var i = 0; held && i < 16; i++) {
      held = _bitsSame(w[i], world[i]);
    }
    if (!held) {
      // alloc: a world that changed, a new object for its readers' keeps
      _world = Float32List.fromList(world);
      _placeVersion = ++_versions;
    }
  }

  /// Whether [a] and [b] are the same double with the same sign of zero.
  /// A NaN is never the same.
  static bool _bitsSame(double a, double b) =>
      a == b && a.isNegative == b.isNegative;

  /// The world matrix of this frame, placed once after each change.
  void _placed() {
    final stamp = _source._stamp;
    if (_placedAt >= _changedAt) return;
    _placedAt = stamp;
    if (!facing) {
      if (_source._placeWorld(this)) _framedAt = stamp;
      return;
    }
    _framedAt = stamp;
    _source._place(this);
  }

  /// The position and rotation of this frame, placed once after each change.
  void _framed() {
    final stamp = _source._stamp;
    if (_framedAt >= _changedAt) return;
    _framedAt = stamp;
    if (!facing) {
      if (_source._placeFrame(this)) _placedAt = stamp;
      return;
    }
    _placedAt = stamp;
    _source._place(this);
  }

  @override
  List<double> get position {
    _framed();
    return _position;
  }

  @override
  List<double> get rotation {
    _framed();
    return _rotation;
  }

  @override
  Float32List get world {
    _placed();
    return _world;
  }

  @override
  int get placeVersion {
    _placed();
    if (_placeVersion < 0) _placeVersion = ++_versions;
    return _placeVersion;
  }

  @override
  int get poseVersion => _source._poseVersionOf(this);

  @override
  SkinTable? get skinTable => _bones == null ? null : this;

  @override
  Int32List? posePalette(List<String> palette) =>
      _source._posePalette(this, palette);

  @override
  Float32List get rows => (_poseSkin! as _AgentSkin).skinTable;

  /// This frame's values in an agent of their own, placed when first asked
  /// for, as the source made agents before they were kept.
  @override
  SceneAgent get frozen => _PlacedLater(
    _source,
    facing: facing,
    name: name,
    keys: _keys,
    visible: _visible,
    meshes: _meshes,
    bones: _bones,
    jointsOf: _bones == null ? null : _posed,
    text: _text,
    textLine: _textLine,
    keysVersion: _version,
    keysSet: _set,
    keyMarks: keyMarks,
    texturesOf: _texturesOf,
  );
}

Object? _noKeys(String key) => null;

/// A frame's agent kept as it was ([_LiveAgent.frozen]), placed when its
/// frame is first asked for.
class _PlacedLater extends SceneAgent {
  _PlacedLater(
    this._source, {
    this.facing = false,
    required super.name,
    required super.keys,
    super.visible,
    super.meshes,
    super.bones,
    this.jointsOf,
    super.text,
    super.textLine,
    super.keysVersion,
    super.keysSet,
    super.keyMarks,
    TextureSwaps? Function(String name)? texturesOf,
  }) : _texturesOf = texturesOf,
       super(position: const [], rotation: const [], world: _noWorld);
  final RuntimeFrameSource _source;

  /// The agent whose pose skins this one, null without a skeleton.
  final String? jointsOf;

  @override
  JointTable? get jointTable {
    final posed = jointsOf;
    return posed == null ? null : _source._skinOf(posed);
  }

  /// The agent's texture swaps, asked for when a draw first reads them:
  /// most agents of a frame draw nothing, and the lookup is by name.
  final TextureSwaps? Function(String name)? _texturesOf;
  @override
  TextureSwaps? get textures => (_swaps ??= (_texturesOf?.call(name),)).$1;
  (TextureSwaps?,)? _swaps;

  /// Drawn camera facing (`Camera Facing`).
  final bool facing;

  late final (List<double>, List<double>, Float32List) _placed = _source
      ._placement(name, facing: facing);

  @override
  List<double> get position => _placed.$1;
  @override
  List<double> get rotation => _placed.$2;
  @override
  Float32List get world => _placed.$3;
}

final _noWorld = Float32List(16);

/// The numbers of the agents of every frame source over one runtime
/// ([_LiveAgent.id]). The number of a let-go agent is given again first.
final class _AgentNumbers {
  int _next = 0;
  final _free = <int>[];

  // alloc-cold: once per new agent object.
  int take() => _free.isNotEmpty ? _free.removeLast() : _next++;

  // alloc-cold: once per scene close.
  void give(int id) => _free.add(id);

  static final _ofRuntime = Expando<_AgentNumbers>('agent numbers');

  // alloc-cold: once per frame source.
  static _AgentNumbers of(Object runtime) =>
      _ofRuntime[runtime] ??= _AgentNumbers();
}

/// The count that gives the versions of every [_LiveAgent].
int _versions = 0;

/// [_LiveAgent._chain] of a world that the runtime's world made.
const _unknownChain = 1 << 20;

/// The longest chain of attached parents whose world an attached agent's
/// world is made from: [AgentWorld.worldInto] follows 16 parents, and the
/// frame's worlds agree with it below that.
const _keptChain = 12;

extension _SharedSkeletons on RuntimeFrameSource {
  /// Keeps in [memo] the agent whose pose skins entry [a]'s meshes by its
  /// [share] key and that agent's skeleton, found again only when the
  /// slice's answer for the name may have changed.
  void _findShared(_Keyed memo, String share, SliceAgent a) {
    final slice = _slice;
    if (identical(memo.shareOf, share) &&
        identical(memo.shareFor, a) &&
        slice.namesCacheable &&
        memo.shareEpoch == slice.agentEpoch &&
        memo.shareReads == slice.snapReads) {
      return;
    }
    memo
      ..shareOf = share
      ..shareFor = a
      ..shareEpoch = slice.agentEpoch
      ..shareReads = slice.snapReads
      ..sharePosed = a.name
      ..shareSkeleton = a.skeleton;
    if (share.toLowerCase() == a.name.toLowerCase()) return;
    if (slice.agent(share) case final s? when s.skeleton != null) {
      memo
        ..sharePosed = s.name
        ..shareSkeleton = s.skeleton;
    }
  }
}

extension _AttachedWorlds on RuntimeFrameSource {
  /// The world of [l], attached to the root of another agent of this frame,
  /// in scratch: the parent's world placed this frame times [l]'s local
  /// transform, as [AgentWorld.worldInto] makes it. Null when [l] hangs on
  /// a joint, its parent is not in the frame, faces the camera, is being
  /// placed or has a world made of a longer chain.
  Float32List? _attachedWorld(_LiveAgent l) {
    final li = l._parent;
    if (li == null || !li.attached) return null;
    if (!l._parentLiveRead) {
      l
        .._parentLiveRead = true
        .._parentRoot =
            li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        .._parentLive = switch (_slice.agent(li.agent)) {
          final e? => _liveAgents[e],
          null => null,
        };
    }
    if (!l._parentRoot) return null;
    final p = l._parentLive;
    if (p == null ||
        p.name != li.agent ||
        p._listedIn != _listGen ||
        p.facing ||
        p._placing) {
      return null;
    }
    l._placing = true;
    final parent = p.world;
    l._placing = false;
    if (p._chain > _keptChain) return null;
    final v = runtime.world.local(l.name);
    // The world last made here while the parent's world is the same object
    // and the local transform holds bit for bit.
    if (l._attachedHeld &&
        identical(parent, l._attachedFrom) &&
        l._sameLocal(v)) {
      l._chain = p._chain + 1;
      return l._world;
    }
    final out = _worldScratch
      ..setFromTranslationRotationScale(
        v.translation,
        v.rotation,
        RuntimeFrameSource._one,
      );
    final m = _parentScratch..storage.setAll(0, parent);
    m.multiply(out);
    out.setFrom(m);
    l
      .._chain = p._chain + 1
      .._attachedFrom = parent
      .._attachedHeld = true
      .._setLocal(v);
    return out.storage;
  }
}
