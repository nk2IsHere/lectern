import 'dart:async';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../props/property_store.dart';
import '../props/property_view.dart';
import '../world/camera_director.dart';
import '../world/lookat_targets.dart';
import '../world/world.dart';
import 'chore_handle.dart';
import 'event_log.dart';
import 'idle_slots.dart';
import 'scheduler.dart';

part 'runtime_base_layers.dart';
part 'runtime_chore_values.dart';
part 'runtime_snap.dart';
part 'runtime_types.dart';
part 'runtime_world.dart';

/// One frame loop over the chore engine:
/// advance the chores, run due driver tasks, evaluate, then apply property
/// output and log events.
class Runtime {
  Runtime(this.slice, {AgentNodes? nodes, EventLog? eventLog})
    : _nodes = nodes,
      log = eventLog ?? EventLog(),
      engine = ChoreEngine(slice),
      scene = SceneView(slice) {
    idle = IdleManager((f, p, loop) => playChore(f, priority: p, loop: loop));
    engine.events.listen(_onChoreEvent);
    engine.attachments.listen(_onAttachment);
    engine.rootRemoved.add(_releaseTransient);
    // First of the play hooks: AddAnimation makes the transient keys local
    // in E before anything else reads the agents (the Location Info capture
    // into R comes after, per value).
    chorePlayed.add((_, inst) => _holdTransient(inst));
    // A clip the game plays that the slice lacks: the run log warns once
    // (the slice's audit.json lists what the slicer knew of).
    engine.problems.onAdd = (p) {
      if (ProblemSet.isMissingClip(p)) log.add(time, 'warning', {'what': p});
    };
    // The targeted-blocking gate's parent is the agent's live attachment.
    engine.locationOf = (agent) => slice.agent(agent) == null
        ? null
        : LocationInfo.parse(
            agentSet(agent).get(keyOf('Scene: Location Info'))?.value,
          );
    // ... and its identity test reads the nodes' live local transforms.
    engine.nodeLocalOf = (agent) =>
        slice.agent(agent) == null ? null : world.local(agent);
  }

  final SliceIndex slice;
  final ChoreEngine engine;
  final SceneView scene;

  /// A replica: the UI isolate's read-only copy of a sim
  /// runtime's properties ([applyPropDelta]), agent states and placement.
  /// Its log forwards adds to the sim ([EventLog.forward]); reads that make a
  /// view or an agent set here are reported to [onTouch], so the sim makes
  /// them too (the reads' side effects in one isolate).
  Runtime.replica(SliceIndex slice, {AgentNodes? nodes, EventLog? eventLog})
    : this(slice, nodes: nodes ?? MapAgentNodes(), eventLog: eventLog);

  /// A read made a property view (`view`) or layered an agent's sets
  /// (`set`) that the sim doesn't have: the sim repeats it.
  void Function(String kind, String agent, SliceAgent? entry)? onTouch;
  bool _viewing = false;

  /// Applies the sim store's changes; the agent sets it sent are layered
  /// already (the sim did it).
  void applyPropDelta(PropDelta d) {
    props.onReplicated ??= (s) {
      final key = s.storeKey;
      if (key != null && key.startsWith('agent:')) {
        _layered.add(key.substring(6));
      }
    };
    props.applyDelta(d);
  }

  final scheduler = Scheduler();
  final EventLog log;
  late final IdleManager idle;
  late final camera = CameraDirector(this);

  /// Agent placement: Mover anchors, attachments, joint chains (the binding
  /// renders it; look-at reads it).
  final AgentNodes? _nodes;
  late final world = AgentWorld(slice, nodes: _nodes);
  final _views = <String, PropertyView>{};

  /// Every property set: the agents', the `.prop` resources', runtime ones.
  late final props = PropertyStore(loadRecord: slice.propRecord);
  final _handles = <ChoreHandle>[];

  /// Runtime time in seconds.
  double time = 0;

  /// Landb ids of the voice lines playing now.
  final activeLines = <int>{};

  /// The footsteps the game's Footsteps2 monitors fired this frame, for the
  /// sound system to play after the tick. The game
  /// clears it at the start of each frame.
  final footsteps = <FootstepSound>[];

  /// The sound events Lua played by name this frame (SoundPlayEventByName),
  /// for the sound system to play after the tick. Cleared with
  /// [footsteps].
  final luaSounds = <LuaSound>[];

