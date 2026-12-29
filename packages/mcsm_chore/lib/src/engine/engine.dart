import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart' show Query;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../clip/mirror.dart';
import '../clip/quat.dart';
import '../clip/skeleton_pose.dart' show SkeletonPoseControl;
import '../mix/groups.dart';
import '../mix/location_info.dart';
import '../mix/lookat.dart';
import '../mix/mixer.dart';
import '../mix/path_blocking.dart';
import '../model/model.dart';
import '../model/problems.dart';
import '../model/symbol.dart';
import '../pose/clock_system.dart' show clockUpdated;
import '../pose/pose_assets.dart';
import '../pose/pose_ops.dart';
import '../pose/pose_run_times.dart' show PoseRunKind;
import '../pose/pose_store.dart';
import '../pose/pose_view.dart';
import '../pose/pose_writer.dart';
import '../pose/poses.g.dart' show PosesTables;
import '../pose/value_ops.dart';
import '../slice/slice_index.dart';
import 'chore_inst.dart';
import 'controller.dart';
import 'engine_rules.dart';

part 'engine_blend.dart';
part 'engine_body.dart';
part 'engine_clocks.dart';
part 'engine_clips.dart';
part 'engine_evaluate.dart';
part 'engine_events.dart';
part 'engine_finish.dart';
part 'engine_gather.dart';
part 'engine_layers.dart';
part 'engine_location.dart';
part 'engine_pose_plan.dart';
part 'engine_roots.dart';
part 'engine_routing.dart';
part 'engine_slots.dart';
part 'engine_snap.dart';
part 'engine_sounds.dart';
part 'engine_types.dart';
part 'engine_values.dart';

const _kindMover = 4, _kindProperty = 5;

/// The texture-instance value kinds (0x10–0x1f): a T3Texture chore
/// resource's control values, named by the texture they drive. The agent's
/// render object mixes each kind in its own per-instance mixer (see
/// formats/telltale/visual/materials.md, "T3Texture chore resources (kinds
/// 0x10–0x1f)").
const _kindTextureFirst = 0x10, _kindTextureLast = 0x1f;

/// The texture kinds S1's chores key [LOCAL every Ep101–108 slice]:
/// 0x16 the instance's texture by name (slot +0x34) and 0x17 its
/// visibility (slot +0x38). The floats (0x11/0x12 Move U/V, 0x13/0x14
/// Scale U/V, 0x1e/0x1f Scale Origin U/V, 0x18/0x19 Shear U/V, 0x1a/0x1b
/// Shear Origin U/V, 0x15 Rotate, 0x1c/0x1d Rotate Origin U/V) have no keys
/// in S1.
const textureKindTexture = 0x16, textureKindVisible = 0x17;

/// Plays chores from a slice and evaluates every agent they drive (see
/// formats/telltale/chore.md, "Runtime basics").
class ChoreEngine {
  /// [groupFilterIncludesNonSkeleton] is the engine pref "Chore Agent Group
  /// Filter Includes Nonskeleton"; S1's `project_general.prop` sets it true,
  /// which keeps non-skeletal values under group includes.
  ChoreEngine(this.slice, {this.groupFilterIncludesNonSkeleton = true}) {
    for (final n in knownPropertyNames) {
      _names[symbolOf(n)] = n;
    }
  }

  final SliceIndex slice;
  final bool groupFilterIncludesNonSkeleton;
  final _roots = <ChoreInst>[];
  final _events = StreamController<ChoreEvent>.broadcast(sync: true);
  final _names = <String, String>{};
  final _driven = <String>{};

  /// The frame's texture-instance values ([TextureValue]) by agent, from
  /// the last [evaluateValues]: the render objects' mixers' output, which
  /// the game applies to the agents' texture instances.
  final Map<String, List<TextureValue>> textureValues =
      KeptMap<String, List<TextureValue>>();

  /// The agents this frame's values pass ([_evaluate]) found undriven: only
  /// their pose pass may keep its state as the agent's idle state.
  final _valuesUndriven = KeptSet<String>();
  final _active = <ResourceBinding, (ChoreInst, double)>{};

  /// Data problems, each reported once (missing clips, unsupported features).
  final problems = ProblemSet();

  /// The master cut the last [play] substituted, by name (null: none).
  String? lastCut;

  /// The target point in a look-at host node's local frame, from the
  /// previous frame's world (null: no solution; the axis times are kept).
  /// The runtime supplies it.
  Vector3? Function(String agent, LookAtSpec spec)? lookAtInput;

  /// The agent's live `Scene: Location Info` (the runtime props: Lua's
  /// attaches, clips' persistent tracks); null falls back to this engine's
  /// chore attachments, then the scene data.
  LocationInfo? Function(String agent)? locationOf;

