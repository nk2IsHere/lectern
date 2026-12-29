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

class _Layer {
  _Layer(this.ops, this.joints, this.vops, this.values);

  /// The records of the agent that the poses pass gathers into this layer,
  /// null in the values pass.
  PoseOps? ops;

  /// The layer's number among the agent's records, -1 in the values pass.
  int joints;

  /// The value records of the agent that the values pass gathers into this
  /// layer, null in the poses pass.
  ValueOps? vops;

  /// The layer's number among the agent's value records, -1 in the poses
  /// pass.
  int values;

  _Parts? _own;

  /// Empties the layer for a new frame's use as layer [j] of [ops] and
  /// layer [v] of [vops] in the engine's pool. Its maps and lists keep their
  /// storage.
  void _reuse(PoseOps? ops, int j, ValueOps? vops, int v) {
    this.ops = ops;
    joints = j;
    this.vops = vops;
    values = v;
    // Only lists that hold entries are cleared. A KeptList's clear fills
    // its old range and costs a call even when it is empty.
    if (_private case final p? when p.isNotEmpty) p.clear();
    if (_held.isNotEmpty) _held.clear();
  }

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

  /// Adds joint value [v] to the Mover's mixer [mixer] of this layer's value
  /// records, [moverAbsolute] for `absoluteNode` and clip movers,
  /// [moverRelative] for the velocity mixer +0x78, [moverTransient] for the
  /// transient mixer +0x74 and [moverPath] for walk paths, which nest apart
  /// from the absolute mixer and join it at the agent.
  void joint(
    int mixer,
    JointValue v,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
  ) {
    final o = vops;
    if (o == null || values < 0) return;
    o.writeJoint(
      values,
      mixer,
      v.rotation.storage,
      v.translation.storage,
      priority,
      weight,
      additiveMix,
      additive,
    );
  }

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

  /// Adds property value [c] of key [key] at time [t] to this layer's
  /// value records. A value flagged 0x400000 resolves its LocationInfo's
  /// agent up [resolveIn]'s remap chain.
  void prop(
    String key,
    Control c,
    double t,
    int priority,
    double weight,
    double additiveMix,
    ChoreEngine engine,
    ChoreAgentInst? resolveIn,
  ) {
    final o = vops;
    if (o == null || values < 0) return;
    // The mixers are keyed by flags too (0x180000): transient values mix
    // apart from persistent ones of the same name.
    var slot = c.valueSlot;
    if (slot < 0) {
      slot = c.valueSlot = c.flags & 0x100000 != 0
          ? _mixSlot('$key$_transientMark', key, _useTransient, 0)
          : _mixSlot(key, key, _usePersistent, 0);
    }
    _write(o, slot, c, t, priority, weight, additiveMix, engine, resolveIn);
  }

  void _write(
    ValueOps o,
    int slot,
    Control c,
    double t,
    int priority,
    double weight,
    double additiveMix,
    ChoreEngine engine,
    ChoreAgentInst? resolveIn,
  ) {
    final kind = _kindOf(c);
    int source, channels = 0;
    if (kind == kindFloat) {
      source = engine._curveRowOf(c);
    } else if (kind == kindVector) {
      source = engine._curveRowOf(c);
      // An empty vector control has no value, which mixes as no channel.
      channels = c.values.isEmpty ? 0 : c.channelCurves!.length;
    } else {
      source = o.object(
        _mapped(
          engine,
          resolveIn,
          kind == kindLocation ? c.locationAt(t) : c.values.step(t),
        ),
      );
    }
    o.writeValue(
      valueHead(kind, channels, c.additive, _mixLocation[slot]),
      values,
      slot,
      source,
      t,
      priority,
      weight,
      additiveMix,
    );
  }

  /// Adds texture-instance value [c], which mixes like a property of its
  /// type, apart from the property sets and from the transient split. The
  /// render object's mixers have no transient side.
  void texture(
    Control c,
    double t,
    int priority,
    double weight,
    double additiveMix,
    ChoreEngine engine,
  ) {
    final o = vops;
    if (o == null || values < 0) return;
    var slot = c.valueSlot;
    if (slot < 0) {
      slot = c.valueSlot = _mixSlot(
        '$_textureMark${c.kind}:${c.crc}',
        c.crc,
        _useTexture,
        c.kind,
      );
      // A texture value mixes as a float or as a stepped value.
      if (c.floats == null) c.valueKind = kindStepped;
    }
    _write(o, slot, c, t, priority, weight, additiveMix, engine, null);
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

  /// A stepped value, its LocationInfo agent resolved up [ai]'s remap
  /// chain when given (0x400000 values).
  static Object? _mapped(ChoreEngine? e, ChoreAgentInst? ai, Object? v) =>
      ai == null ? v : e!._resolveLocation(ai, v);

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
      values,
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
    -1,
  );

