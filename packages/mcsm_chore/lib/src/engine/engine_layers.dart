part of 'engine.dart';

/// One ChoreAgentInst's SkeletonPose mixer lists ([ChoreEngine._poseOrder]):
/// binding indices, the active list priority-sorted, the inactive list
/// head first.
class _PoseOrder {
  _PoseOrder(this.member)
    : wasActive = List<bool>.filled(member.length, false),
      wasMasking = List<bool>.filled(member.length, false);

  final List<bool> member;
  final List<bool> wasActive, wasMasking;
  // alloc: once per chore agent instance
  final active = KeptList<int>(), inactive = KeptList<int>();
  // alloc: once per chore agent instance
  final order = KeptList<int>();
  bool dirty = true;
}

/// Each key's transient mixer name ([_transientMark] appended), made once
/// instead of a string per value a frame.
final _transientKey = <String, String>{};

/// The reverse: a transient mixer name's key.
final _transientBase = <String, String>{};

class _Layer {
  /// [joints]: the joint entries, in [frame] (sized to the skeleton the
  /// joint indices are of).
  _Layer(this.frame, this.joints);

  final JointFrame frame;

  /// Per joint index, its entries (struct-of-arrays in [frame]; perf).
  JointLayer joints;

  _Parts? _own;

  /// Emptied for a new frame's use over [j] (the engine's pool, _layer):
  /// its maps and lists kept, cleared; its property slots kept for the
  /// next use's same keys.
  void _reuse(JointLayer j) {
    joints = j;
    _use++;
    _liveN = 0;
    // Only lists that hold entries are cleared. A KeptList's clear fills
    // its old range and costs a call even when it is empty.
    _empty(_mover);
    _empty(_relative);
    _empty(_transient);
    _empty(_path);
    if (_private case final p? when p.isNotEmpty) p.clear();
    _empty(_held);
  }

  static void _empty(KeptList<Object?>? l) {
    if (l != null && l.isNotEmpty) l.clear();
  }

  /// The property mixers by key, kept across the layer's uses (perf: a map
  /// cleared each frame dropped its storage, and each key had a new list).
  Map<String, _PropSlot>? _slots;

  /// This use's live slots in their first write's order (the order a map
  /// made per frame had), the first [_liveN] of them.
  final _live = <_PropSlot>[];
  int _liveN = 0;

  /// The layer's use count ([_PropSlot.use]).
  int _use = 0;

  /// [key]'s slot, opened for this use: emptied on its first write.
  _PropSlot _slot(String key) {
    final slots = _slots ??= {};
    final s = slots[key] ??= _PropSlot(key);
    if (s.use != _use) {
      s
        ..use = _use
        ..used = 0
        ..ops = null;
      if (_liveN < _live.length) {
        _live[_liveN] = s;
      } else {
        _live.add(s);
      }
      _liveN++;
    }
    return s;
  }

  // The other mixers' entries, made when first written (perf: most layers
  // have none).
  // Kept collections (perf: cleared with each reuse, the default ones gave
  // their storage up and grew again every frame).
  KeptList<MixEntry<JointValue>>? _mover, _relative, _transient, _path;

  /// EngineRules.transientUnderPersistent, set by the engine's pool.
  bool transientUnderPersistent = false;

  /// The transient entries with the persistent ones above them, kept.
  // alloc: once per pooled layer
  final _masked = KeptList<MixEntry<JointValue>>();
  KeptMap<int, List<MixEntry<JointValue>>>? _private;

  /// [private]'s lists by host joint, kept across uses.
  final _privateLists = <int, KeptList<MixEntry<JointValue>>>{};

  /// The transient (0x100000) property keys registered by the chore agents
  /// gathered into this layer (AddAnimation's map +0x44 nodes), by key crc:
  /// the instances' cached sets, not copied.
  /// The transient-held key sets of the layer's chores, in a kept list
  /// (null when none; perf: a list per layer a frame).
  List<Set<String>>? get heldSets => _held.isEmpty ? null : _held;
  final _held = KeptList<Set<String>>();