  /// The agent node's live local transform (the Mover's last write, else
  /// the scene's): what the targeted-blocking gate tests for the identity.
  /// Null reads the scene data.
  JointValue? Function(String agent)? nodeLocalOf;

  /// `Rule::TestConditions` for chores' enabled rules: a resource
  /// (`Chore Resource- Enabled Rule`) or agent (`mAgentEnabledRule`) whose
  /// non-empty rule tests false isn't instanced when its chore plays. Null
  /// enables all. The game session answers with the dialog rules' test.
  RuleTest? ruleTest;

  /// `SceneGetBottomScene`'s name (`<name>.scene`) when a chore
  /// plays: `CreateAgents` moves chore agents named `*.scene` or
  /// `audio_*_interface_*` that no scene has onto that scene's own
  /// ([ChoreInst]). Null: no fallback. The game session answers.
  String? Function()? bottomScene;

  /// The last [advance] step (the look-at rate limit's dt).
  double _dt = 0;

  /// The frame's dt as walk paths damp with it: the last [advance] step, 0
  /// on a paused (dt ≤ 0) step.
  double _pathDt = 0;

  /// What walk paths (`CompressedPathBlockingValue`) read of the
  /// world: the agent's node, its Mover's rotation and focus agents. Null:
  /// agents count as unparented (no parent correction), the Mover's
  /// rotation is the one this engine's mover mixes last left (else the
  /// scene's), and no focus agent resolves.
  PathWorld? pathWorld;

  /// Per agent (lower-cased), the rotation the Mover holds after its last
  /// absolute mix as this engine's mover output implies it: slerped toward
  /// each frame's mix by its weight (see formats/telltale/chore-values.md,
  /// "The Mover").
  final _moverRotation = <String, List<double>>{};

  /// Each look-at's latest solution, by scene agent and Compute Stage (for
  /// inspection; the axis times hold the effect).
  final lookAtSolutions = <String, Map<int, LookAtSolution>>{};

  Stream<ChoreEvent> get events => _events.stream;

  final _attachments = StreamController<AttachmentEvent>.broadcast(sync: true);

  /// `ChoreAgent::Attachment`s, as each root chore plays and stops.
  Stream<AttachmentEvent> get attachments => _attachments.stream;

  /// The chores playing, oldest first.
  Iterable<ChoreInst> get playing => _roots;

  /// Changes whenever a chore starts or stops playing (what [playing]
  /// holds), so callers can cache what they derive from it.
  int get playingVersion => _playingVersion;
  int _playingVersion = 0;

  /// `ChorePlay`: [remap] holds the agent pairs. The chore that plays is the
  /// file's master cut, when it has one ([ChoreData.masterCut]). [start]
  /// false is `Chore::Play` alone, which doesn't play the controller: it
  /// stays inactive until its first activation (Play, Pause, FadeIn), which
  /// applies the attachments (the WalkAnimator's forward chore).
  Controller play(
    String chore, {
    int priority = 100,
    Map<String, String> remap = const {},
    bool start = true,
    String? scene,
  }) {
    final file = slice.chore(chore);
    if (file == null) {
      throw ArgumentError.value(chore, 'chore', 'not in the slice');
    }
    // Chore::Play runs the master cut; nested chores load by file in
    // ChoreInst and never substitute (formats/telltale/chore.md, "Master
    // cuts").
    final (d, problem) = file.masterCut;
    if (problem != null) problems.add('$chore: $problem');
    lastCut = identical(d, file) ? null : d.name;
    final c = Controller(
      length: d.length,
      endPause: d.endPause,
      priority: priority,
    );
    final inst = ChoreInst(
      d,
      controller: c,
      remap: remap,
      sceneAgent: (n) => slice.agent(n)?.name,
      bottomScene: bottomScene?.call(),
      loader: slice.chore,
      knownMissing: slice.isUnresolved,
      ruleTest: ruleTest,
      scene: scene,
      nestedMasterCuts: rules.nestedPlaysMasterCut,
      camelAudioInterfaces: rules.camelAudioInterfaces,
      ruleOwner: rules.cutsTakeOwnerRules && !identical(d, file) ? file : null,
    );
    problems.addAll(inst.problems);
    // Every agent instance in the tree is controlled once the root plays, so
    // its attachment applies now (nested controllers mirror their parent's
    // [INF]).
    final attached = [
      for (final ai in _agentInsts(inst))
        if (ai.attach != null && live(ai.sceneAgent, inst.scene)) ai,
    ];
    if (start) {
      for (final ai in attached) {
        _locations[lowerName(ai.sceneAgent)] = ai.attach!;
        _attachments.add(AttachmentEvent(ai.sceneAgent, ai.attach!));
      }
    }
    c.onStopped.add(
      snapFn(_rootStopped(inst, attached), 'chore.rootStopped', [
        this,
        inst,
        attached,
      ]),
    );
    c.onRemoved.add(
      snapFn(_rootRemovedFn(inst), 'chore.rootRemoved', [this, inst]),
    );
    _roots.add(inst);
    if (_advancing) _passAdded.add(inst);
    _playingVersion++;
    // The tree's clocks from its play on. Every reader of its bindings,
    // the audio bridge's among them, reads the store.
    _bindRoot(inst);
    if (start) c.play();
    // Added after the play, whose activation the attachments above stand
    // for: from now on each reactivation (a `ControllerStop`'d chore
    // resumed) applies them again.
    c.onActivated.add(
      snapFn(_rootActivated(inst, attached), 'chore.rootActivated', [
        this,
        inst,
        attached,
      ]),
    );
    return c;
  }