  /// [addParts] with positional parameters, which the hot callers use: AOT
  /// passes named parameters boxed, a double per call (perf). With [clock],
  /// the clock entity of the outer resource's binding, the joints' merge
  /// takes the binding's additive mix and weight from the store.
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
    int clock,
  ) {
    final ops = this.ops;
    if (!mask.drop && ops != null && p.joints >= 0) {
      final w = mask.weights;
      ops.writeMerge(
        joints,
        p.joints,
        w == null ? -1 : ops.assets.mask(w),
        additiveMix,
        priority,
        maskScale,
        clock,
      );
    }
    if (p.values >= 0 && values >= 0 && !(dropProps && dropMover)) {
      vops!.writeMerge(
        values,
        p.values,
        priority,
        additiveMix,
        maskScale,
        (dropLocation ? mergeDropLocation : 0) |
            (dropProps ? mergeDropProps : 0) |
            (dropMover ? mergeDropMover : 0) |
            (mergePath ? valueMergePath : 0),
      );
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
  }
}

class _Parts {
  /// Empty, for its layer to [fill].
  _Parts.blank();

  void fill(
    int joints,
    int values,
    Map<int, MixParts<JointValue>> private,
    List<Set<String>>? heldSets,
  ) {
    this.joints = joints;
    this.values = values;
    this.private = private;
    this.heldSets = heldSets;
  }

  /// The layer's number among the agent's records, -1 in the values pass.
  int joints = -1;

  /// The layer's number among the agent's value records, -1 in the poses
  /// pass.
  int values = -1;

  /// [_Layer.private] mixed, by host joint index.
  Map<int, MixParts<JointValue>> private = const {};

  /// [_Layer.heldSets].
  List<Set<String>>? heldSets;
}

/// An agent's joints as SklNode::Update last stored them. Its entity's
/// `PoseLocal` in the pose store holds the values of the name slots of the
/// skeleton that it was last finished with. It keeps the values of the names
/// that skeleton lacks and the views of its two pose ranges of each kind.
class _Current {
  // alloc-cold: once per agent
  _Current() {
    entity.owner = this;
    views = [
      for (var i = 0; i < 4; i++) PoseView(entity, world: i < 2, range: i & 1),
    ];
  }

  final entity = PoseEntity();

  /// The pose views, ranges 0 and 1 of the pose and then of the absolute
  /// pose.
  late final List<PoseView> views;

  /// The skeleton with unique names that the values were last bound to,
  /// null after a skeleton with repeated names.
  SkeletonData? _sk;

  /// The values of names outside the skeleton of the entity's slots.
  final others = <String, JointValue>{};

  /// The views whose values the next finish holds from, the latest state's
  /// pose and absolute pose. Null after a bind.
  PoseView? lastPosed, lastAbsolute;

  /// The views that the latest state holds. A bind keeps them. The next
  /// finish writes the other ranges, which gives the world's record a new
  /// pose object to note.
  PoseView? statePosed, stateAbsolute;

  /// The four views above before a held finish this frame. The render step's
  /// mix of a held skeleton writes the held finish's ranges again, so the
  /// frame's pose stays in a view that the last frame's state does not hold.
  PoseView? heldPosed, heldAbsolute, heldStatePosed, heldStateAbsolute;

  /// The state that an undriven frame made from these values, null for none
  /// or after values were written.
  AgentState? idle;

  /// Set while the entity's records wait for a run.
  bool pending = false;

  /// Before the render step's mix of a skeleton the poses pass held.
  void unhold() {
    lastPosed = heldPosed;
    lastAbsolute = heldAbsolute;
    statePosed = heldStatePosed;
    stateAbsolute = heldStateAbsolute;
  }

  /// The pose range that the latest state does not hold.
  int get posedRange => identical(statePosed, views[0]) ? 1 : 0;

  /// The absolute range that the latest state does not hold.
  int get absoluteRange => identical(stateAbsolute, views[2]) ? 1 : 0;

  /// The snapshot's values of the slots and the ranges, until the engine
  /// puts them into its store.
  List<double>? _snapLocal, _snapAbsolute, _snapWorld;
  SkeletonData? _snapSlots;