  void addHeld(Set<String> keys) => _held.add(keys);

  List<MixEntry<JointValue>> get mover => _mover ??= KeptList();

  /// The `relativeNode` mixer's entries (the Mover's velocity mixer +0x78).
  List<MixEntry<JointValue>> get relative => _relative ??= KeptList();

  /// Transient kind-4 entries (flag 0x100000; the Mover's mixer +0x74).
  List<MixEntry<JointValue>> get transient => _transient ??= KeptList();

  /// The `pathDistanceNode` mixer's entries (walk paths): mixed apart from
  /// [mover] through nesting, merged into the agent's mover at the top.
  List<MixEntry<JointValue>> get path => _path ??= KeptList();

  /// Rotate Host Node values (Use Private Node) by host joint index: the
  /// private node `<host>:procedural look`, inserted between the host and
  /// its parent, is a plain node with its own mixer, so its entries nest
  /// like the other non-skeletal values.
  Map<int, List<MixEntry<JointValue>>> get private => _private ??= KeptMap();

  /// Host joint [j]'s private entries this use: its kept list, emptied on
  /// its first use.
  List<MixEntry<JointValue>> privateAt(int j) {
    final p = private;
    final had = p[j];
    if (had != null) return had;
    final l = (_privateLists[j] ??= KeptList())..clear();
    p[j] = l;
    return l;
  }

  void prop(
    String key,
    Control c,
    double t,
    int priority,
    double weight,
    double additiveMix, {
    ChoreEngine? engine,
    ChoreAgentInst? resolveIn,
  }) {
    // The mixers are keyed by flags too (0x180000): transient values mix
    // apart from persistent ones of the same name.
    if (c.flags & 0x100000 != 0) {
      key = _transientKey[key] ??= '$key$_transientMark';
    }
    final f = c.floats;
    final s = _slot(key);
    s.ops ??= f != null
        ? const _FloatValues()
        : c.isColor
        ? const _ColorValues()
        : c.type.startsWith('Handle<')
        ? const StepOps<Object?>(topGroup: true)
        : c.type == 'LocationInfo'
        ? const LocationOps()
        : const StepOps<Object?>();
    s.add(
      f != null
          ? f.evalFloat(t)
          : c.isColor
          ? c.colorAt(t)
          : _mapped(
              engine,
              resolveIn,
              c.type == 'LocationInfo' ? c.locationAt(t) : c.values.step(t),
            ),
      priority,
      weight,
      additiveMix,
      // 0x10000: the value lands in the additive slot (strings never show).
      c.additive,
      weight,
    );
  }

  /// A texture-instance value ([_textureMark]): mixed like a property of
  /// its type, kept apart from the property sets (and from the transient
  /// split: the render object's mixers have no transient side).
  void texture(
    Control c,
    double t,
    int priority,
    double weight,
    double additiveMix,
  ) {
    final key = '$_textureMark${c.kind}:${c.crc}';
    final f = c.floats;
    final s = _slot(key);
    s.ops ??= f != null ? const _FloatValues() : const StepOps<Object?>();
    s.add(
      f != null ? f.evalFloat(t) : c.values.step(t),
      priority,
      weight,
      additiveMix,
      c.additive,
      weight,
    );
    _textureNames[c.crc] = c.name;
  }

  /// The texture values' names by crc (the value's own name when resolved).
  static final _textureNames = <String, String>{};

  /// [private]'s entries mixed, into the layer's own map (perf: a map and
  /// an entry walk per layer a frame).
  Map<int, MixParts<JointValue>> _mixPrivate(
    Map<int, List<MixEntry<JointValue>>> private,
  ) {
    final out = _mixedPrivate..clear();
    for (final key in private.keys) {
      out[key] = mixJointParts(private[key]!, const JointOps());
    }
    return out;
  }

  final _mixedPrivate = KeptMap<int, MixParts<JointValue>>();