  /// Called when a root chore leaves [playing] (its controller's removal:
  /// natural end, Kill, fade-out end — not `ControllerStop`), after it
  /// left: where AddAnimation hooks the transient-key release once per chore
  /// agent (see formats/telltale/engine-api/properties.md, "The key leaves E
  /// when the controller goes").
  final rootRemoved = <void Function(ChoreInst inst)>[];

  /// Called when a played root chore is activated again (`ControllerPlay`,
  /// `ControllerPause` or `ControllerFadeIn` of a `ControllerStop`'d chore,
  /// a hidden agent's base layer at the show), after its attachments are
  /// re-applied: the rest of the activation (the WalkAnimator's chore-moved
  /// mark).
  final rootResumed = <void Function(ChoreInst inst)>[];

  /// Advances every playing chore (loop wrap, end-pause, end → stop).
  void advance(double dt) {
    removedSincePass.clear();
    _letGo.clear();
    // UpdateAll does nothing when dt ≤ 0.
    _pathDt = dt > 0 ? dt : 0;
    if (dt <= 0) return;
    _dt = dt;
    final f = rules.floatControllerClock;
    _advancing = true;
    // Over a kept copy (a callback may play or remove a chore; perf: a
    // list per pass).
    final roots = _rootsPass..clear();
    for (var i = 0; i < _roots.length; i++) {
      roots.add(_roots[i]);
    }
    _advanceRoots(roots, dt, f);
    roots.clear();
    // Minecraft2.exe's pass walks the controller list as it grows: a chore
    // played from an end callback in this pass (a resumed ChorePlayAndWait
    // thread's ChorePlay) is appended and visited in the same pass, which
    // clears its fresh flag, so it advances from the next frame on
    // (DialogChoices.lua's timer, played as ui_dialog_mouseShow ends, runs a
    // frame ahead of a pass over the list as it was; formats/s2/chores.md
    // "The controller pass") [ORACLE2 ep201 Treasure Room, the first
    // choice's timeout].
    if (rules.controllerPassVisitsAdded) {
      for (var i = 0; i < _passAdded.length; i++) {
        _passAdded[i].controller.advance(dt, f);
      }
    }
    _advancing = false;
    _passAdded.clear();
    final layers = _layersPass..clear();
    for (var i = 0; i < clipLayers.length; i++) {
      layers.add(clipLayers[i]);
    }
    for (var i = 0; i < layers.length; i++) {
      final l = layers[i];
      if (l.owned) l.controller.advance(dt, f);
    }
    layers.clear();
  }

  final _rootsPass = KeptList<ChoreInst>();
  final _layersPass = KeptList<ClipLayer>();

  /// The exe's engine rules this engine and its session follow.
  EngineRules rules = EngineRules.gameApp;

  /// Inside [advance]'s pass over the roots, and the roots played meanwhile.
  bool _advancing = false;

  /// The roots removed since this frame's controller pass (a Lua kill, a
  /// key callback's): Minecraft2.exe's sound frame ran between the pass and
  /// them, so it started their due sounds (formats/s2/sound-frame.md,
  /// "A chore removed after the sound frame").
  final removedSincePass = <ChoreInst>[];
  final _passAdded = KeptList<ChoreInst>();

  /// Updates every chore's resources, emits voice/sound events and mixes each
  /// agent. Agents driven once stay in the result (at rest when released).
  /// The frame's intermediate joint values (perf; [JointArena]): recycled
  /// at the start of each [evaluate]. What outlives the frame is kept
  /// (copied) in [_finish], [_privateLooks] and [_withMovers].
  final _arena = JointArena()
    ..poison = Platform.environment['MCSM_ARENA_POISON'] != null;

  Map<String, AgentState> evaluate() => evaluatePoses(evaluateValues());