  /// Puts the snapshot's values into a new entity of [store].
  // alloc-cold: a snapshot
  void restore(ChorePoses store) {
    entity
      ..store = null
      ..id = -1
      ..slots = null;
    store.place(entity);
    final sk = _snapSlots;
    if (sk != null) {
      final slots = entity.slots = store.slotsOf(sk);
      store.restore(entity.id, slots, _snapLocal!, _snapAbsolute!, _snapWorld!);
    }
    _snapSlots = null;
    _snapLocal = _snapAbsolute = _snapWorld = null;
  }

  /// Binds the entity's slots to [sk] when they are another skeleton's. The
  /// held values of the old slots go to [others] by name and the new slots
  /// take theirs from it.
  void bindSlots(ChorePoses store, SkeletonData sk) {
    final had = entity.slots;
    if (had == null || !identical(had.skeleton, sk)) _rebind(store, sk, had);
  }

  // alloc-cold: a skeleton bound to an agent
  void _rebind(ChorePoses store, SkeletonData sk, PoseSlots? had) {
    final id = entity.id;
    if (had != null) {
      for (var s = 0; s < had.length; s++) {
        final v = store.heldValue(id, s);
        if (v != null) others[had.names[s]] = v;
      }
    }
    final slots = entity.slots = store.slotsOf(sk);
    store.bind(id, slots, others.remove);
  }

  /// Binds the SklNode values to the skeleton [sk] with unique names, or
  /// with null to one with repeated names. A new skeleton has no latest views
  /// and no idle state.
  void bind(SkeletonData? sk) {
    if (identical(sk, _sk)) return;
    idle = null;
    _sk = sk;
    lastPosed = lastAbsolute = null;
  }
}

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
  _registerBodySnap(reg);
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
      'chore.PoseCurrent',
      make: (r) {
        final c = _Current();
        (r.env[ChoreEngine] as ChoreEngine?)?._readCurrents.add(c);
        return c;
      },
      writeNew: (w, o) {},
      write: (w, o) {
        final store = o.entity.store, id = o.entity.id;
        final slots = store == null ? null : o.entity.slots;
        final t = store?.tables;
        int at(PoseView? v) => v == null ? -1 : o.views.indexOf(v);
        w
          ..ref(o._sk)
          ..ref(slots?.skeleton)
          ..doubles([
            if (slots != null)
              for (var i = 0; i < slots.length * 8; i++)
                t!.poseLocal.joints(id, i >> 3, i & 7),
          ])
          ..doubles([
            if (slots != null)
              for (var i = 0; i < slots.length * 14; i++)
                t!.poseAbsolute.joints(id, i ~/ 7, i % 7),
          ])
          ..doubles([
            if (slots != null)
              for (var i = 0; i < slots.length * 14; i++)
                t!.poseWorld.joints(id, i ~/ 7, i % 7),
          ])
          ..int_(at(o.lastPosed))
          ..int_(at(o.lastAbsolute))
          ..int_(at(o.heldPosed))
          ..int_(at(o.heldAbsolute))
          ..map(o.others, w.str, w.ref)
          ..ref(o.idle);
      },
      read: (r, o) {
        o
          .._sk = r.ref<SkeletonData?>()
          .._snapSlots = r.ref<SkeletonData?>()
          .._snapLocal = r.doubles()
          .._snapAbsolute = r.doubles()
          .._snapWorld = r.doubles();
        PoseView? view(int i) => i < 0 ? null : o.views[i];
        o
          ..lastPosed = view(r.int_())
          ..lastAbsolute = view(r.int_())
          ..heldPosed = view(r.int_())
          ..heldAbsolute = view(r.int_());
        // Between two frames the latest state holds the views of the last
        // finish.
        o
          ..statePosed = o.lastPosed
          ..stateAbsolute = o.lastAbsolute
          ..heldStatePosed = o.heldPosed
          ..heldStateAbsolute = o.heldAbsolute;
        r.mapInto(o.others, r.str, r.ref<JointValue>);
        o.idle = r.ref<AgentState?>();
      },
    )
    ..codec<PoseView>(
      'chore.PoseView',
      writeNew: (w, o) {
        final c = o.entity.owner! as _Current;
        w
          ..ref(c)
          ..int_(c.views.indexOf(o));
      },
      make: (r) => r.ref<_Current>().views[r.int_()],
    );
}