  /// This use's live slots, each mixed into its [_PropSlot.mixed].
  List<_PropSlot> _mixProps() {
    final live = _live;
    if (live.length != _liveN) live.length = _liveN;
    for (var i = 0; i < live.length; i++) {
      live[i].mix();
    }
    return live;
  }

  /// A stepped value, its LocationInfo agent resolved up [ai]'s remap
  /// chain when given (0x400000 values).
  static Object? _mapped(ChoreEngine? e, ChoreAgentInst? ai, Object? v) =>
      ai == null ? v : e!._resolveLocation(ai, v);

  static MixParts<JointValue>? _mixed(List<MixEntry<JointValue>>? l) =>
      l == null || l.isEmpty ? null : mixJointParts(l, const JointOps());

  /// The transient mixer's parts. Under
  /// [EngineRules.transientUnderPersistent] the persistent entries above
  /// the transient ones join their walk, so a full-weight blocking track
  /// leaves a lower clip's transient mover no weight.
  MixParts<JointValue>? _mixedTransient() {
    final t = _transient;
    if (t == null || t.isEmpty) return null;
    final m = _mover;
    if (!transientUnderPersistent || m == null || m.isEmpty) return _mixed(t);
    var top = t[0].priority;
    for (var i = 1; i < t.length; i++) {
      if (t[i].priority > top) top = t[i].priority;
    }
    var above = false;
    for (var i = 0; i < m.length && !above; i++) {
      final e = m[i];
      above = !e.additive && e.priority > top && e.weight >= 1e-5;
    }
    if (!above) return _mixed(t);
    final l = _masked..clear();
    for (var i = 0; i < t.length; i++) {
      l.add(t[i]);
    }
    for (var i = 0; i < m.length; i++) {
      final e = m[i];
      if (!e.additive && e.priority > top) l.add(e);
    }
    return _mixed(l);
  }

  /// The velocity mixer's parts: the Mover steps by lerp(0, rel.t, w) with
  /// w the shown group's weight not capped at 1, so a resource contribution
  /// curve that overshoots (a smooth 0-1-1-0 curve peaks at 1.125) speeds
  /// the root motion up (formats/telltale/engine-api/walking.md, "The
  /// Mover's relativeNode").
  static MixParts<JointValue>? _mixedVelocity(List<MixEntry<JointValue>>? l) {
    final parts = _mixed(l);
    if (parts == null || !parts.hasMain) return parts;
    int? top;
    var w = 0.0;
    for (final e in l!) {
      if (e.additive || !(e.weight >= 1e-5)) continue;
      if (top == null || e.priority > top) {
        top = e.priority;
        w = e.weight;
      } else if (e.priority == top && e.weight > w) {
        w = e.weight;
      }
    }
    if (w > 1) parts.coverage = w;
    return parts;
  }

  /// The layer's mixes; the joints are mixed where the parts are used
  /// ([addParts], [ChoreEngine._finish]).
  _Parts parts() {
    // No maps for the layers without property or private entries (most):
    // the shared empty ones (perf).
    final private = _private;
    // The layer's own parts object and slots, refilled: a layer's parts
    // are taken once a frame and used within it (perf: an object and a
    // map per layer a frame).
    return (_own ??= _Parts.blank())..fill(
      joints,
      _liveN == 0 ? const [] : _mixProps(),
      _mixed(_mover),
      _mixed(_path),
      _mixedVelocity(_relative),
      _mixedTransient(),
      private == null || private.isEmpty ? const {} : _mixPrivate(private),
      heldSets,
    );
  }

  /// A nested (or chore-level) mixer's output entering this layer at
  /// [priority], masked by the outer resource's groups; [additiveMix] is the
  /// outer resource's (its controller's 1 − additive(t)). [mergePath]: the
  /// path mixer joins the mover's entries (the agent's Mover level).
  void addParts(
    _Parts p, {
    required int priority,
    GroupMask mask = const GroupMask(false, null),
    bool dropMover = false,
    bool dropProps = false,
    bool dropLocation = false,
    double additiveMix = 1,
    bool mergePath = false,
    double maskScale = 1,
  }) => addPartsAt(
    p,
    priority,
    mask,
    dropMover,
    dropProps,
    dropLocation,
    additiveMix,
    mergePath,
    maskScale,
  );