  /// The first half of [evaluate], at the frame's `ChoreInst::UpdateAll`
  /// (step 15): the resources update, voice/sound events go out, and each
  /// agent's property and Mover values mix. The exe mixes skeleton poses
  /// lazily, after `Mover::UpdateAll`, so look-ats solve from the frame's
  /// placed camera and targets ([evaluatePoses]; see
  /// formats/telltale/engine-api/frame.md, "Skeleton poses are mixed
  /// lazily, after the Movers"). The states carry each agent's previous
  /// pose until then.
  Map<String, AgentState> evaluateValues() {
    _evals++;
    _arena.reset();
    _mixPool.reset();
    _layersUsed = 0;
    return _inArena(() {
      _pass = _Pass.nonJoints;
      try {
        return _evaluate();
      } finally {
        _pass = _Pass.all;
        _valueOps = null;
        _valuePending.clear();
      }
    });
  }

  /// The second half of [evaluate]: every agent of [values]' pose mixes
  /// (look-ats solved now, from the world as it stands), and the states
  /// come back with their poses. [values] is what [evaluateValues]
  /// returned this frame.
  Map<String, AgentState> evaluatePoses(Map<String, AgentState> values) =>
      _inArena(() {
        _pass = _Pass.joints;
        try {
          return _evaluatePoses(values);
        } finally {
          _pass = _Pass.all;
        }
      });

  /// The render step's second mix ([mixesFirst]): each skeleton the poses
  /// pass held that [inView] now takes mixes over this frame's layers, its
  /// state replaced in [states] (what [evaluatePoses] returned) and its
  /// name listed in [heldMixed]. Minecraft2.exe mixes an object the frame's
  /// view test finds that did not draw last frame (formats/s2/frame.md
  /// "Skeletons mix only for drawn agents").
  void mixHeld(
    Map<String, AgentState> states,
    bool Function(String agent) inView,
  ) {
    heldMixed.clear();
    if (_held.isEmpty) return;
    // alloc: the arena's closure, once a frame some skeleton was held
    _inArena(() {
      _pass = _Pass.joints;
      try {
        for (var i = 0; i < _held.length; i++) {
          final a = _held[i];
          final v = states[a];
          if (v == null || !inView(a)) continue;
          final slot = _slotOf(a);
          final c = _currentOf(slot);
          c?.unhold();
          // The agent's records run again with its finishes of the poses
          // pass left out and this one added.
          if (c != null && c.entity.id >= 0) {
            poses.opsOf(c.entity.id).skipFinishes();
          }
          states[a] = _finishPose(slot, _perAgent[a], v);
          heldMixed.add(a);
        }
        _runFinishes();
      } finally {
        _pass = _Pass.all;
      }
    });
    _held.clear();
  }

  /// The agents the last [mixHeld] mixed (kept storage).
  final heldMixed = <String>[];

  /// Which values [_gather] collects: the pose mixer's (joints, look-ats,
  /// kind-8 bone poses) or the rest (properties, movers, paths), or both.
  _Pass _pass = _Pass.all;
  bool get _wantJoints => _pass != _Pass.nonJoints;
  bool get _wantValues => _pass != _Pass.joints;

  /// The frame's joint mix entries and parts (perf; [JointMixPool]): none
  /// outlives [evaluate] (only values do, kept).
  final _mixPool = JointMixPool()
    ..poison = Platform.environment['MCSM_ARENA_POISON'] != null;

  /// The frame's agent and clip layers, recycled at each evaluation (perf: a
  /// layer, its maps and lists per agent a frame): none outlives
  /// [evaluate], and no field keeps one or its parts.
  final _layers = <_Layer>[];

  /// The values pass's states, kept from frame to frame ([_evaluate]): the
  /// map, its keys in order, the pass's finished states in [_driven]'s
  /// order, and a count of the map's rebuilds; the poses pass's map and
  /// the rebuild it was made for. Scratch, like the frame's other pools.
  final _valuesMap = <String, AgentState>{};
  final _valueKeys = <String>[];

  /// [_keySkeletons]' table and what it was made for.
  final _keySkeletonList = <SkeletonData?>[];
  int _keySkeletonEpoch = -1, _keySkeletonReads = -1, _keySkeletonGen = -1;
  final _valueNames = <String>[];
  final _valueStates = <AgentState?>[];
  final _valueSlots = <_AgentSlot>[];
  int _valuesGen = 0;
  Map<String, AgentState> _posesMap = {};
  int _posesGen = -1;

  /// An evaluation pass's layers by agent and its copy of [clipLayers]
  /// (cleared each pass, their storage kept; perf).
  final _perAgent = KeptMap<String, _Layer>();
  final _clipsScratch = KeptList<ClipLayer>();

  /// With [EngineRules.skeletonsMixWhenDrawn]: whether [agent]'s skeleton
  /// mixes at its first use in the frame (it drew last frame); null mixes
  /// every skeleton. The rest hold their nodes until the render step
  /// ([mixHeld]).
  bool Function(String agent)? mixesFirst;