  /// The latest agent states.
  Map<String, AgentState> states = const {};

  /// The agents whose properties the runtime holds (written by chores or the
  /// driver).
  Iterable<String> get propertyAgents => _views.values.map((v) => v.agent);

  /// [propertyAgents] as a list that only grows (views are never dropped):
  /// the world's attachment scan reads only the entries added since it last
  /// went through them (perf).
  final List<String> propertyAgentList = [];

  /// The property-set key of [agent]: its name, qualified by its scene when
  /// the slice tags one (`<agent>:<scene>` as the exe's "Runtime
  /// Properties"; see formats/telltale/engine-api/properties.md, "Property
  /// sets"); [entry] when the caller holds
  /// the agent, else the live scene's entry decides (SliceIndex.liveAgent).
  /// Single-scene slices keep plain names.
  String _qualified(String agent, SliceAgent? entry) {
    final a = entry ?? slice.agent(agent);
    final name = a?.name ?? agent;
    final scene = a?.scene;
    return scene == null ? name : '$name:${lowerName(scene)}';
  }

  /// [agent]'s properties (case-insensitive name); [entry] names the very
  /// agent (two live agents can share a name).
  PropertyView properties(String agent, {SliceAgent? entry}) {
    final a = entry ?? slice.agent(agent);
    if (a != null) {
      if (_viewOf[a] case final v?) return v;
    } else if (_viewByName[lowerName(agent)] case final v?) {
      return v;
    }
    final key = lowerName(_qualified(agent, a));
    var view = _views[key];
    if (view == null) {
      // Made outside a closure: one capturing a local gives every call a
      // context, cache hits included (perf).
      view = _views[key] = _newView(a?.name ?? agent, a);
      propertyAgentList.add(view.agent);
      (_setAgents[view.set] ??= []).add(view.agent);
      onTouch?.call('view', agent, entry);
    }
    if (a != null) {
      _viewOf[a] = view;
    } else {
      _viewByName[lowerName(agent)] = view;
    }
    return view;
  }

  PropertyView _newView(String name, SliceAgent? a) {
    final outer = _viewing;
    _viewing = true;
    try {
      return PropertyView(
        name,
        agentSet(name, entry: a),
        _onProperty,
        transient: agentTransientSet(name, entry: a),
      );
    } finally {
      _viewing = outer;
    }
  }

  // Views are never dropped: found once per entry or plain name (perf).
  final _viewOf = ByEntry<PropertyView>();
  final _viewByName = <String, PropertyView>{};

  final _layered = <String>{};

  /// [agent]'s props X (Agent +0x58; see formats/telltale/engine-api/
  /// properties.md, "The agent chain"): no keys of its
  /// own — writes (Lua, chores, rules) go to its write target, the runtime
  /// set R. Reads go X → E (transient) → R (runtime, survives LoadScript) →
  /// S (the scene file's AgentInfo keys) → the class `.prop` files.
  PropSet agentSet(String agent, {SliceAgent? entry}) {
    // By name, where the slice says names resolve the same until its
    // agentEpoch moves (the player's replica): one lookup by the caller's
    // string (perf: the binding and look ask per agent per frame).
    if (entry == null && slice.namesCacheable) {
      if (_xEpoch != slice.agentEpoch) {
        _xByExact.clear();
        _xEpoch = slice.agentEpoch;
      }
      return _xByExact[agent] ??= _agentSet(agent, null);
    }
    return _agentSet(agent, entry);
  }

  final _xByExact = <String, PropSet>{};
  int _xEpoch = -1;

  /// [agentSet] of [agent] when a read or a view has made it, else null.
  /// Makes no set and no view.
  PropSet? madeAgentSet(String agent) {
    final a = slice.agent(agent);
    return a != null ? _xOf[a] : _xByName[lowerName(agent)];
  }