  /// [addParts] with positional parameters, which the hot callers use: AOT
  /// passes named parameters boxed, a double per call (perf).
  void addPartsAt(
    _Parts p,
    int priority,
    GroupMask mask,
    bool dropMover,
    bool dropProps,
    bool dropLocation,
    double additiveMix,
    bool mergePath,
    double maskScale,
  ) {
    if (!mask.drop) {
      frame.addMixedAt(
        p.joints,
        joints,
        priority,
        mask.weights,
        additiveMix,
        maskScale,
      );
    }
    if (!dropProps && p.props.isNotEmpty) {
      final from = p.props;
      for (var i = 0; i < from.length; i++) {
        final f = from[i];
        if (dropLocation && f.key.startsWith(_locationKey)) continue;
        final to = _slot(f.key);
        to.ops ??= f.ops;
        // MixParts.addEntriesTo at mask 1, into the slot's kept entries.
        final m = f.mixed;
        final mix = additiveMix * m.additiveMix;
        if (m.hasMain && m.coverage >= 1e-5) {
          to.add(m.main, priority, m.coverage, mix, false, maskScale);
        }
        if (m.hasAdditive) {
          to.add(m.additive, priority, 1.0, mix, true, maskScale);
        }
      }
    }
    if (!dropProps && p.heldSets != null) {
      final to = _held;
      for (final set in p.heldSets!) {
        to.add(
          dropLocation && set.any((k) => k.startsWith(_locationKey))
              ? {
                  for (final k in set)
                    if (!k.startsWith(_locationKey)) k,
                }
              : set,
        );
      }
    }
    if (!dropProps && p.private.isNotEmpty) {
      final from = p.private;
      for (final key in from.keys) {
        addJointEntriesTo(
          from[key]!,
          privateAt(key),
          priority: priority,
          additiveMix: additiveMix,
          maskScale: maskScale,
        );
      }
    }
    if (!dropMover && p.mover != null) {
      addJointEntriesTo(
        p.mover!,
        mover,
        priority: priority,
        additiveMix: additiveMix,
      );
    }
    if (!dropMover && p.path != null) {
      addJointEntriesTo(
        p.path!,
        mergePath ? mover : path,
        priority: priority,
        additiveMix: additiveMix,
      );
    }
    if (!dropMover && p.relative != null) {
      addJointEntriesTo(
        p.relative!,
        relative,
        priority: priority,
        additiveMix: additiveMix,
      );
    }
    if (!dropMover && p.transient != null) {
      addJointEntriesTo(
        p.transient!,
        transient,
        priority: priority,
        additiveMix: additiveMix,
      );
    }
  }
}

class _Parts {
  /// Empty, for its layer to [fill].
  _Parts.blank();

  void fill(
    JointLayer joints,
    List<_PropSlot> props,
    MixParts<JointValue>? mover,
    MixParts<JointValue>? path, [
    MixParts<JointValue>? relative,
    MixParts<JointValue>? transient,
    Map<int, MixParts<JointValue>> private = const {},
    List<Set<String>>? heldSets,
  ]) {
    this.joints = joints;
    this.props = props;
    this.mover = mover;
    this.path = path;
    this.relative = relative;
    this.transient = transient;
    this.private = private;
    this.heldSets = heldSets;
  }

  /// The joint entries, not yet mixed ([JointFrame.mix] per joint).
  late JointLayer joints;

  /// The mixed properties, in their first write's order (the layer's live
  /// slots: read their [_PropSlot.mixed] within the frame).
  List<_PropSlot> props = const [];
  MixParts<JointValue>? mover, path, relative, transient;

  /// [_Layer.private] mixed, by host joint index.
  Map<int, MixParts<JointValue>> private = const {};

  /// [_Layer.heldSets].
  List<Set<String>>? heldSets;
}

/// One property key's mixer in a [_Layer], kept across its uses: its
/// entries' objects refilled by index (perf).
final class _PropSlot {
  _PropSlot(this.key);
  final String key;