  /// Whether the skeletons [mixesFirst] holds this frame keep joint 0 too:
  /// in a frame RenderDelay holds Minecraft2.exe runs no render step, so
  /// not even the unmixed update that moves joint 0 runs, and the bones
  /// stand as the last drawn frame left them (formats/s2/frame.md "Held
  /// frames"). Set each frame before the poses pass.
  bool holdsRoot = false;

  /// The agent [agent] hangs from (null: none), and a parent's pose handed
  /// over once mixed: with both set, the poses pass mixes the agents an
  /// agent of the pass hangs from before gathering it, as Minecraft2.exe
  /// updates an object's attached parents' skeletons before its own, so an
  /// attached look-at measures from where its parent stands this frame
  /// (formats/s2/frame.md "Skeletons mix only for drawn agents").
  String? Function(String agent)? attachedParent;
  void Function(String agent, AgentState state)? onParentPosed;

  /// The poses pass's attachment depth of each posed agent that hangs from
  /// another, the agents others hang from, and those mixed ahead
  /// ([attachedParent]; frame scratch).
  final _depth = KeptMap<String, int>();
  final _parents = KeptSet<String>();
  final _posedEarly = KeptMap<String, AgentState>();
  final _posedByLower = KeptMap<String, String>();

  /// The poses pass's agents [mixesFirst] held (frame scratch).
  final _held = KeptList<String>();

  /// Evaluations so far (AgentState._made).
  int _evals = 0;
  int _layersUsed = 0;

  /// The agents' poses, their records and the system that mixes them.
  ChorePoses get poses => _posesOrNull ??= ChorePoses();
  ChorePoses? _posesOrNull;

  /// Closes the pose store, its workers and its tables. The engine must not
  /// evaluate after.
  Future<void> closePoses() async {
    releaseClocks();
    final p = _posesOrNull;
    _posesOrNull = null;
    await p?.close();
  }

  /// Takes the clocks of every playing chore's bindings back into their
  /// objects, where a field by field comparison of two sessions reads them.
  /// The next values pass binds them again.
  void releaseClocks() {
    for (var i = 0; i < _roots.length; i++) {
      _unbindRoot(_roots[i]);
    }
  }

  /// The bound bindings of each depth.
  final _clockRows = Int32List(ChoreInst.maxDepth + 2);

  /// The poses pass's routing state.
  final _route = _PoseRouting();

  /// Walks every agent in each poses pass and compares the records that the
  /// walk writes with those that the routing would have kept, counted in
  /// [routeMismatches] with the first in [firstRouteMismatch]. [routeKept]
  /// and [routeWalked] count the kept and walked agents' records. The walks
  /// by cause: [routeByVersion] a move of the routing version,
  /// [routeByDynamic] a walk marked dynamic, [routeByBinding] a binding's
  /// routing bits, [routeByTree] the chores that drive the agent,
  /// [routeByPatch] a patch's condition that no longer held and
  /// [routeByEmpty] a walk that wrote no records and had no finish, an agent
  /// with only clip layers that add nothing. The rest had no records noted.
  bool routeCheck = false;
  int routeMismatches = 0, routeKept = 0, routeWalked = 0;
  int routeByVersion = 0, routeByDynamic = 0, routeByPatch = 0;
  int routeByBinding = 0, routeByTree = 0, routeByEmpty = 0;
  String? firstRouteMismatch;

  /// A walk for the look-ats' private nodes alone, of an agent that keeps
  /// its records ([ChoreEngineEvaluate._gatherPrivate]).
  bool _privateOnly = false;

  /// The binding of each clock entity of the pose store, by its id, and the
  /// walk order that the next sound clock gets.
  final _bindingOf = <ResourceBinding?>[];
  double _soundOrder = 0;

  /// [ChoreEngineSounds.soundBindings]' query, the tables that it is over,
  /// its sort keys and scratch and its result.
  Query? _soundQuery;
  PosesTables? _soundTables;
  var _soundKeys = Int64List(64), _soundScratch = Int64List(64);
  final _sounds = KeptList<ResourceBinding>();

  /// The sound clocks let go since the controller pass, each with its walk
  /// order, for [ChoreEngineSounds.soundBindingsOf].
  // alloc: once per engine
  final _letGo = KeptList<ResourceBinding>();
  var _letGoOrder = Float64List(16);

  /// The records of the agent that the poses pass gathers, null in the
  /// values pass.
  PoseOps? _poseOps;

  /// The value records of the agent that the values pass gathers, null in
  /// the poses pass.
  ValueOps? _valueOps;

  /// The agents whose value records this values pass wrote, each once.
  final _valuePending = KeptList<_AgentSlot>();

  /// The maps of the last [ChoreEngineValues._readValues].
  Map<String, Object?>? _readProps, _readTransient;

  /// The agents whose records the next run mixes, each once.
  final _pending = KeptList<_Current>();