  PropSet _agentSet(String agent, SliceAgent? entry) {
    final a = entry ?? slice.agent(agent);
    // Sets are never dropped, so an agent's is found once (perf, episode:
    // no key strings per frame).
    if (a != null) {
      if (_xOf[a] case final x?) return x;
    } else if (_xByName[lowerName(agent)] case final x?) {
      return x;
    }
    final key = _qualified(agent, a);
    final x = props.agent(key);
    if (_layered.add(lowerName(key))) {
      if (!_viewing) onTouch?.call('set', agent, entry);
      final r = agentRuntimeSet(agent, entry: a);
      final sceneProps = agentSceneSet(agent, entry: a);
      final fresh = sceneProps.ownKeys.isEmpty && sceneProps.parents.isEmpty;
      if (a != null) fillAgentSet(sceneProps, a.json);
      r.addParent(sceneProps);
      // Keys as the manifest fills them: a snapshot names the entry instead
      // of writing them (until a key changes).
      if (a != null && fresh) sceneProps.snapKeysFrom = a;
      x
        ..addParent(agentTransientSet(agent, entry: a)..addParent(r))
        ..writeTarget = r;
    }
    if (a != null) {
      _xOf[a] = x;
    } else {
      _xByName[lowerName(agent)] = x;
    }
    return x;
  }

  final _xOf = ByEntry<PropSet>();
  final _xByName = <String, PropSet>{};
  final _eOf = ByEntry<PropSet>();
  final _eByName = <String, PropSet>{};

  /// [agent]'s runtime properties R (`AgentGetRuntimeProperties`, +0xac,
  /// `"<agent>:<scene>" Runtime Properties`).
  PropSet agentRuntimeSet(String agent, {SliceAgent? entry}) {
    final a = entry ?? slice.agent(agent);
    if (a == null) return props.named('agent-runtime:${_qualified(agent, a)}');
    return _rOf[a] ??= props.named('agent-runtime:${_qualified(agent, a)}');
  }

  /// [agent]'s scene props S (`AgentGetSceneProperties`, AgentInfo +0x40).
  PropSet agentSceneSet(String agent, {SliceAgent? entry}) {
    final a = entry ?? slice.agent(agent);
    if (a == null) return props.named('agent-scene:${_qualified(agent, a)}');
    return _sOf[a] ??= props.named('agent-scene:${_qualified(agent, a)}');
  }

  /// [agentRuntimeSet] and [agentSceneSet] by entry, which a snapshot's read
  /// empties.
  final _rOf = ByEntry<PropSet>(), _sOf = ByEntry<PropSet>();

  /// [agent]'s transient props E (`AgentGetTransientProperties`, +0x5c).
  PropSet agentTransientSet(String agent, {SliceAgent? entry}) {
    final a = entry ?? slice.agent(agent);
    if (a != null) {
      return _eOf[a] ??= props.named('agent-transient:${_qualified(agent, a)}');
    }
    return _eByName[lowerName(agent)] ??= props.named(
      'agent-transient:${_qualified(agent, null)}',
    );
  }

  /// [s] from a manifest agent entry: its typed `localKeys` and direct
  /// `parents` (newer slices), else its `keys` (types inferred) and
  /// `props`.
  void fillAgentSet(PropSet s, Map<String, Object?> json) {
    for (final (k, v) in manifestAgentKeys(json)) {
      s.put(k, v);
    }
    final parents = (json['parents'] ?? json['props']) as List? ?? const [];
    for (final f in parents.cast<String>()) {
      final p = props.resource(f);
      if (p != null) s.addParent(p);
    }
  }

  /// Called after every chore play with the file, its instance and its
  /// controller (`Chore::Play`'s resource hookups, e.g. subtitles).
  final chorePlayed = <void Function(String file, ChoreInst inst)>[];

  /// [start] false: `Chore::Play` alone, its controller never played (the
  /// WalkAnimator's forward chore, which its Update pauses when the agent
  /// moves). [scene]: an agent's own chore, applied to that scene's agents
  /// only (ChoreInst.scene).
  ChoreHandle playChore(
    String file, {
    int priority = 100,
    bool loop = false,
    double timeScale = 1,
    Map<String, String> remap = const {},
    bool start = true,
    String? scene,
  }) {
    final c =
        engine.play(
            file,
            priority: priority,
            remap: remap,
            start: start,
            scene: scene,
          )
          ..looping = loop
          ..timeScale = timeScale;
    final inst = engine.playing.last;
    for (final f in [...chorePlayed]) {
      f(file, inst);
    }
    final h = ChoreHandle(file, c, loop: loop, scheduler: scheduler);
    _handles.add(h);
    log.add(time, 'chore_start', {
      'file': file,
      'priority': priority,
      'cut': ?engine.lastCut,
    });
    c.onStopped.add(
      snapFn(choreEnded(h, file), 'rt.choreEnded', [this, h, file]),
    );
    return h;
  }