  /// The first write's ops this use (as a per-frame map's `??=`).
  MixOps<Object?>? ops;

  /// The [_Layer._use] it was last opened in.
  int use = -1;

  /// Its entries; the first [used] are this use's.
  final _entries = <MixEntry<Object?>>[];
  int used = 0;

  /// [mix]'s output.
  MixParts<Object?> mixed = MixParts.none();

  void add(
    Object? value,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
    double maskWeight,
  ) {
    if (used < _entries.length) {
      _entries[used++]
        ..value = value
        ..priority = priority
        ..weight = weight
        ..additiveMix = additiveMix
        ..additive = additive
        ..maskWeight = maskWeight;
      return;
    }
    _entries.add(
      MixEntry<Object?>(
        value,
        priority: priority,
        weight: weight,
        additiveMix: additiveMix,
        additive: additive,
        maskWeight: maskWeight,
      ),
    );
    used++;
  }

  void mix() {
    if (_entries.length != used) _entries.length = used;
    // Into the slot's own parts (made once): its readers take them within
    // the frame.
    mixPartsInto = _parts ??= MixParts.none();
    try {
      mixed = mixParts(_entries, ops!);
    } finally {
      mixPartsInto = null;
    }
  }

  MixParts<Object?>? _parts;
}

/// Float properties through [FloatOps], as Object? values.
class _FloatValues extends MixOps<Object?> {
  const _FloatValues();
  static const _f = FloatOps();
  @override
  Object? weightedSum(List<(Object?, double)> items) =>
      _f.weightedSum([for (final (v, w) in items) ((v as num).toDouble(), w)]);

  // One and two values directly, the fold's arithmetic in its order (perf:
  // a list of records, its copy and a closure per mixed key a frame).
  @override
  Object? weighted1(Object? v, double w) =>
      _f.weighted1((v as num).toDouble(), w);

  // Both steps unboxed, one value made (perf: the step between boxed).
  @override
  Object? weighted1Twice(Object? v, double w1, double w2) =>
      _f.weighted1(_f.weighted1((v as num).toDouble(), w1), w2);

  // 0.0 + (0.0 + v · 1) · 1 is v for every double but −0.0 (it gives 0.0)
  // and a NaN: the value's own object then (perf: a boxed double per mixed
  // key a frame).
  @override
  Object? weightedWhole(Object? v) =>
      v is double && v == v && !(v == 0 && v.isNegative)
      ? v
      : weighted1Twice(v, 1.0, 1.0);
  @override
  Object? weighted2(Object? a, double wa, Object? b, double wb) =>
      _f.weighted2((a as num).toDouble(), wa, (b as num).toDouble(), wb);
  @override
  Object? lerp(Object? a, Object? b, double t) =>
      _f.lerp((a as num).toDouble(), (b as num).toDouble(), t);
  @override
  Object? get additiveIdentity => 0.0;
  @override
  Object? scaleAdditive(Object? delta, double w) =>
      _f.scaleAdditive((delta as num).toDouble(), w);
  @override
  Object? combineAdditive(Object? acc, Object? delta) =>
      _f.combineAdditive((acc as num).toDouble(), (delta as num).toDouble());
  @override
  Object? applyAdditive(Object? base, Object? acc) =>
      _f.applyAdditive((base as num).toDouble(), (acc as num).toDouble());
}

/// Vector properties (Color [r, g, b, a], Vector2/3/4): the float rules per
/// channel.
class _ColorValues extends MixOps<Object?> {
  const _ColorValues();
  static List<double> _c(Object? v) =>
      v is List ? [for (final x in v) (x as num).toDouble()] : const [];
  static List<double> _map(
    Object? a,
    Object? b,
    double Function(double, double) f,
  ) {
    final x = _c(a), y = _c(b);
    final n = x.length > y.length ? x.length : y.length;
    return [
      for (var i = 0; i < n; i++)
        f(i < x.length ? x[i] : 0, i < y.length ? y[i] : 0),
    ];
  }