  /// The forgotten agents whose entities go at the next poses pass.
  final _forgotten = <_Current>[];

  /// The agents' joint values that a snapshot read made, in their order.
  final _readCurrents = <_Current>[];

  /// Despawns the entity of [c] in this engine's pose store.
  void _despawn(_Current c) {
    final e = c.entity;
    if (e.id >= 0 && identical(e.store, _posesOrNull)) poses.despawn(e.id);
    e
      ..id = -1
      ..store = null
      ..slots = null;
  }

  void _despawnForgotten() {
    for (var i = 0; i < _forgotten.length; i++) {
      _despawn(_forgotten[i]);
    }
    _forgotten.clear();
  }

  /// The parents that [_mixParents] finished, in their order.
  final _earlyNames = KeptList<String>();

  /// A binding without a group mask.
  static const _noMask = GroupMask(false, null);

  static const _locationInfo = 'Scene: Location Info';

  /// Each skeleton's look-at host joint index, by host; null: none (perf).
  final _hosts = <SkeletonData, Map<String, int?>>{};

  /// Each private node's local rotation as its values last set it: a node no
  /// value drives keeps it, and a partly covered one blends from it (the
  /// SklNode hold rule; [INF] for these plain nodes).
  final _privateHeld = <String, Map<int, JointValue>>{};

  /// [groupMask] per resource include and skeleton (both immutable; perf),
  /// on the include: a chore the slice lets go takes its masks with it.
  final _groupMasks = Expando<Map<SkeletonData?, GroupMask>>('groupMasks');

  GroupMask _groupMask(Map<String, double> include, SkeletonData? sk) {
    if (include.isEmpty) return const GroupMask(false, null);
    return (_groupMasks[include] ??= {})[sk] ??= groupMask(include, sk);
  }

  /// Each agent's attachment as this engine last wrote it (its chores'
  /// `ChoreAgent::Attachment`s).
  final _locations = <String, LocationInfo>{};

  /// The parent symbols the targeted-blocking gate read this evaluation,
  /// by gate agent (lower-cased); see [_regate].
  final _gateRead = KeptMap<String, String>();

  /// This frame's chore-written attachment of a gate agent, read by the
  /// gate in place of the live one while [_regate] re-mixes its movers.
  final _gateOverride = <String, LocationInfo>{};

  /// `_moverRotation` of gated agents before this evaluation's [_finish].
  final _gateMoverRotation = KeptMap<String, (List<double>?,)>();

  /// T ∘ v: (T.q·v.q, T.q·v.t + T.t), Hamilton product (the BlockingValue's
  /// composition).
  static JointValue _compose(JointValue? t, JointValue v) {
    if (t == null) return v;
    final a = t.rotation, b = v.rotation;
    return JointValue(
      Quaternion(
        a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
      ),
      JointOps.rotate(a, v.translation) + t.translation,
    );
  }

  static JointValue? _composeOrNull(JointValue? outer, JointValue? inner) =>
      inner == null ? outer : _compose(outer, inner);

  static Iterable<ChoreAgentInst> _agentInsts(ChoreInst i) sync* {
    for (final ai in i.agents) {
      yield ai;
      for (final b in ai.bindings) {
        if (b.nested case final n?) yield* _agentInsts(n);
      }
    }
  }

  /// Clips played on agents by their own controllers.
  final clipLayers = <ClipLayer>[];

  /// Plays [anm] on [agent] by [controller] (its time, contribution and
  /// priority). [mover]: linked with the Mover (the clip's movers reach the
  /// agent). [owned]: [advance] advances the controller (else its caller
  /// does). The layer leaves at the controller's removal (a natural end, a
  /// kill), not at a `ControllerStop`, which a `ControllerPlay` resumes.
  ClipLayer playClip(
    String agent,
    String anm,
    Controller controller, {
    bool mover = false,
    bool owned = false,
    String? scene,
  }) {
    final l = ClipLayer(
      agent,
      anm,
      controller,
      mover: mover,
      owned: owned,
      scene: scene,
    );
    clipLayers.add(l);
    _route.changes++;
    controller.onRemoved.add(stopClipFn(controller));
    return l;
  }

  /// Whether a chore or clip of [scene] drives [agent] now: always without a
  /// scene; with one, while the name finds that scene's agent, so a hidden
  /// scene's copy of a name leaves the shown one alone ([ChoreInst.scene]).
  bool live(String agent, String? scene) {
    if (scene == null) return true;
    final own = slice.agent(agent, scene: scene);
    return own == null || identical(own, slice.agent(agent));
  }

  /// [stopClip] of [controller] as its stop callback (with its recipe).
  void Function() stopClipFn(Controller controller) =>
      snapFn(() => stopClip(controller), 'chore.stopClip', [this, controller]);