  // alloc-cold: once per idle resumed at a cut.
  /// [h]'s chore played on from its time after a `ControllerStop` (its
  /// stop let the handle go): stepped again, and logged as a start, as
  /// Minecraft2.exe's event log shows a resumed controller.
  void resumeChore(ChoreHandle h) {
    h.controller.play();
    if (!_handles.contains(h)) _handles.add(h);
    log.add(time, 'chore_start', {
      'file': h.file,
      'priority': h.controller.priority,
    });
  }

  /// A played chore's stop callback: its handle goes, and the log says so.
  void Function() choreEnded(ChoreHandle h, String file) => () {
    _handles.remove(h);
    log.add(time, 'chore_end', {'file': file});
  };

  /// A base clip's stop callback: its handle goes.
  void Function() handleGone(ChoreHandle h) =>
      () => _handles.remove(h);

  /// `Project Generates Procedural Look At Targets` (project_auto_acting.prop,
  /// set by Project.lua; the prop isn't in the slice, so it is on here, as is
  /// `Animated Lookats Active`).
  bool generateLookAtTargets = true;

  /// Each look-at's latest solution, by agent and Compute Stage.
  Map<String, Map<int, LookAtSolution>> get debugLookAt =>
      engine.lookAtSolutions;

  /// Scene open's look-at setup: the targets for
  /// every agent with `Eye Look-At Properties`, then the solver's input from
  /// the world model. Before the base layers, whose chores key the targets.
  void startLookAt() {
    if (generateLookAtTargets) createLookAtTargets(slice);
    solveLookAtsFromWorld(() => camera.current?.agent);
  }

  /// The look-at solver's input from [world] as the previous frame left it;
  /// a `Target Agent` of "cam" aims at [camera]'s agent, the bottom scene's
  /// camera (see formats/telltale/chore-mixing.md, "Settings"). The
  /// game session's targets come from S1's own GenerateLookAtTargets.
  void solveLookAtsFromWorld(String? Function() camera) {
    engine.lookAtInput = (agent, spec) =>
        lookAtDirection(world, agent, spec, camera: camera());
  }

  /// Characters' base layers: each character's `Walk Animation - Idle` / `Idle
  /// Face` chore loops under everything at [baseLayerPriority], its `Eyes`
  /// chore at [eyesPriority]. An AnimOrChore holding an animation plays its
  /// clip on the owner instead ([baseLayerAnimPriority]).
  static const baseLayerPriority = -1000;

  /// An animation-valued base layer's priority: the one its controller gets
  /// before the anim/chore branch, which `Chore::Play` would overwrite —
  /// Idle −1000, Idle Face −1001 whatever the mode, Eyes −1000 unless
  /// `WalkAnimatorUsePrioritiesVer2` is set, which the game session passes
  /// as −548 (see formats/telltale/chore.md, "Animations owned by props").
  static int baseLayerAnimPriority(String key) =>
      key == 'Walk Animation - Idle Face' ? -1001 : -1000;

  /// The WalkAnimator plays the eyes chore at −598: above the
  /// idle and face layers, so their masks don't reach its look-ats.
  static const eyesPriority = -598;
  static const baseLayerKeys = [
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
    'Walk Animation - Eyes',
  ];

  /// The chore file an AnimOrChore value names (null when empty or an
  /// animation).
  static String? baseLayerChore(Object? animOrChore) => switch (animOrChore) {
    {'mhChore': {'file': final String f}} when f.isNotEmpty => f,
    _ => null,
  };

  /// The file a base layer plays for an AnimOrChore: its animation, which
  /// the key callbacks try first (the anim handle at +0),
  /// else its chore; null when empty.
  static String? baseLayerFile(Object? animOrChore) =>
      baseLayerAnim(animOrChore) ?? baseLayerChore(animOrChore);

  /// The animation an AnimOrChore value names (null when empty or a chore).
  static String? baseLayerAnim(Object? animOrChore) => switch (animOrChore) {
    {'mhAnim': {'file': final String f}} when f.isNotEmpty => f,
    _ => null,
  };