  @override
  Object? weightedSum(List<(Object?, double)> items) {
    var out = <double>[];
    for (final (v, w) in items) {
      final c = _c(v);
      if (c.length > out.length) {
        out = [...out, for (var i = out.length; i < c.length; i++) 0.0];
      }
      for (var i = 0; i < c.length; i++) {
        out[i] += c[i] * w;
      }
    }
    return out;
  }

  // One and two values directly, [weightedSum]'s arithmetic in its order
  // (perf: a record list, copies of the values and the sum's growth per
  // mixed key a frame).
  @override
  Object? weighted1(Object? v, double w) => [
    if (v is List)
      for (var i = 0; i < v.length; i++) 0.0 + (v[i] as num).toDouble() * w,
  ];

  // Both steps per channel, one list made (perf: the step's list between).
  @override
  Object? weighted1Twice(Object? v, double w1, double w2) => [
    if (v is List)
      for (var i = 0; i < v.length; i++)
        0.0 + (0.0 + (v[i] as num).toDouble() * w1) * w2,
  ];

  @override
  Object? weighted2(Object? a, double wa, Object? b, double wb) {
    final la = a is List ? a.length : 0, lb = b is List ? b.length : 0;
    final out = List<double>.filled(la > lb ? la : lb, 0.0, growable: true);
    for (var i = 0; i < la; i++) {
      out[i] += ((a as List)[i] as num).toDouble() * wa;
    }
    for (var i = 0; i < lb; i++) {
      out[i] += ((b as List)[i] as num).toDouble() * wb;
    }
    return out;
  }

  @override
  Object? lerp(Object? a, Object? b, double t) =>
      _map(a, b, (x, y) => x + (y - x) * t);
  // A Color's identity keeps its four channels; other vectors take their
  // length from the value they meet ([_map] pads with 0).
  @override
  Object? get additiveIdentity => const <double>[];
  @override
  Object? scaleAdditive(Object? delta, double w) => [
    for (final x in _c(delta)) x * w,
  ];
  @override
  Object? combineAdditive(Object? acc, Object? delta) =>
      _map(acc, delta, (x, y) => x + y);
  @override
  Object? applyAdditive(Object? base, Object? acc) =>
      _map(base, acc, (x, y) => x + y);
}

/// An agent's current joint values (SklNode's stored values) by name, as
/// a list over the skeleton it was last finished with plus the names that
/// skeleton lacks (perf: no map per joint; the same name → value mapping).
class _Current {
  SkeletonData? _sk;

  /// The agent's own per-joint values the unique-name path of
  /// [ChoreEngine._finish] copies each frame's results into (perf: no new
  /// value per joint per frame): two per joint for the main (absolute)
  /// value and, made when first needed, two for a posed value that differs
  /// from it. A frame writes the one of each pair its latest state does not
  /// hold, so that state stays intact while it is the latest, the only one
  /// anything keeps (the world, the runtime's states, the replica, [idle]).
  List<JointValue> mainA = const [], mainB = const [];
  List<JointValue?> _posedA = const [], _posedB = const [];

  /// The latest state's posed values by joint (the unique-name path).
  List<JointValue> lastPosed = const [];

  /// The latest state's absolute values by joint (the unique-name path).
  List<JointValue> lastAbsolute = const [];

  /// The lists [lastPosed] and [lastAbsolute] were before a held finish
  /// this frame: the render step's mix of a held skeleton ([unhold]) writes
  /// the held finish's lists again, so the frame's pose stays in a map the
  /// last frame's state does not hold (the replica takes a pose when its
  /// map changes; the last frame's map would leave it the stale pose).
  List<JointValue> heldPosed = const [], heldAbsolute = const [];

  /// Before the render step's mix of a skeleton the poses pass held.
  void unhold() {
    lastPosed = heldPosed;
    lastAbsolute = heldAbsolute;
  }

  // The two lists of each kind the frames alternate between.
  List<JointValue> _poseListA = const [], _poseListB = const [];
  List<JointValue> _absListA = const [], _absListB = const [];

