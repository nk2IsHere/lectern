import 'dart:async';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import '../props/property_store.dart';
import '../props/property_view.dart';
import '../world/camera_director.dart';
import '../world/lookat_targets.dart';
import '../world/world.dart';
import 'chore_handle.dart';
import 'event_log.dart';
import 'idle_slots.dart';
import 'scheduler.dart';

/// The scene's agents (`SceneOpen`/`SceneGetAgents`/`AgentFind`).
class SceneView {
  SceneView(this._slice);
  final SliceIndex _slice;

  /// Hidden scenes don't render (`SceneHide`).
  bool hidden = false;

  /// Case-insensitive.
  SliceAgent? agent(String name) => _slice.agent(name);
  Iterable<SliceAgent> get agents => _slice.agents;

  /// The scene agent (`<scene>.scene`): the main scene's.
  String? get sceneAgent {
    final main = _slice.sceneName;
    if (main != null && _slice.agent(main) != null) {
      return _slice.agent(main)!.name;
    }
    for (final a in _slice.agents) {
      if (a.kind == 'scene') return a.name;
    }
    return null;
  }
}

/// One frame loop over the chore engine (spec "Data flow per frame"):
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
    // into R comes after, per value, 0x960157 then 0x960164).
    chorePlayed.add((_, inst) => _holdTransient(inst));
    // A clip the game plays that the slice lacks: the run log warns once
    // (the slice's audit.json lists what the slicer knew of).
    engine.problems.onAdd = (p) {
      if (ProblemSet.isMissingClip(p)) log.add(time, 'warning', {'what': p});
    };
    // The targeted-blocking gate's parent (0x9e4e90) is the agent's live
    // attachment.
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

  /// A replica (perf plan C2): the UI isolate's read-only copy of a sim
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

  /// The footsteps the game's Footsteps2 monitors fired this frame
  /// (0x804940), for the sound system to play after the tick. The game
  /// clears it at the start of each frame.
  final footsteps = <FootstepSound>[];

  /// The sound events Lua played by name this frame (SoundPlayEventByName,
  /// 0x774540), for the sound system to play after the tick. Cleared with
  /// [footsteps].
  final luaSounds = <LuaSound>[];

  /// The latest agent states.
  Map<String, AgentState> states = const {};

  /// The agents whose properties the runtime holds (written by chores or the
  /// driver).
  Iterable<String> get propertyAgents => _views.values.map((v) => v.agent);

  /// [propertyAgents] as a list that only grows (views are never dropped):
  /// the world's attachment scan reads only the entries added since it last
  /// went through them (perf4).
  final List<String> propertyAgentList = [];

  /// The property-set key of [agent]: its name, qualified by its scene when
  /// the slice tags one (`<agent>:<scene>` as the exe's "Runtime
  /// Properties" [EXE 0x4985e0, 0x55d910]); [entry] when the caller holds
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
    final name = a?.name ?? agent;
    var made = false;
    final view = _views.putIfAbsent(lowerName(_qualified(agent, a)), () {
      made = true;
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
    });
    if (made) {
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

  // Views are never dropped: found once per entry or plain name (perf).
  final _viewOf = Map<SliceAgent, PropertyView>.identity();
  final _viewByName = <String, PropertyView>{};

  final _layered = <String>{};

  /// [agent]'s props X (Agent +0x58; REPORT-api-rest A): no keys of its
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

  final _xOf = Map<SliceAgent, PropSet>.identity();
  final _xByName = <String, PropSet>{};
  final _eOf = Map<SliceAgent, PropSet>.identity();
  final _eByName = <String, PropSet>{};

  /// [agent]'s runtime properties R (`AgentGetRuntimeProperties`, +0xac,
  /// `"<agent>:<scene>" Runtime Properties`).
  PropSet agentRuntimeSet(String agent, {SliceAgent? entry}) =>
      props.named('agent-runtime:${_qualified(agent, entry)}');

  /// [agent]'s scene props S (`AgentGetSceneProperties`, AgentInfo +0x40).
  PropSet agentSceneSet(String agent, {SliceAgent? entry}) =>
      props.named('agent-scene:${_qualified(agent, entry)}');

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
  /// `parents` (slices from plan 4d-1), else its `keys` (types inferred) and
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
  /// moves).
  ChoreHandle playChore(
    String file, {
    int priority = 100,
    bool loop = false,
    double timeScale = 1,
    Map<String, String> remap = const {},
    bool start = true,
  }) {
    final c = engine.play(file, priority: priority, remap: remap, start: start)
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

  /// Scene open's look-at setup (REPORT-lookat §1.1, §2.4): the targets for
  /// every agent with `Eye Look-At Properties`, then the solver's input from
  /// the world model. Before the base layers, whose chores key the targets.
  void startLookAt() {
    if (generateLookAtTargets) createLookAtTargets(slice);
    solveLookAtsFromWorld(() => camera.current?.agent);
  }

  /// The look-at solver's input (REPORT-lookat §2.4) from [world] as the
  /// previous frame left it; a `Target Agent` of "cam" aims at [camera]'s
  /// agent (0x826e4c: the bottom scene's camera, 0x4949e0/0x499cf0). The
  /// game session's targets come from S1's own GenerateLookAtTargets.
  void solveLookAtsFromWorld(String? Function() camera) {
    engine.lookAtInput = (agent, spec) =>
        lookAtDirection(world, agent, spec, camera: camera());
  }

  /// Characters' base layers (spec "Idle slots and characters' base layers",
  /// ruling S3): each character's `Walk Animation - Idle` / `Idle Face`
  /// chore loops under everything at [baseLayerPriority], its `Eyes` chore
  /// at [eyesPriority]. An AnimOrChore holding an animation plays its clip
  /// on the owner instead ([baseLayerAnimPriority]).
  static const baseLayerPriority = -1000;

  /// An animation-valued base layer's priority: the one its controller gets
  /// before the anim/chore branch, which `Chore::Play` would overwrite —
  /// Idle −1000 [0xc2d424] (0x6dd4ea), Idle Face −1001 [0xc2d428]
  /// (0x6dd969, whatever the mode), Eyes −1000 unless [0xdd5a84] bit 1
  /// (0x6de2b3–0x6de2c7; set by `WalkAnimatorUsePrioritiesVer2`, which the
  /// game session passes as −548).
  static int baseLayerAnimPriority(String key) =>
      key == 'Walk Animation - Idle Face' ? -1001 : -1000;

  /// The WalkAnimator plays the eyes chore at −598 (0x6de4ec): above the
  /// idle and face layers, so their masks don't reach its look-ats.
  static const eyesPriority = -598;
  static const baseLayerKeys = [
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
    'Walk Animation - Eyes',
  ];

  void startBaseLayers() {
    for (final a in slice.agents) {
      startBaseLayersFor(a);
    }
  }

  /// [a]'s base layers (a character only): the chores started. [priorities]
  /// overrides the priority per key (the game session's, after
  /// `WalkAnimatorUsePrioritiesVer2`); [started] sees each one.
  List<ChoreHandle> startBaseLayersFor(
    SliceAgent a, {
    Map<String, int> priorities = const {},
    void Function(String key, ChoreHandle h)? started,
  }) {
    final startedHandles = <ChoreHandle>[];
    if (a.kind != 'character') return startedHandles;
    for (final k in baseLayerKeys) {
      final h = startBaseLayer(
        a.name,
        k,
        slice.agentValueOf(a, k),
        priority: priorities[k],
        remap: walkAnimatorRemap(
          a.name,
          slice.agentValueOf(a, 'Idle Agent Remap'),
        ),
      );
      if (h == null) continue;
      startedHandles.add(h);
      started?.call(k, h);
    }
    return startedHandles;
  }

  /// The chore file an AnimOrChore value names (null when empty or an
  /// animation).
  static String? baseLayerChore(Object? animOrChore) => switch (animOrChore) {
    {'mhChore': {'file': final String f}} when f.isNotEmpty => f,
    _ => null,
  };

  /// The file a base layer plays for an AnimOrChore: its animation, which
  /// the key callbacks try first (Idle 0x6dd5e6, the anim handle at +0),
  /// else its chore; null when empty.
  static String? baseLayerFile(Object? animOrChore) =>
      baseLayerAnim(animOrChore) ?? baseLayerChore(animOrChore);

  /// The animation an AnimOrChore value names (null when empty or a chore).
  static String? baseLayerAnim(Object? animOrChore) => switch (animOrChore) {
    {'mhAnim': {'file': final String f}} when f.isNotEmpty => f,
    _ => null,
  };

  /// The WalkAnimator's chore remap (this+0xc0; the `Idle Agent Remap`
  /// callback 0x6dcde0): the agent's `Idle Agent Remap` pairs, then
  /// `default` → [agent] written last (it wins). Every WalkAnimator chore
  /// plays with it (Idle 0x6dd737, Idle Face 0x6ddb70, Eyes 0x6de507);
  /// chore agent names match it case-sensitively (0x7dd6ac).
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

  /// One WalkAnimator base layer of [agent] for [key] (`Walk Animation -
  /// Idle`, `- Idle Face` or `- Eyes`) from its AnimOrChore [value]: its
  /// animation's clip looping on [agent] ([startBaseClip]), else the chore
  /// looping at the key's priority with the WalkAnimator's [remap]
  /// ([walkAnimatorRemap]; default `default` → [agent] only), or null.
  /// [priority] overrides the key's (both kinds).
  ChoreHandle? startBaseLayer(
    String agent,
    String key,
    Object? value, {
    int? priority,
    Map<String, String>? remap,
  }) {
    switch (value) {
      case {'mhAnim': {'file': final String f}} when f.isNotEmpty:
        return startBaseClip(
          agent,
          key,
          f,
          priority: priority ?? baseLayerAnimPriority(key),
        );
      case {'mhChore': {'file': final String f}} when f.isNotEmpty:
        if (slice.chore(f) == null) {
          log.add(time, 'warning', {
            'what': '$agent: $key $f not in the slice',
          });
          return null;
        }
        final h = playChore(
          f,
          priority:
              priority ??
              (key == 'Walk Animation - Eyes'
                  ? eyesPriority
                  : baseLayerPriority),
          loop: true,
          remap: remap ?? {'default': agent},
        );
        if (engine.playing.last.agents.isEmpty) {
          log.add(time, 'warning', {'what': '$agent: $key $f drives no agent'});
        }
        return h;
    }
    return null;
  }

  /// An animation-valued base layer (Idle 0x6dd5e6–0x6dd6a3, Idle Face
  /// 0x6dd9fa–0x6ddabd, Eyes 0x6de3aa–0x6de46e): a fresh controller,
  /// looping (flags 0x40) with the clip's length, at [priority], added to
  /// [agent]'s own AnimationManager (0x61f790 on agent+0x50, then 0x95fae0
  /// with flags −1: linked with the Mover; no remap) and played (0x5fc2d0).
  /// The engine advances it. Null, with a warning, when the slice has no
  /// clip of [anm] for [agent].
  ChoreHandle? startBaseClip(
    String agent,
    String key,
    String anm, {
    required int priority,
  }) {
    final clip = engine.clipFor(agent, anm);
    if (clip == null) {
      log.add(time, 'warning', {'what': '$agent: $key $anm not in the slice'});
      return null;
    }
    final c = Controller(length: clip.length, priority: priority, looping: true)
      ..play();
    engine.playClip(agent, anm, c, mover: true, owned: true);
    final h = ChoreHandle(anm, c, loop: true, scheduler: scheduler);
    _handles.add(h);
    c.onStopped.add(snapFn(handleGone(h), 'rt.handleGone', [this, h]));
    return h;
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
    for (final h in [..._handles]) {
      h.step(dt);
    }
  }

  /// Frame step 2 (`PlaybackController::UpdateAll`): the controllers
  /// advance; end callbacks fire.
  void advanceControllers(double dt) {
    time += dt;
    _stepHandles(dt);
    engine.advance(dt);
  }

  /// Frame step 15 (`ChoreInst::UpdateAll`): every chore evaluates.
  void updateChores() => states = engine.evaluate();

  /// The game's step 15: every chore's property and Mover values, the
  /// poses still last frame's ([ChoreEngine.evaluateValues]); [updatePoses]
  /// mixes the poses later in the frame.
  void updateChoreValues() {
    _goneSinceValues.clear();
    states = engine.evaluateValues();
  }

  /// Agents of chores removed since this frame's [updateChoreValues] (a
  /// kill from a key callback at flush #5, a camera-change callback): their
  /// controllers left the Movers' mixers with the removal, so the Movers of
  /// step 10 get nothing from them (0x7dba80 mixes only live controllers);
  /// the values computed at step 9 still held their mover parts.
  final _goneSinceValues = <String>{};

  /// The frame's poses, mixed after the Movers as the exe's lazy
  /// SkeletonInstance update does at their first use in the frame: look-ats
  /// aim from the world as it now stands.
  void updatePoses() {
    states = engine.evaluatePoses(states);
    world.recordPoses(states);
  }

  /// A root chore's removal (natural end, Kill, fade-out end): 0x95f5f0,
  /// hooked by AddAnimation on the controller's +0x90 list once per chore
  /// agent, removes the agent's transient keys from E that no playing chore
  /// still registers, then and there; their callbacks run at the next flush
  /// (RemoveKey 0x42c200). So a chore that ends naturally (frame step 2)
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

  /// A played chore's transient values (AddAnimation 0x95fae0, per found
  /// chore agent in chore order, nested chores too): each agent's keys
  /// become E's own ([PropertyView.holdAtPlay]).
  void _holdTransient(ChoreInst inst) {
    for (final ai in inst.agents) {
      final keys = engine.transientKeysOf(ai);
      if (keys.isNotEmpty) {
        final a = slice.agent(ai.sceneAgent);
        if (a != null || _viewByName.containsKey(lowerName(ai.sceneAgent))) {
          properties(ai.sceneAgent, entry: a).holdAtPlay(keys);
        }
      }
      for (final rb in ai.bindings) {
        if (rb.nested case final n?) _holdTransient(n);
      }
    }
  }

  /// Frame step 16 (AnimationManager 0x960530): the mixed property values
  /// are written into the agents' sets (equality-guarded). With [order]
  /// (the agent's creation rank) the agents go in that order, as the exe
  /// walks its AnimationManagers: one per agent, kept in a global list in
  /// creation order (ctor 0x95f1b0 appends at 0xdd596c; 0x960530 walks from
  /// 0xdd5968). The order decides which key callbacks the next flush runs
  /// first [EXE; ORACLE 2026-10-18, Ep102 NetherTransition].
  void applyChoreProperties({int Function(String agent)? order}) {
    if (order == null) {
      for (final MapEntry(:key, :value) in states.entries) {
        properties(key).applyChoreOutput(
          value.properties,
          value.transientProperties,
          engine.transientHeldOf(key),
        );
      }
      return;
    }
    // Stable: equal ranks keep the chores' order. The agents and their
    // ranks rarely change between frames, so last frame's order is kept
    // while both are the same (perf: the sort was ~2 ms a frame with ~800
    // agents).
    // The states as parallel key/value lists, refilled in place (perf4: a
    // list of MapEntry objects per frame).
    final n = states.length;
    if (_applyKeys.length < n) {
      _applyKeys = List<String>.filled(n * 2, '');
      _applyValues = List<AgentState?>.filled(n * 2, null);
    }
    final keys = _applyKeys, values = _applyValues;
    var fill = 0;
    states.forEach((k, v) {
      keys[fill] = k;
      values[fill++] = v;
    });
    var same = n == _orderKeys.length;
    var ranks = _applyRanks;
    if (ranks.length < n) ranks = _applyRanks = Int64List(n * 2);
    for (var i = 0; i < n; i++) {
      final key = keys[i];
      final r = ranks[i] = order(key);
      if (same && (_orderKeys[i] != key || _orderRanks[i] != r)) same = false;
    }
    if (!same) {
      _orderKeys = keys.sublist(0, n);
      _orderRanks = Int64List.fromList(ranks.sublist(0, n));
      _orderPerm = Int32List(n);
      for (var i = 0; i < n; i++) {
        _orderPerm[i] = i;
      }
      final sortRanks = _orderRanks;
      _orderPerm.sort((a, b) {
        final ra = sortRanks[a], rb = sortRanks[b];
        return ra != rb ? ra.compareTo(rb) : a - b;
      });
    }
    final perm = _orderPerm;
    for (var k = 0; k < perm.length; k++) {
      final i = perm[k];
      final value = values[i]!;
      properties(keys[i]).applyChoreOutput(
        value.properties,
        value.transientProperties,
        engine.transientHeldOf(keys[i]),
      );
    }
    // The frame's states aren't kept past it from here.
    if (n > 0) values.fillRange(0, n, null);
  }

  List<String> _applyKeys = List<String>.filled(0, '');
  List<AgentState?> _applyValues = List<AgentState?>.filled(0, null);
  Int64List _applyRanks = Int64List(0);

  /// [applyChoreProperties]' last order: the agents in the states' order,
  /// their ranks, and the permutation that sorts them.
  List<String> _orderKeys = const [];
  Int64List _orderRanks = Int64List(0);
  Int32List _orderPerm = Int32List(0);

  /// A snapshot of the runtime's own state (the chore engine, the store,
  /// the world, the idle manager and the camera are written by their own
  /// codecs, from the session's).
  void snapWrite(SnapWriter w) {
    if (!scheduler.idle) throw SnapError('the runtime has waiting tasks');
    w
      ..boolean(scene.hidden)
      ..f64(time)
      ..map(_views, w.str, w.ref)
      ..list(_handles, w.ref)
      ..iter(activeLines, w.int_)
      ..list(footsteps, (f) {
        w
          ..str(f.agent)
          ..str(f.scene)
          ..str(f.event)
          ..doubles(f.position)
          ..f64(f.volume);
      })
      ..list(luaSounds, (l) {
        w
          ..str(l.event)
          ..f64(l.volume)
          ..strOrNull(l.agent)
          ..value(l.position);
      })
      ..map(states, w.str, w.ref)
      ..strs(propertyAgentList)
      ..map(_viewOf, w.ref, w.ref)
      ..map(_viewByName, w.str, w.ref)
      ..strs(_layered)
      ..map(_xOf, w.ref, w.ref)
      ..map(_xByName, w.str, w.ref)
      ..map(_eOf, w.ref, w.ref)
      ..map(_eByName, w.str, w.ref)
      ..boolean(generateLookAtTargets)
      ..map(_setAgents, w.ref, w.strs);
  }

  void snapRead(SnapReader r) {
    scene.hidden = r.boolean();
    time = r.f64();
    r.mapInto(_views, r.str, r.ref<PropertyView>);
    r.listInto(_handles, r.ref<ChoreHandle>);
    r.setInto(activeLines, r.int_);
    r.listInto(
      footsteps,
      () => FootstepSound(r.str(), r.str(), r.str(), r.doubles(), r.f64()),
    );
    r.listInto(
      luaSounds,
      () => LuaSound(
        r.str(),
        r.f64(),
        agent: r.strOrNull(),
        position: r.value() as List<double>?,
      ),
    );
    states = r.map(r.str, r.ref<AgentState>);
    r.listInto(propertyAgentList, r.str);
    r.mapInto(_viewOf, r.ref<SliceAgent>, r.ref<PropertyView>);
    r.mapInto(_viewByName, r.str, r.ref<PropertyView>);
    r.setInto(_layered, r.str);
    r.mapInto(_xOf, r.ref<SliceAgent>, r.ref<PropSet>);
    r.mapInto(_xByName, r.str, r.ref<PropSet>);
    r.mapInto(_eOf, r.ref<SliceAgent>, r.ref<PropSet>);
    r.mapInto(_eByName, r.str, r.ref<PropSet>);
    generateLookAtTargets = r.boolean();
    r.mapInto(_setAgents, r.ref<PropSet>, r.strs);
    _xByExact.clear();
    _xEpoch = -1;
    _orderKeys = const [];
    _viewing = false;
  }

  /// A property view a snapshot's restore makes, reporting to this runtime.
  PropertyView snapView(String agent, PropSet set, PropSet? transient) =>
      PropertyView(agent, set, _onProperty, transient: transient);

  /// Agent placement and the camera (render side).
  /// The world after the chores: movers (their relativeNode velocities
  /// integrated over [dt]), attachments, then the camera.
  void updateWorld({double dt = 0}) {
    updateMovers(dt: dt);
    camera.update();
  }

  /// Frame step 17, `Mover::UpdateAll` (0x7dba80, called by the frame
  /// 0x655f90 at 0x656234 right after `NavCam::UpdateAll` and before the
  /// triggers, the Periodics, the dialogs, the WalkAnimators and
  /// `EnginePostUpdate`): every agent's Mover writes its node from this
  /// frame's chore values, then the attachments. So Lua later in the frame
  /// (CameraCutDetector's `AgentGetWorldPos` of the camera in
  /// `EnginePostUpdate`) reads this frame's placement.
  void updateMovers({double dt = 0}) {
    var moving = states;
    if (_goneSinceValues.isNotEmpty) {
      final bound = <String>{};
      void visit(ChoreInst i) {
        for (final ai in i.agents) {
          bound.add(ai.sceneAgent);
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      for (final r in engine.playing) {
        visit(r);
      }
      for (final a in _goneSinceValues) {
        final st = moving[a];
        if (st == null || bound.contains(a)) continue;
        if (st.mover == null &&
            st.moverAdditive == null &&
            st.relative == null &&
            st.moverTransient == null &&
            st.moverTransientAdditive == null) {
          continue;
        }
        if (identical(moving, states)) moving = {...states};
        moving[a] = AgentState(
          st.pose,
          st.properties,
          null,
          0,
          null,
          st.absolutePose,
          st.transientProperties,
        );
      }
    }
    world.update(
      moving,
      (a, k) => properties(a)[k],
      propertyAgents: propertyAgentList,
      dt: dt,
      scanStamp: _scanStamp,
      written: _locationWritten,
    );
  }

  /// The render side after [updateMovers]: `Scene: Location Info` written
  /// since (its key callback re-parents the node at the flush that follows
  /// the write, 0x4ebfa0: flush #6 for the dialogs' chores and
  /// `EnginePostUpdate`), then the camera.
  void finishWorld() {
    world.update(
      states,
      (a, k) => properties(a)[k],
      propertyAgents: propertyAgentList,
      scanStamp: _scanStamp,
      written: _locationWritten,
      movers: false,
    );
    camera.update();
  }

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
    return (props.sharedStructClock, live);
  }

  /// The agents whose view's set saw a Location Info write (in it or a set
  /// it inherits from), or whose set's parents or keys changed wholesale
  /// while nothing inherited from it, since the last call.
  Iterable<String> _locationWritten() => [
    for (final s in props.takeWritten(_locationKey)) ...?_setAgents[s],
    for (final s in props.takeStructLeaves()) ...?_setAgents[s],
  ];

  /// The agents whose property views read each set.
  final _setAgents = Map<PropSet, List<String>>.identity();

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
  /// handler re-parents its node (0x4ebfa0; the binding applies it).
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

/// One sound event Lua played by name (SoundPlayEventByName, 0x774540 →
/// 0x773d10 → 0x773b20): the FMOD [event] path, at [volume] (argument 2,
/// default 1.0 from 0xc2c674), from [agent]'s world [position] (argument 4),
/// or owned by the topmost shown scene (0x4949e0) with no position when
/// no agent is given. Argument 3 (a float, default 0) is untraced.
final class LuaSound {
  const LuaSound(this.event, this.volume, {this.agent, this.position});
  final String event;
  final double volume;
  final String? agent;
  final List<double>? position;
}

/// One footstep (Footsteps2's play, 0x8046a0): [event] (a SoundEventName's
/// 16-hex Symbol) at the foot's world [position], at [volume]
/// (`Footsteps2 - Volume`), for [agent] in [scene].
final class FootstepSound {
  const FootstepSound(
    this.agent,
    this.scene,
    this.event,
    this.position,
    this.volume,
  );
  final String agent;
  final String scene;
  final String event;
  final List<double> position;
  final double volume;
}

/// A manifest agent entry's keys as [Runtime.fillAgentSet] puts them: its
/// typed `localKeys`, else its `keys` (types inferred).
Iterable<(int, PropValue)> manifestAgentKeys(Map<String, Object?> json) sync* {
  final local = (json['localKeys'] as Map?)?.cast<String, Object?>();
  if (local != null) {
    for (final MapEntry(:key, :value) in local.entries) {
      final v = value as Map;
      yield (
        PropertyStore.parseKey(key),
        PropValue(v['type'] as String, v['value']),
      );
    }
  } else {
    final keys = (json['keys'] as Map?)?.cast<String, Object?>() ?? {};
    for (final MapEntry(:key, :value) in keys.entries) {
      yield (keyOf(key), PropValue(inferPropType(value), value));
    }
  }
}