  /// The WalkAnimator's chore remap (this+0xc0; the `Idle Agent Remap`
  /// callback): the agent's `Idle Agent Remap` pairs, then `default` →
  /// [agent] written last (it wins). Every WalkAnimator chore plays with it;
  /// chore agent names match it case-sensitively (see
  /// formats/telltale/chore.md, "Animations owned by props").
  static Map<String, String> walkAnimatorRemap(
    String agent,
    Object? idleAgentRemap,
  ) {
    final out = <String, String>{};
    final pairs = switch (idleAgentRemap) {
      {r'$map': final List l} => l,
      final Map m => [
        for (final e in m.entries) [e.key, e.value],
      ],
      _ => const [],
    };
    for (final p in pairs) {
      if (p case [final String from, final String to]) out[from] = to;
    }
    out['default'] = agent;
    return out;
  }

  /// The D1 driver's frame: controllers and idles, the driver's tasks, then
  /// the chores, their property output and the world.
  Future<void> tick(double dt) async {
    time += dt;
    _stepHandles(dt);
    idle.step(dt);
    engine.advance(dt);
    scheduler.tick(time);
    // Let resumed tasks run (and chain) before the frame is evaluated.
    await Future<void>(() {});
    updateChores();
    applyChoreProperties();
    updateWorld(dt: dt);
  }

  void _stepHandles(double dt) {
    // Over a kept copy (a step may add or drop a handle; perf: a list a
    // frame).
    final pass = _handlesPass..clear();
    for (var i = 0; i < _handles.length; i++) {
      pass.add(_handles[i]);
    }
    for (var i = 0; i < pass.length; i++) {
      pass[i].step(dt);
    }
    pass.clear();
  }

  final _handlesPass = KeptList<ChoreHandle>();

  /// Frame step 2 (`PlaybackController::UpdateAll`): the controllers
  /// advance; end callbacks fire.
  void advanceControllers(double dt) {
    time += dt;
    _stepHandles(dt);
    engine.advance(dt);
  }

  /// Frame step 15 (`ChoreInst::UpdateAll`): every chore evaluates.
  void updateChores() => states = engine.evaluate();

  /// Agents of chores removed since this frame's [updateChoreValues] (a
  /// kill from a key callback at flush #5, a camera-change callback): their
  /// controllers left the Movers' mixers with the removal, so the Movers of
  /// step 10 get nothing from them (they mix only live controllers); the
  /// values computed at step 9 still held their mover parts (see
  /// formats/telltale/engine-api/properties.md, "A chore removed after the
  /// values gives the Movers nothing").
  final _goneSinceValues = <String>{};

  /// A root chore's removal (natural end, Kill, fade-out end): the hook
  /// AddAnimation puts on the controller's +0x90 list once per chore agent
  /// removes the agent's transient keys from E that no playing chore still
  /// registers, then and there; their callbacks run at the next flush (see
  /// formats/telltale/engine-api/properties.md, "The key leaves E when the
  /// controller goes"). So a chore that ends naturally (frame step 2)
  /// lets its keys go before the frame's flush #1, and the targeted-blocking
  /// gate and the movers of step 15–17 see the agent re-parented already.
  void _releaseTransient(ChoreInst inst) {
    Map<String, Set<String>>? gone;
    void collect(ChoreInst i) {
      for (final ai in i.agents) {
        _goneSinceValues.add(ai.sceneAgent);
        final keys = engine.transientKeysOf(ai);
        if (keys.isNotEmpty) {
          ((gone ??= {})[ai.sceneAgent] ??= {}).addAll(keys);
        }
        for (final rb in ai.bindings) {
          if (rb.nested case final n?) collect(n);
        }
      }
    }

    collect(inst);
    final g = gone;
    if (g == null) return;
    void keep(ChoreInst i) {
      for (final ai in i.agents) {
        final left = g[ai.sceneAgent];
        if (left != null) {
          left.removeAll(engine.transientKeysOf(ai));
          if (left.isEmpty) g.remove(ai.sceneAgent);
        }
        for (final rb in ai.bindings) {
          if (rb.nested case final n?) keep(n);
        }
      }
    }

    for (final r in engine.playing) {
      if (g.isEmpty) return;
      keep(r);
    }
    g.forEach((agent, keys) {
      final a = slice.agent(agent);
      final view = a != null ? _viewOf[a] : _viewByName[lowerName(agent)];
      view?.releaseHeld(keys);
    });
  }