  /// A list of [n] posed values for this frame: the one of the two that
  /// [lastPosed] is not (its contents are overwritten).
  List<JointValue> posedList(int n) {
    if (_poseListA.length != n) {
      _poseListA = List<JointValue>.filled(n, _rest0);
      _poseListB = List<JointValue>.filled(n, _rest0);
    }
    return identical(lastPosed, _poseListA) ? _poseListB : _poseListA;
  }

  /// [list]'s map over skeleton [sk], one per kept list (perf: two maps per
  /// agent a frame; they share the lists' lifetimes).
  _JointMap mapOf(SkeletonData sk, List<JointValue> list) {
    for (var i = 0; i < _maps.length; i++) {
      final m = _maps[i];
      if (identical(m._values, list) && identical(m._sk, sk)) return m;
    }
    final m = _JointMap(sk, list);
    if (_maps.length >= 4) _maps.removeAt(0);
    _maps.add(m);
    return m;
  }

  final _maps = <_JointMap>[];

  /// [posedList] for the absolute values ([lastAbsolute]).
  List<JointValue> absoluteList(int n) {
    if (_absListA.length != n) {
      _absListA = List<JointValue>.filled(n, _rest0);
      _absListB = List<JointValue>.filled(n, _rest0);
    }
    return identical(lastAbsolute, _absListA) ? _absListB : _absListA;
  }

  /// The value of [_posedA]/[_posedB] at joint [j] that [lastPosed] does not
  /// hold.
  JointValue posedOut(int j) {
    final a = _posedA[j] ??= _owned(), b = _posedB[j] ??= _owned();
    return j < lastPosed.length && identical(lastPosed[j], a) ? b : a;
  }

  static JointValue _owned() =>
      JointValue(Quaternion(0, 0, 0, 0), Vector3.zero());

  /// Per joint of the bound skeleton; null where never written.
  List<JointValue?> values = const [];

  /// The values of names outside the bound skeleton.
  final others = <String, JointValue>{};

  /// The state an undriven frame made from these values (null: none, or
  /// values written since).
  AgentState? idle;

  /// Rebinds the list to [sk] (null: every value by name in [others]).
  void bind(SkeletonData? sk) {
    if (identical(sk, _sk)) return;
    idle = null;
    final old = _sk;
    if (old != null) {
      for (var j = 0; j < values.length; j++) {
        if (values[j] case final v?) others[old.joints[j].name] = v;
      }
    }
    _sk = sk;
    values = sk == null
        ? const []
        : [for (final j in sk.joints) others.remove(j.name)];
    final n = sk?.joints.length ?? 0;
    mainA = [for (var j = 0; j < n; j++) _owned()];
    mainB = [for (var j = 0; j < n; j++) _owned()];
    _posedA = List.filled(n, null);
    _posedB = List.filled(n, null);
    lastPosed = const [];
    lastAbsolute = const [];
  }
}

class _JointMap extends MapBase<String, JointValue> {
  _JointMap(this._sk, this._values);
  final SkeletonData _sk;
  final List<JointValue> _values;

  @override
  JointValue? operator [](Object? key) {
    if (key is! String) return null;
    final i = _sk.indexOf(key);
    return i == null ? null : _values[i];
  }

  @override
  bool containsKey(Object? key) => key is String && _sk.indexOf(key) != null;

  @override
  Iterable<String> get keys => _sk.names;

  @override
  Iterable<JointValue> get values => _values;

  @override
  int get length => _values.length;

  @override
  bool get isEmpty => _values.isEmpty;

  @override
  bool get isNotEmpty => _values.isNotEmpty;

  @override
  Iterable<MapEntry<String, JointValue>> get entries => [
    for (var i = 0; i < _values.length; i++) MapEntry(_sk.names[i], _values[i]),
  ];

  @override
  void forEach(void Function(String key, JointValue value) action) {
    for (var i = 0; i < _values.length; i++) {
      action(_sk.names[i], _values[i]);
    }
  }