  void stopClip(Controller controller) {
    clipLayers.removeWhere((l) => identical(l.controller, controller));
    _route.changes++;
  }

  /// [anm]'s clip for [agent]: its skeleton's, or the prop clip of a
  /// skeleton-less agent; null when the slice has none.
  Clip? clipFor(String agent, String anm) => _clipFor(agent, anm);

  /// [SliceIndex.clip] / [SliceIndex.propClip] results by skeleton and
  /// name as asked (skips the slice's key building; perf), until the slice
  /// lets clips go at a scene's close ([SliceIndex.closeCount]): held past
  /// it, every clip the episode played stayed alive, and the slice counts
  /// a clip as in use only when asked.
  final _clips = <String, Map<String, Clip?>>{};
  final _propClips = <String, Clip?>{};
  int _clipsAt = 0;

  /// The clip's `relativeNode` translation at [t] (its root velocity, m/s),
  /// or null without one.
  Vector3? clipVelocity(String agent, String anm, double t) {
    final clip = _clipFor(agent, anm);
    if (clip == null) return null;
    final rel = symbolOf('relativeNode');
    for (final c in clip.movers) {
      if (c.name != 'relativeNode' && c.crc != rel) continue;
      final v = c.transformAt(t);
      if (v == null) continue;
      return Vector3(v.translation[0], v.translation[1], v.translation[2]);
    }
    return null;
  }

  /// Whether [c] or a controller above it is paused. A paused controller's
  /// velocity values don't move the agent, though its pose holds: in the exe
  /// a playing walk chore pushes Jesse at its relativeNode × contribution
  /// whatever its time scale (0 too), and stops pushing the frame it is
  /// paused, also while its time is set by hand each frame. That is the
  /// WalkAnimator's chore-valued forward (paused by its Update, timed by
  /// SetTime): DirectControl alone moves the player, at the clip's speed
  /// [ORACLE ep103 SorenInterior].
  static bool _pausedChain(Controller c) {
    for (Controller? x = c; x != null; x = x.parent) {
      if (x.paused) return true;
    }
    return false;
  }

  static final _relativeNodeCrc = symbolOf('relativeNode');
  static bool _isRelativeNode(Control c) =>
      c.name == 'relativeNode' || c.crc == _relativeNodeCrc;

  /// A kind-4 value flagged 0x100000 (transient) goes to the Mover's
  /// transient mixer, else to its persistent one (see
  /// formats/telltale/chore-values.md, "Transient movers").
  static bool _isTransient(Control c) => c.flags & 0x100000 != 0;

  /// A chore-valued WalkAnimator forward's velocity: the `relativeNode`
  /// mixer of [inst]'s agent instance whose chore agent (its own name, not
  /// the remapped one; case-insensitive) is [agent], at the root's time with
  /// its contribution forced to 1 (see
  /// formats/telltale/engine-api/walking.md, "A chore-valued forward"). Null
  /// when nothing matches or drives it. The translation only: S1's forward
  /// chores have no additive.
  Vector3? relativeVelocity(ChoreInst inst, String agent) {
    final key = agent.toLowerCase();
    for (final ai in inst.agents) {
      if (ai.agent.name.toLowerCase() != key) continue;
      _stepRows(inst);
      final rel = _relativeMix(ai, inst.controller);
      if (rel == null || !rel.hasMain) return null;
      final t = rel.main!.translation;
      return Vector3(t.x, t.y, t.z);
    }
    return null;
  }

  /// Each agent's joints as SklNode::Update last stored them (the blended
  /// absolute value, before the additive layer), by lower-cased agent name.
  final _current = <String, _Current>{};

  /// The agent was destroyed: a new agent of that name starts at rest, and
  /// its mixer goes with it, so it is no longer finished as undriven each
  /// frame. A name kept in [_driven] in another case would finish the next
  /// same-named agent twice a frame into its one [_Current] (Ep203's maze
  /// `IronGolemPrison` and the mush room's `ironGolemPrison`): its two
  /// alternating pose lists then end each frame on the same one, so the
  /// replica, which takes a pose when its map changes, keeps the first.
  void forgetAgent(String agent) {
    final key = lowerName(agent);
    // alloc: once per destroyed agent
    _driven.removeWhere((k) => lowerName(k) == key);
    final gone = _current.remove(key);
    _route.changes++;
    if (gone != null) {
      _currentGen++;
      // The states of this frame may still read its views. Its entity goes
      // at the next poses pass.
      _forgotten.add(gone);
    }
    _forgetSlots(key);
    _moverRotation.remove(lowerName(agent));
    _privateHeld.remove(lowerName(agent));
  }