  List<String> _applyKeys = List<String>.filled(0, '');
  List<AgentState?> _applyValues = List<AgentState?>.filled(0, null);
  Int64List _applyRanks = Int64List(0);

  /// [applyChoreProperties]' last order: the agents in the states' order,
  /// their ranks, and the permutation that sorts them.
  List<String> _orderKeys = const [];
  Int64List _orderRanks = Int64List(0);
  Int32List _orderPerm = Int32List(0);

  /// What the world's Location Info scan depends on besides its own
  /// attachments: writes of the key anywhere, parent-list changes, and
  /// (through [liveVersion]) which agent a name resolves to and whether an
  /// attachment target exists. Null: no live-agent version, scan in full.
  Object? _scanStamp() {
    final live = liveVersion?.call();
    if (live == null) return null;
    props.keyClock(_locationKey);
    // The structure changes that can move other sets' values; one on a set
    // nothing inherits from rescans that set's agents (_locationWritten).
    // The last stamp again while it holds (perf: a record a call).
    final struct = props.sharedStructClock;
    final had = _lastStamp;
    if (had != null && had.$1 == struct && had.$2 == live) return had;
    return _lastStamp = (struct, live);
  }

  (int, int)? _lastStamp;

  /// The agents whose view's set saw a Location Info write (in it or a set
  /// it inherits from), or whose set's parents or keys changed wholesale
  /// while nothing inherited from it, since the last call.
  Iterable<String> _locationWritten() {
    final written = props.takeWritten(_locationKey);
    final leaves = props.takeStructLeaves();
    if (written.isEmpty && leaves.isEmpty) return const [];
    // alloc: a frame in which a Location Info was written
    return [
      for (final s in written) ...?_setAgents[s],
      for (final s in leaves) ...?_setAgents[s],
    ];
  }

  // The world's reads and scan callbacks as tear-offs made once (perf: three
  // closures a call of the world's update, two calls a frame).
  late final PropertyRead _propertyRead = _propertyOf;
  late final Object? Function() _scanStampFn = _scanStamp;
  late final Iterable<String> Function() _locationWrittenFn = _locationWritten;

  Object? _propertyOf(String agent, String key) => properties(agent)[key];

  /// The agents whose property views read each set.
  final _setAgents = Map<PropSet, List<String>>.identity();

  /// The agents whose property views read [set], or null for none.
  List<String>? agentsOfSet(PropSet set) => _setAgents[set];

  late final int _locationKey = () {
    final k = keyOf('Scene: Location Info');
    props.watchKey(k);
    return k;
  }();

  /// The live agents' version (agents created or destroyed: the game
  /// session's scenes); null when the runtime has no live agents of its own.
  int Function()? liveVersion;

  void _onProperty(String agent, String key, Object? value) {
    camera.onProperty(agent, key, value);
    if (key == 'Runtime: Visible') {
      log.add(time, 'visible', {'agent': agent, 'value': value});
    }
  }

  /// `ChoreAgent::Attachment` → the agent's `Scene: Location Info`, whose
  /// handler re-parents its node (the binding applies it).
  void _onAttachment(AttachmentEvent e) {
    properties(e.agent)['Scene: Location Info'] = e.info.toJson();
    log.add(time, 'attach', {
      'agent': e.agent,
      'to': e.info.agent,
      'node': e.info.node,
    });
  }

  void _onChoreEvent(ChoreEvent e) {
    final start = e is ResourceStarted;
    switch (e.kind) {
      case ResourceKind.languageRes:
        final line = slice.line(e.nameCrc);
        if (line != null) {
          start ? activeLines.add(line.id) : activeLines.remove(line.id);
        }
        log.add(time, start ? 'line_start' : 'line_end', {
          'id': line?.id,
          'agent': e.agent,
          if (start) 'speaker': line?.speaker,
          if (start) 'text': line == null ? null : stripMarkup(line.text),
        });
      case ResourceKind.soundEvent || ResourceKind.soundSnapshot:
        log.add(time, 'sound', {
          'event': slice.eventPath(e.nameCrc) ?? e.nameCrc,
          'state': start ? 'start' : 'stop',
          'agent': e.agent,
        });
      default:
    }
  }
}