  @override
  void operator []=(String key, JointValue value) =>
      throw UnsupportedError('a chore pose is read-only');

  @override
  JointValue? remove(Object? key) =>
      throw UnsupportedError('a chore pose is read-only');

  @override
  void clear() => throw UnsupportedError('a chore pose is read-only');
}

/// A placeholder for list slots written before they are read.
final _rest0 = JointValue.identity();

/// A clip on an agent played by its own controller.
class ClipLayer {
  ClipLayer(
    this.agent,
    this.anm,
    this.controller, {
    this.mover = false,
    this.owned = false,
    this.scene,
    this.blend,
  });
  final String agent, anm;
  final Controller controller;

  /// S2's blend-graph entries: clips mixed as one normalised group
  /// (Σw·v / Σw per joint, each entry weighted by its controller's own
  /// contribution, at its own time), the result entering the agent at
  /// [controller]'s priority and own contribution; [anm] is unused. See
  /// formats/s2/walk-animator.md "Mixing".
  final List<(String, Controller)>? blend;

  /// The scene of the agent the clip plays on ([ChoreInst.scene]'s rule).
  final String? scene;

  /// Linked with the Mover: the clip's movers reach the agent.
  final bool mover;

  /// The engine advances [controller].
  final bool owned;
}

/// Adds the codecs of the engine's private per-agent state to [reg].
void registerEngineSnap(SnapRegistry reg) {
  snapListKind<ChoreAgentInst>();
  reg
    ..fn(
      'chore.rootStopped',
      (a) => (a[0]! as ChoreEngine)._rootStopped(
        a[1]! as ChoreInst,
        (a[2]! as List).cast<ChoreAgentInst>(),
      ),
    )
    ..fn(
      'chore.rootActivated',
      (a) => (a[0]! as ChoreEngine)._rootActivated(
        a[1]! as ChoreInst,
        (a[2]! as List).cast<ChoreAgentInst>(),
      ),
    )
    ..fn(
      'chore.rootRemoved',
      (a) => (a[0]! as ChoreEngine)._rootRemovedFn(a[1]! as ChoreInst),
    )
    ..fn(
      'chore.stopClip',
      (a) => (a[0]! as ChoreEngine).stopClipFn(a[1]! as Controller),
    )
    ..codec<_Current>(
      'chore.Current',
      make: (r) => _Current(),
      writeNew: (w, o) {},
      write: (w, o) {
        w
          ..ref(o._sk)
          ..ref(o.mainA)
          ..ref(o.mainB)
          ..ref(o._posedA)
          ..ref(o._posedB)
          ..ref(o.lastPosed)
          ..ref(o.lastAbsolute)
          ..ref(o._poseListA)
          ..ref(o._poseListB)
          ..ref(o._absListA)
          ..ref(o._absListB)
          ..ref(o.values)
          ..map(o.others, w.str, w.ref)
          ..ref(o.idle);
      },
      read: (r, o) {
        o
          .._sk = r.ref<SkeletonData?>()
          ..mainA = r.ref<List<JointValue>>()
          ..mainB = r.ref<List<JointValue>>()
          .._posedA = r.ref<List<JointValue?>>()
          .._posedB = r.ref<List<JointValue?>>()
          ..lastPosed = r.ref<List<JointValue>>()
          ..lastAbsolute = r.ref<List<JointValue>>()
          .._poseListA = r.ref<List<JointValue>>()
          .._poseListB = r.ref<List<JointValue>>()
          .._absListA = r.ref<List<JointValue>>()
          .._absListB = r.ref<List<JointValue>>()
          ..values = r.ref<List<JointValue?>>();
        r.mapInto(o.others, r.str, r.ref<JointValue>);
        o.idle = r.ref<AgentState?>();
      },
    )
    ..codec<_JointMap>(
      'chore.JointMap',
      writeNew: (w, o) {
        w.ref(o._sk);
        w.ref(o._values);
      },
      make: (r) => _JointMap(r.ref<SkeletonData>(), r.ref<List<JointValue>>()),
    );
}