  /// [v] with [pose] and [absolute].
  static AgentState _withPose(
    AgentState v,
    Map<String, JointValue> pose,
    Map<String, JointValue> absolute,
  ) => AgentState.of(
    pose,
    v.properties,
    v.mover,
    v.moverWeight,
    v.moverAdditive,
    absolute,
    v.transientProperties,
    v.relative,
    v.relativeWeight,
    v.moverTransient,
    v.moverTransientWeight,
    v.moverTransientAdditive,
  );

  /// Each agent name's slot ([_AgentSlot]), by the name as spelled.
  final _slots = <String, _AgentSlot>{};

  /// The slots with a latest state with a pose ([_finishPose]), in the order
  /// in which they got their first.
  final _lastOrder = <String, _AgentSlot>{};

  /// Moves when [_current] gains or loses an agent.
  int _currentGen = 0;

  final _heldByAgent = <String, Set<String>>{};

  /// Each agent's held-keys set, kept ([_noteHeld]), and each held-key
  /// set's keys as a list by the set (the sets are kept per chore agent).
  final _heldPool = <String, KeptSet<String>>{};
  final _heldLists = HashMap<Set<String>, List<String>>.identity();

  final _indexOrders = <List<int>?>[];

  /// [_ChoreGather._poseOrder]'s copy of a mixer's lists while it orders
  /// them again.
  final _poseWork = KeptList<int>();

  /// A pose order's state for a snapshot ([ChoreAgentInst.poseOrder]).
  static void snapWritePoseOrder(SnapWriter w, Object? o) {
    final po = o as _PoseOrder?;
    w.boolean(po != null);
    if (po == null) return;
    w
      ..list(po.member, w.boolean)
      ..list(po.wasActive, w.boolean)
      ..list(po.wasMasking, w.boolean)
      ..ints(po.active)
      ..ints(po.inactive)
      ..ints(po.order)
      ..boolean(po.dirty);
  }

  /// A pose order read back ([snapWritePoseOrder]).
  static Object? snapReadPoseOrder(SnapReader r) {
    if (!r.boolean()) return null;
    final po = _PoseOrder(r.list(r.boolean));
    po.wasActive.setAll(0, r.list(r.boolean));
    po.wasMasking.setAll(0, r.list(r.boolean));
    po.active.addAll(r.ints());
    po.inactive.addAll(r.ints());
    po.order.addAll(r.ints());
    po.dirty = r.boolean();
    return po;
  }

  /// A non-additive mover value through the resource's targeted-blocking
  /// T, then the outer frame: `_compose(frame, _compose(target, v))`.
  static JointValue _framed(
    JointValue? frame,
    JointValue? target,
    JointValue v,
  ) => _compose(frame, _compose(target, v));

  /// [Control.transformInto]'s output while a value is read.
  static final _trs = Float64List(7);

  /// [_joint] of [Control.transformInto]'s output ([_trs]).
  ///
  /// In the frame's arena while one is active: a mover value lives within
  /// its evaluation (copied out by [JointValue.kept] where it outlives it;
  /// perf: a value, a quaternion and a vector per mover value a frame).
  static JointValue _jointOf(Float64List t) {
    final v = freshJoint();
    v.rotation.setValues(t[0], t[1], t[2], t[3]);
    v.translation.setValues(t[4], t[5], t[6]);
    return v;
  }

  static JointValue _joint(Trs t) => JointValue(
    Quaternion(t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]),
    Vector3(t.translation[0], t.translation[1], t.translation[2]),
  );

  static ChoreInst _rootOf(ChoreInst ci) {
    var r = ci;
    while (r.parent != null) {
      r = r.parent!;
    }
    return r;
  }

  // _emitEvents' scratch, reused each frame (perf).
  final _seen = <ResourceBinding>{};
  final _ended = KeptList<ResourceBinding>();

  /// Sound resources' started blocks (indices into `mBlocks`).
  final _triggered = <ResourceBinding, Set<int>>{};
}

/// The mixing-key suffix of a transient (0x100000) property value.
const _transientMark = '#transient';

/// The mixing-key prefix of a texture-instance value (kinds 0x10–0x1f):
/// `<prefix><kind>:<texture name crc>`. They mix in the render object's own
/// mixers, never in the property sets.
const _textureMark = '#texture:';

/// `Scene: Location Info`'s Symbol: the only property S1's 0x400000 values
/// key [LOCAL], dropped with the movers.
final _locationKey = symbolOf('Scene: Location Info');

/// Mixer inputs for one agent at one level: per joint, per property (by
/// Symbol), and the mover.
/// [ChoreEngine._gather]'s pass: every value, or the frame's two halves.
enum _Pass { all, nonJoints, joints }

/// The skeleton of [pose] when the engine made it over one with unique joint
/// names, null for any other map. Its floats are the [PoseView]'s.
SkeletonData? poseSkeleton(Map<String, JointValue> pose) =>
    pose is PoseView ? pose.skeleton : null;
