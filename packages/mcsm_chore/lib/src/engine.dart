import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart';

import 'chore_inst.dart';
import 'clip.dart';
import 'controller.dart';
import 'curve.dart';
import 'groups.dart';
import 'joint_frame.dart';
import 'location_info.dart';
import 'lookat.dart';
import 'mirror.dart';
import 'mixer.dart';
import 'model.dart';
import 'path_blocking.dart';
import 'problems.dart';
import 'quat.dart';
import 'slice_index.dart';
import 'symbol.dart';

/// One agent's evaluated chore output for a frame.
class AgentState {
  AgentState(
    this.pose,
    this.properties,
    this.mover, [
    this.moverWeight = 1,
    this.moverAdditive,
    Map<String, JointValue>? absolutePose,
    this.transientProperties = const {},
    this.relative,
    this.relativeWeight = 0,
    this.moverTransient,
    this.moverTransientWeight = 0,
    this.moverTransientAdditive,
  ]) : absolutePose = absolutePose ?? pose;

  /// Every joint of the agent's skeleton by name, in local space; joints no
  /// chore drives are at rest.
  final Map<String, JointValue> pose;

  /// [pose] without the additive layers (the look-at's stage-0 source,
  /// REPORT-lookat §2.4).
  final Map<String, JointValue> absolutePose;

  /// Persistent property values chores write this frame, by name (16 hex
  /// when the name is unknown), e.g. `Speaker - Mouth Shape`: written into
  /// the agent's runtime props, where they stay (AnimationManager map +0x38).
  final Map<String, Object?> properties;

  /// Transient property values (value flag 0x100000), e.g. most
  /// `Runtime: Visible` and `Active Camera` tracks: written into the
  /// agent's transient props E, whose key goes when no chore drives it any
  /// more (map +0x44; REPORT-property-restore Q1–Q2). Mixed apart from the
  /// persistent values of the same key.
  final Map<String, Object?> transientProperties;


  /// The mover (`absoluteNode` blocking tracks, clip movers), when driven.
  final JointValue? mover;

  /// How much of [mover] applies this frame. The Mover (0x7daf10) moves its
  /// persistent anchor that far toward [mover] (REPORT-transform-values.md §4).
  final double moverWeight;

  /// The mover's additive part (additive `absoluteNode` clip values, composed
  /// in priority order): the Mover composes it onto its anchor after the
  /// absolute lerp, and keeps it there (anchor ∘ additive, 0x7daf10 step 3).
  final JointValue? moverAdditive;

  /// The Mover's velocity mixer +0x78 (`relativeNode` values, and every
  /// kind-4 value under a relative resource, mFlags & 0x20000; AddAnimation
  /// 0x95fae0 → 0x7da840): a translation velocity (m/s) the Mover
  /// integrates in the node's frame before the absolute mix (0x7daf10
  /// step 1), its rotation dropped. Null when nothing drives it.
  final JointValue? relative;

  /// How much of [relative] applies (its translation weight).
  final double relativeWeight;

  /// The Mover's transient mixer +0x74 (`absoluteNode`/`pathDistanceNode`
  /// values with flag 0x100000, Mover::AddController 0x7da840 at
  /// 0x7da99a–0x7da9b4): mixed on top of the anchor for this frame only
  /// (0x7daf10 step 4), never persisted; when the chore ends (0x7daad0
  /// empties the mixer) the node returns to the anchor. Null when nothing
  /// drives it.
  final JointValue? moverTransient;

  /// How much of [moverTransient] applies over the anchor.
  final double moverTransientWeight;

  /// The transient mixer's additive part (composed onto this frame's
  /// result, not persisted).
  final JointValue? moverTransientAdditive;
}

/// A voice, sound or snapshot resource starting or ending.
sealed class ChoreEvent {
  ChoreEvent(
    this.binding,
    this.chore,
    this.agent,
    this.nameCrc,
    this.kind,
    this.choreTime,
    this.resourceTime,
  );

  /// The resource binding: its controls hold the resource's audio parameters
  /// (value kinds 33+: pan, pitch, reverb, volume…) at [ResourceBinding.time].
  final ResourceBinding binding;

  /// The chore holding the resource (a nested chore's own name).
  final String chore;

  /// The scene agent it plays on.
  final String agent;
  final String nameCrc;
  final ResourceKind kind;

  /// The root chore's time and the resource's time.
  final double choreTime, resourceTime;
}

class ResourceStarted extends ChoreEvent {
  ResourceStarted(
    super.binding,
    super.chore,
    super.agent,
    super.nameCrc,
    super.kind,
    super.choreTime,
    super.resourceTime,
  );
}

class ResourceEnded extends ChoreEvent {
  ResourceEnded(
    super.binding,
    super.chore,
    super.agent,
    super.nameCrc,
    super.kind,
    super.choreTime,
    super.resourceTime,
  );
}

const _kindMover = 4, _kindProperty = 5;

/// The texture-instance value kinds (0x10–0x1f): a T3Texture chore
/// resource's control values, named by the texture they drive. AddAnimation
/// (0x95fae0, 0x95fe9e) hands them to the agent's render object (0x6a71a0),
/// which finds the texture instance whose own texture is the value's name
/// (0x6a6e30, instance +0x8) and mixes each kind in its own mixer
/// (instance +0xe8, slots by the jump table at 0x6a73cc).
const _kindTextureFirst = 0x10, _kindTextureLast = 0x1f;

/// The texture kinds S1's chores key [LOCAL: every Ep101–108 slice]:
/// 0x16 the instance's texture by name (slot +0x34) and 0x17 its
/// visibility (slot +0x38). The floats (0x11/0x12 Move U/V, 0x13/0x14
/// Scale U/V, 0x1e/0x1f Scale Origin U/V, 0x18/0x19 Shear U/V, 0x1a/0x1b
/// Shear Origin U/V, 0x15 Rotate, 0x1c/0x1d Rotate Origin U/V) have no keys
/// in S1.
const textureKindTexture = 0x16, textureKindVisible = 0x17;

/// One texture-instance value of a frame: the [texture] the instance is
/// known by (its own texture's name, e.g. `obj_screenBadlandsTown_default
/// .d3dtx`), its [kind] (0x10–0x1f), the mixed [value] and the mix's
/// [coverage] (the weight the render object's update 0x6a7c00 compares with
/// 0.5 for the texture and visibility kinds).
class TextureValue {
  const TextureValue(this.texture, this.kind, this.value, this.coverage);
  final String texture;
  final int kind;
  final Object? value;
  final double coverage;
}

/// A chore agent's attachment written as its `Scene: Location Info` when its
/// root chore plays, or the detach when it stops (0x7deb10).
class AttachmentEvent {
  AttachmentEvent(this.agent, this.info);
  final String agent;
  final LocationInfo info;
}

/// Property names the engine reports by name even when the slice JSON only
/// carries their Symbol (clip sidecars).
const knownPropertyNames = [
  'Speaker - Mouth Shape',
  'Runtime: Visible',
  'Active Camera',
  'Lens - Current Lens',
  'Lens - Focal Length',
];

/// Plays chores from a slice and evaluates every agent they drive
/// (research/2026-10-10/sp3/REPORT-chores.md "Per frame",
/// REPORT-chore-nesting.md).
class ChoreEngine {
  /// [groupFilterIncludesNonSkeleton] is the engine pref "Chore Agent Group
  /// Filter Includes Nonskeleton"; S1's `project_general.prop` sets it true,
  /// which keeps non-skeletal values under group includes (REPORT-mouth-mixing.md §4).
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
  /// the game applies to the agents' texture instances (0x6a7c00).
  final textureValues = <String, List<TextureValue>>{};

  /// The agents this frame's values pass ([_evaluate]) found undriven: only
  /// their pose pass may keep its state as the agent's idle state.
  final _valuesUndriven = <String>{};
  final _active = <ResourceBinding, (ChoreInst, double)>{};

  /// Data problems, each reported once (missing clips, unsupported features).
  final problems = ProblemSet();

  /// The master cut the last [play] substituted, by name (null: none).
  String? lastCut;

  /// The target point in a look-at host node's local frame, from the
  /// previous frame's world (null: no solution; the axis times are kept).
  /// The runtime supplies it (REPORT-lookat §2.4).
  Vector3? Function(String agent, LookAtSpec spec)? lookAtInput;

  /// The agent's live `Scene: Location Info` (the runtime props: Lua's
  /// attaches, clips' persistent tracks); null falls back to this engine's
  /// chore attachments, then the scene data.
  LocationInfo? Function(String agent)? locationOf;

  /// The agent node's live local transform (the Mover's last write, else
  /// the scene's): what the targeted-blocking gate tests for the identity
  /// (0x9e4e90 reads node+0x1c/+0x2c). Null reads the scene data.
  JointValue? Function(String agent)? nodeLocalOf;

  /// `Rule::TestConditions` (0x845c40) for chores' enabled rules: a resource
  /// (`Chore Resource- Enabled Rule`) or agent (`mAgentEnabledRule`) whose
  /// non-empty rule tests false isn't instanced when its chore plays
  /// (AddResources 0x6ed1a0, CreateAgents 0x7dd560). Null enables all. The
  /// game session answers with the dialog rules' test.
  RuleTest? ruleTest;

  /// `SceneGetBottomScene` (0x4949e0)'s name (`<name>.scene`) when a chore
  /// plays: `CreateAgents` moves chore agents named `*.scene` or
  /// `audio_*_interface_*` that no scene has onto that scene's own
  /// ([ChoreInst]). Null: no fallback. The game session answers.
  String? Function()? bottomScene;

  /// The last [advance] step (the look-at rate limit's dt).
  double _dt = 0;

  /// The frame's dt as walk paths damp with it (0xdd3cec): the last
  /// [advance] step, 0 on a paused (dt ≤ 0) step.
  double _pathDt = 0;

  /// What walk paths (`CompressedPathBlockingValue`, 0x84f9b0) read of the
  /// world: the agent's node, its Mover's rotation and focus agents. Null:
  /// agents count as unparented (no parent correction), the Mover's
  /// rotation is the one this engine's mover mixes last left (else the
  /// scene's), and no focus agent resolves.
  PathWorld? pathWorld;

  /// Per agent (lower-cased), the rotation the Mover holds after its last
  /// absolute mix (Mover+0x30) as this engine's mover output implies it:
  /// slerped toward each frame's mix by its weight (0x7daf10 step 3).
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

  /// `ChorePlay` (0x76bd30): [remap] holds the agent pairs. The chore that
  /// plays is the file's master cut, when it has one ([ChoreData.masterCut]).
  /// [start] false is `Chore::Play` (0x6eda60) alone, which doesn't play the
  /// controller: it stays inactive, and its first activation (Play, Pause,
  /// FadeIn) runs 0x7deb10, the attachments included (the WalkAnimator's
  /// forward chore, 0x6ddfa5).
  Controller play(
    String chore, {
    int priority = 100,
    Map<String, String> remap = const {},
    bool start = true,
  }) {
    final file = slice.chore(chore);
    if (file == null) {
      throw ArgumentError.value(chore, 'chore', 'not in the slice');
    }
    // Chore::Play runs the master cut (0x6eda60 → 0x6ec000); nested chores
    // load by file in ChoreInst and never substitute (0x6ede50).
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
    );
    problems.addAll(inst.problems);
    // Every agent instance in the tree is controlled once the root plays, so
    // its attachment applies now (0x7deb10 on the play-state callback; nested
    // controllers mirror their parent's, REPORT-attachments §3.1, INFERRED).
    final attached = [
      for (final ai in _agentInsts(inst))
        if (ai.attach != null) ai,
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
    _playingVersion++;
    if (start) c.play();
    // Added after the play, whose activation the attachments above stand
    // for: from now on each reactivation (a `ControllerStop`'d chore
    // resumed) runs 0x7deb10 again.
    c.onActivated.add(
      snapFn(_rootActivated(inst, attached), 'chore.rootActivated', [
        this,
        inst,
        attached,
      ]),
    );
    return c;
  }

  /// A snapshot of the engine's state between frames: the playing chores,
  /// clip layers, every agent's held joint values and last states, the
  /// Mover rotations, look-at solutions, attachments, sound blocks, the
  /// names it has met and the problems it has reported. (Caches of the
  /// slice's data and the frame's scratch are left out.)
  void snapWrite(SnapWriter w) {
    w
      ..list(_roots, w.ref)
      ..map(_names, w.str, w.str)
      ..strs(_driven)
      ..map(_active, w.ref, (v) {
        w.ref(v.$1);
        w.f64(v.$2);
      })
      ..strs(problems)
      ..strOrNull(lastCut)
      ..f64(_dt)
      ..f64(_pathDt)
      ..map(_moverRotation, w.str, w.doubles)
      ..map(lookAtSolutions, w.str, (m) => w.map(m, w.int_, w.ref))
      ..int_(_playingVersion)
      ..map(_privateHeld, w.str, (m) => w.map(m, w.int_, w.ref))
      ..map(_locations, w.str, w.ref)
      ..map(_gateRead, w.str, w.str)
      ..map(_gateMoverRotation, w.str, (v) => w.value(v.$1))
      ..list(clipLayers, w.ref)
      ..map(_current, w.str, w.ref)
      ..map(_last, w.str, w.ref)
      ..map(_heldByAgent, w.str, w.strs)
      ..map(_triggered, w.ref, (v) => w.ints(v.toList()));
  }

  void snapRead(SnapReader r) {
    r.listInto(_roots, r.ref<ChoreInst>);
    r.mapInto(_names, r.str, r.str);
    r.setInto(_driven, r.str);
    r.mapInto(_active, r.ref<ResourceBinding>, () => (r.ref<ChoreInst>(), r.f64()));
    problems.clear();
    for (final p in r.strs()) {
      problems.restore(p);
    }
    lastCut = r.strOrNull();
    _dt = r.f64();
    _pathDt = r.f64();
    r.mapInto(_moverRotation, r.str, r.doubles);
    r.mapInto(
      lookAtSolutions,
      r.str,
      () => r.map(r.int_, r.ref<LookAtSolution>),
    );
    _playingVersion = r.int_();
    r.mapInto(_privateHeld, r.str, () => r.map(r.int_, r.ref<JointValue>));
    r.mapInto(_locations, r.str, r.ref<LocationInfo>);
    r.mapInto(_gateRead, r.str, r.str);
    r.mapInto(
      _gateMoverRotation,
      r.str,
      () => ((r.value() as List?)?.cast<double>().toList(),),
    );
    r.listInto(clipLayers, r.ref<ClipLayer>);
    r.mapInto(_current, r.str, r.ref<_Current>);
    r.mapInto(_last, r.str, r.ref<AgentState>);
    r.mapInto(_heldByAgent, r.str, () => r.strs().toSet());
    r.mapInto(_triggered, r.ref<ResourceBinding>, () => r.ints().toSet());
    _seen.clear();
    _ended.clear();
    _gateOverride.clear();
  }

  /// Called when a root chore leaves [playing] (its controller's removal:
  /// natural end, Kill, fade-out end — not `ControllerStop`), after it
  /// left: the controller's +0x90 list, where AddAnimation hooked 0x95f5f0
  /// once per chore agent.
  final rootRemoved = <void Function(ChoreInst inst)>[];

  /// A root chore's removal ([Controller.onRemoved]): it leaves [playing].
  /// A `ControllerStop`'d chore stays (inactive, contribution 0: its held
  /// transient keys mirror R) until it is killed, and `ControllerPlay`
  /// resumes it [ORACLE 2026-10-30].
  void Function() _rootRemovedFn(ChoreInst inst) => () {
    if (_roots.remove(inst)) {
      _playingVersion++;
      for (final f in [...rootRemoved]) {
        f(inst);
      }
    }
  };

  /// Called when a played root chore is activated again (`ControllerPlay`,
  /// `ControllerPause` or `ControllerFadeIn` of a `ControllerStop`'d chore,
  /// a hidden agent's base layer at the show), after its attachments are
  /// re-applied: the rest of 0x7deb10 (the WalkAnimator's chore-moved mark).
  final rootResumed = <void Function(ChoreInst inst)>[];

  /// A root chore's reactivation (+0x94 with the controller active,
  /// 0x7deb10): each chore agent's attachment is written again, as at the
  /// play [ORACLE 2026-10-30: the exe puts a Lua-detached prop back on its
  /// ChoreAgent attachment when the stopped chore is played again]; then
  /// [rootResumed].
  void Function() _rootActivated(
    ChoreInst inst,
    List<ChoreAgentInst> attached,
  ) => () {
    for (final ai in attached) {
      _locations[lowerName(ai.sceneAgent)] = ai.attach!;
      _attachments.add(AttachmentEvent(ai.sceneAgent, ai.attach!));
    }
    for (final f in [...rootResumed]) {
      f(inst);
    }
  };

  /// A root chore's deactivation (+0x94, 0x7deb10): its agents attached
  /// without "leave attached" detach.
  void Function() _rootStopped(
    ChoreInst inst,
    List<ChoreAgentInst> attached,
  ) => () {
    // Inactive with !mbLeaveAttachedWhenComplete: detach keeping the world
    // pose (0x7df2fb). The world pose isn't known here; D1 never detaches
    // (every attachment leaves attached), so the local identity is written.
    for (final ai in attached) {
      if (ai.agent.attachment!.leaveAttached) continue;
      _attachments.add(
        AttachmentEvent(
          ai.sceneAgent,
          const LocationInfo(
            '',
            LocationInfo.rootNode,
            [0, 0, 0, 1],
            [0, 0, 0],
          ),
        ),
      );
    }
  };

  /// Advances every playing chore (loop wrap, end-pause, end → stop).
  void advance(double dt) {
    // UpdateAll does nothing when dt ≤ 0 (0x5fdc00).
    _pathDt = dt > 0 ? dt : 0;
    if (dt <= 0) return;
    _dt = dt;
    for (final r in [..._roots]) {
      r.controller.advance(dt);
    }
    for (final l in [...clipLayers]) {
      if (l.owned) l.controller.advance(dt);
    }
  }

  /// Updates every chore's resources, emits voice/sound events and mixes each
  /// agent. Agents driven once stay in the result (at rest when released).
  /// The frame's intermediate joint values (perf; [JointArena]): recycled
  /// at the start of each [evaluate]. What outlives the frame is kept
  /// (copied) in [_finish], [_applyPrivateLooks] and [_withMovers].
  final _arena = JointArena()
    ..poison = Platform.environment['MCSM_ARENA_POISON'] != null;

  Map<String, AgentState> evaluate() => evaluatePoses(evaluateValues());

  /// The first half of [evaluate], at the frame's `ChoreInst::UpdateAll`
  /// (step 15): the resources update, voice/sound events go out, and each
  /// agent's property and Mover values mix. The skeleton poses are not
  /// mixed here: the exe computes a SkeletonInstance's pose lazily, once
  /// per frame, when something first needs it (0x6939c0 / 0x693970,
  /// guarded by the frame counter `[0xdd3ce8]`): a walking character's
  /// Footsteps2 periodic reading its foot nodes, else the render (the render
  /// objects' submit 0x6aa970 → 0x6ab854); the frame's AnimationManager
  /// pass skips it (0x960530 is called with −2, so bit 0, the skeleton
  /// update at 0x9605ef, is off). Both come after `Mover::UpdateAll`, so
  /// the look-ats, which are values of the pose mixer, solve after the
  /// frame's Movers have placed the camera and the targets
  /// ([evaluatePoses]). The states carry each agent's previous pose until
  /// then.
  Map<String, AgentState> evaluateValues() {
    _arena.reset();
    _mixPool.reset();
    _frame.reset();
    return _inArena(() {
      _pass = _Pass.nonJoints;
      try {
        return _evaluate();
      } finally {
        _pass = _Pass.all;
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

  T _inArena<T>(T Function() f) {
    final outer = jointArena, outerPool = jointMixPool;
    jointArena = _arena;
    jointMixPool = _mixPool;
    try {
      return f();
    } finally {
      jointArena = outer;
      jointMixPool = outerPool;
    }
  }

  /// Which values [_gather] collects: the pose mixer's (joints, look-ats,
  /// kind-8 bone poses) or the rest (properties, movers, paths), or both.
  _Pass _pass = _Pass.all;
  bool get _wantJoints => _pass != _Pass.nonJoints;
  bool get _wantValues => _pass != _Pass.joints;

  /// The frame's joint mix entries and parts (perf; [JointMixPool]): none
  /// outlives [evaluate] (only values do, kept).
  final _mixPool = JointMixPool()
    ..poison = Platform.environment['MCSM_ARENA_POISON'] != null;

  /// The frame's joint values and mix entries, struct-of-arrays (perf;
  /// [JointFrame]): recycled at the start of each [evaluate].
  final _frame = JointFrame()
    ..poison = Platform.environment['MCSM_ARENA_POISON'] != null;

  _Layer _layer(SkeletonData? sk) =>
      _Layer(_frame, _frame.layer(sk?.joints.length ?? 0));

  Map<String, AgentState> _evaluate() {
    textureValues.clear();
    for (final r in _roots) {
      r.update();
    }
    _emitEvents();
    _gateRead.clear();
    _gateMoverRotation.clear();
    final perAgent = <String, _Layer>{};
    for (final r in _roots) {
      for (final ai in r.agents) {
        final sk = _skeleton(ai.sceneAgent);
        final parts = _gather(ai, sk).parts();
        // Each per-name mover mixer (absoluteNode, pathDistanceNode) enters
        // the agent's Mover mixer +0x70 under the chore controller
        // (0x95fae0 → 0x7da840), so the two meet at the chore's priority.
        (perAgent[ai.sceneAgent] ??= _layer(
          sk,
        )).addParts(parts, priority: r.controller.priority, mergePath: true);
      }
    }
    // Clips played on agents by their own controllers (the WalkAnimator's
    // forward clip and animation-valued base layers): pose and properties;
    // movers only when linked with the Mover (AddAnimation 0x95fae0: the
    // base layers' flags −1 keep bit 0x2, the forward clip's −3 clear it).
    for (final l in [...clipLayers]) {
      if (_clipLayerParts(l) case (final p, final pri)) {
        (perAgent[l.agent] ??= _layer(
          _skeleton(l.agent),
        )).addParts(p, priority: pri);
      }
    }
    _driven.addAll(perAgent.keys);
    _valuesUndriven.clear();
    final states = {for (final a in _driven) a: _finish(a, perAgent[a])};
    if (_gateRead.isNotEmpty) _regate(states);
    return states;
  }

  /// [evaluatePoses]: the agents' pose mixers, in [_evaluate]'s order.
  Map<String, AgentState> _evaluatePoses(Map<String, AgentState> values) {
    final perAgent = <String, _Layer>{};
    for (final r in _roots) {
      for (final ai in r.agents) {
        final sk = _skeleton(ai.sceneAgent);
        // A skeleton-less agent has no pose (its prop clips and blocking are
        // values): nothing to gather (perf).
        if (sk == null) continue;
        final parts = _gather(ai, sk).parts();
        (perAgent[ai.sceneAgent] ??= _layer(
          sk,
        )).addParts(parts, priority: r.controller.priority, mergePath: true);
      }
    }
    for (final l in [...clipLayers]) {
      final sk = _skeleton(l.agent);
      if (sk == null) continue;
      if (_clipLayerParts(l) case (final p, final pri)) {
        (perAgent[l.agent] ??= _layer(sk)).addParts(p, priority: pri);
      }
    }
    final out = {
      for (final MapEntry(key: a, value: v) in values.entries)
        a: _skeleton(a) == null
            ? _withPose(v, const {}, const {})
            : _finishPose(a, perAgent[a], v),
    };
    // Frame scratch: empty between frames (snapshots hold no copy).
    _valuesUndriven.clear();
    return out;
  }

  /// A clip layer's parts and priority this frame, or null when it adds
  /// nothing.
  (_Parts, int)? _clipLayerParts(ClipLayer l) {
    final c = l.controller;
    final w = c.contribution;
    if (w < 1e-5) return null;
    final clip = _clipFor(l.agent, l.anm);
    if (clip == null) return null;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    if (_wantJoints && sk != null) {
      final (pose, add) = clip.bind(sk, sk.indexOf);
      final f = _frame, jl = layer.joints;
      for (var k = 0; k < 2; k++) {
        final additive = k == 1;
        final cjs = additive ? add : pose;
        for (var i = 0; i < cjs.length; i++) {
          final cj = cjs[i];
          f.add(
            jl,
            cj.joint,
            clip.sampleJointSlot(cj, c.time, additive, f),
            c.priority,
            w,
            1,
            additive,
            w,
          );
        }
      }
    }
    final pcs = _wantValues ? clip.propertyList : const <Control>[];
    for (var pci = 0; pci < pcs.length; pci++) {
      final pc = pcs[pci];
      if (pc.disabled || pc.kind != _kindProperty) continue;
      layer.prop(_name(pc), pc, c.time, c.priority, w, 1);
    }
    if (_wantValues && l.mover) {
      final pushes = !_pausedChain(c);
      for (final mc in clip.movers) {
        if (mc.disabled || mc.kind != _kindMover) continue;
        if (_isRelativeNode(mc) && !pushes) continue;
        if (mc.transformAt(c.time) case final v?) {
          (_isRelativeNode(mc)
                  ? layer.relative
                  : _isTransient(mc)
                  ? layer.transient
                  : layer.mover)
              .add(
                jointEntry(
                  _joint(v),
                  priority: c.priority,
                  weight: w,
                  additive: mc.additive,
                ),
              );
        }
      }
    }
    return (layer.parts(), c.priority);
  }

  /// The targeted-blocking gate (0x9e4e90) runs when the Mover pulls its
  /// BlockingValue (0x9e5110), after the frame's property flush has
  /// re-parented the node (the Location Info key callback, 0x4ebfa0); this
  /// engine gates while it gathers, before the frame's values are written.
  /// So when a chore changes a gated agent's `Scene: Location Info` in the
  /// same frame (netherAxel_1: Axel leaves the cart and his walk clip, gated
  /// to "no parent", starts at 8.479 s), the agent's movers are mixed again
  /// with the gate reading that new attachment; otherwise the clip played
  /// unwrapped for a frame, at its parent's origin.
  void _regate(Map<String, AgentState> states) {
    for (final MapEntry(key: agent, value: st) in [...states.entries]) {
      final key = lowerName(agent);
      final seen = _gateRead[key];
      if (seen == null) continue;
      final li = LocationInfo.parse(
        st.transientProperties[_locationInfo] ?? st.properties[_locationInfo],
      );
      if (li == null) continue;
      _gateOverride[key] = li;
      try {
        if (parentSymbol(agent) == seen) continue;
        if (_gateMoverRotation[key] case (final prev,)) {
          if (prev == null) {
            _moverRotation.remove(key);
          } else {
            _moverRotation[key] = prev;
          }
        }
        final sk = _skeleton(agent);
        final layer = _layer(sk);
        for (final r in _roots) {
          for (final ai in r.agents) {
            if (ai.sceneAgent != agent) continue;
            layer.addParts(
              _gather(ai, sk).parts(),
              priority: r.controller.priority,
              mergePath: true,
            );
          }
        }
        for (final l in clipLayers) {
          if (l.agent != agent) continue;
          if (_clipLayerParts(l) case (final p, final pri)) {
            layer.addParts(p, priority: pri);
          }
        }
        states[agent] = _withMovers(st, agent, layer.parts());
      } finally {
        _gateOverride.remove(key);
      }
    }
  }

  static const _locationInfo = 'Scene: Location Info';

  /// Each skeleton's look-at host joint index, by host; null: none (perf).
  final _hosts = <SkeletonData, Map<String, int?>>{};

  int? _hostIndex(SkeletonData sk, String host) {
    final byHost = _hosts[sk] ??= {};
    if (byHost.containsKey(host)) return byHost[host];
    for (final (i, j) in sk.joints.indexed) {
      if (j.name == host ||
          j.name == symbolOf(host) ||
          symbolOf(j.name) == host) {
        return byHost[host] = i;
      }
    }
    return byHost[host] = null;
  }

  /// Each private node's local rotation as its values last set it: a node no
  /// value drives keeps it, and a partly covered one blends from it (the
  /// SklNode hold rule, 0x68cf70; INFERRED for these plain nodes).
  final _privateHeld = <String, Map<int, JointValue>>{};

  /// [groupMask] per resource include and skeleton (both immutable; perf).
  final _groupMasks = <Map<String, double>, Map<SkeletonData?, GroupMask>>{};

  GroupMask _groupMask(Map<String, double> include, SkeletonData? sk) {
    if (include.isEmpty) return const GroupMask(false, null);
    return (_groupMasks[include] ??= {})[sk] ??= groupMask(include, sk);
  }

  /// 0x826c50 for [la]: the host node must exist (else named once); a
  /// missing input keeps the last axis times (0x8299b0).
  /// Returns whether it solved this frame (Solve's result).
  bool _solveLookAt(
    ChoreAgentInst ai,
    SkeletonData? sk,
    LookAtAxes la,
    LookAtSpec spec,
  ) {
    final host = spec.hostNode;
    if (sk == null || _hostIndex(sk, host) == null) {
      problems.add('look-at host ${ai.sceneAgent} has no $host node');
      return false;
    }
    // A target that named no agent when the chore was instanced never
    // aims (ChoreInst._lookAtTargetMissing).
    if (la.targetMissing) return false;
    // The Target Agent goes through the chore's remap (0x826e05), before
    // the camera test (0x826e4c).
    final target = spec.targetAgent.isEmpty
        ? ''
        : ai.inst.resolveAgent(spec.targetAgent);
    if (target != spec.targetAgent) spec = spec.withTarget(target);
    final input = lookAtInput;
    final d = input?.call(ai.sceneAgent, spec);
    if (d == null) {
      // A target-less look-at (the module default "") has no effect by
      // design; a named target that doesn't resolve is reported.
      if (input != null && spec.targetAgent.isNotEmpty) {
        problems.add(
          'look-at target ${spec.targetAgent} of ${ai.sceneAgent} not found: '
          'its axes hold',
        );
      }
      return false;
    }
    final sol = solveLookAt(
      d,
      spec.constraints,
      maxPerSecond: spec.maxPerSecond,
      previous: la.last,
      dt: _dt,
    );
    la.last = sol;
    lookAtSolutions.putIfAbsent(ai.sceneAgent, () => {})[spec.stage] = sol;
    if (la.x case (_, final c)?) c.setTime(axisTime(sol.x, c.length));
    if (la.y case (_, final c)?) c.setTime(axisTime(sol.y, c.length));
    la.xFraction = (sol.x + 1) / 2;
    la.yFraction = (sol.y + 1) / 2;
    return true;
  }

  /// The resource's targeted-blocking frame T at its chore's time, when it
  /// applies (0x9e4e90): the kind-7 `absoluteNode` has keys and isn't
  /// disabled, and the names track (if any) equals the agent's parent symbol.
  JointValue? _target(ChoreAgentInst ai, ResourceBinding b) {
    final k7 = b.resource.targetedBlocking;
    if (k7 == null || k7.disabled || k7.values.isEmpty) return null;
    // The gate agent is FindAgent(the receiving chore agent's own name),
    // not the remapped scene agent; none (e.g. `default`) means no gate
    // (REPORT-blocking-movers §5.1).
    final names = b.resource.targetingNames;
    final gate = slice.agent(ai.agent.name);
    if (names != null && !names.values.isEmpty && gate != null) {
      final n = '${names.values.step(b.choreTime)}'.toLowerCase();
      final parent = parentSymbol(gate.name);
      _gateRead.putIfAbsent(lowerName(gate.name), () => parent);
      if (n != parent) return null;
    }
    final t = k7.transformAt(b.choreTime);
    return t == null ? null : _joint(t);
  }

  /// A walk path's value this frame (0x84f9b0), or null when it writes
  /// nothing. It reads the agent its `mAgentName` names in the scene — the
  /// chore agent's own name, not the remapped one (0x84fa02 → 0x498990).
  /// A path blocking resource (mFlags 0x800) is evaluated at its
  /// controller's time; any other at its parent controller's, the owning
  /// chore's (0x7e089b → 0x84edd0 → [CPBV+0xe8]+0x18).
  JointValue? _path(
    ChoreAgentInst ai,
    ResourceBinding b,
    PathBlockingControl p,
  ) {
    final own = ai.agent.name;
    final name = p.agent == own || p.agent == symbolOf(own) ? own : p.agent;
    final agent = slice.agent(name)?.name;
    if (agent == null) {
      problems.add('walk path of ${p.agent}: no such agent, no output');
      return null;
    }
    final world = pathWorld;
    final scene = slice.agent(agent)!.json;
    final List<double>? sceneQ = (scene['rotation'] as List?)
        ?.cast<num>()
        .map((x) => x.toDouble())
        .toList();
    const id = (rotation: [0.0, 0.0, 0.0, 1.0], translation: [0.0, 0.0, 0.0]);
    final (PathTransform, PathTransform)? node;
    if (world != null) {
      node = world.node(agent);
    } else {
      node = (id, id);
      if (parentSymbol(agent) != LocationInfo.rootNode) {
        problems.add(
          'walk path on attached $agent: no parent correction without '
          'pathWorld',
        );
      }
      if (p.keys.any((k) => k.focusAgent != null)) {
        problems.add('walk path focus agents of $agent need pathWorld');
      }
    }
    final v = p.evaluate(
      b.resource.flags & 0x800 != 0 ? b.time : b.choreTime,
      node: node,
      previous:
          world?.moverRotation(agent) ??
          _moverRotation[lowerName(agent)] ??
          sceneQ,
      dt: _pathDt,
      focus: world?.focus,
    );
    if (v == null) return null;
    final (:rotation, :translation) = v;
    return JointValue(
      Quaternion(rotation[0], rotation[1], rotation[2], rotation[3]),
      Vector3(translation[0], translation[1], translation[2]),
    );
  }

  /// Each agent's attachment as this engine last wrote it (its chores'
  /// `ChoreAgent::Attachment`s).
  final _locations = <String, LocationInfo>{};

  /// The parent symbols the targeted-blocking gate read this evaluation,
  /// by gate agent (lower-cased); see [_regate].
  final _gateRead = <String, String>{};

  /// This frame's chore-written attachment of a gate agent, read by the
  /// gate in place of the live one while [_regate] re-mixes its movers.
  final _gateOverride = <String, LocationInfo>{};

  /// `_moverRotation` of gated agents before this evaluation's [_finish].
  final _gateMoverRotation = <String, (List<double>?,)>{};

  /// The agent's attachment as the gate sees it: the live one, else this
  /// engine's chore attachments, else the scene data.
  LocationInfo? _gateLocation(String agent) =>
      _gateOverride[lowerName(agent)] ??
      locationOf?.call(agent) ??
      _locations[lowerName(agent)] ??
      LocationInfo.parse(slice.agentValue(agent, 'Scene: Location Info')) ??
      _manifestLocation(agent);

  /// The agent node's local transform for the gate: the live one when the
  /// host supplies it, else the scene's.
  JointValue _gateLocal(String agent) {
    if (nodeLocalOf?.call(agent) case final v?) return v;
    final j = slice.agent(agent)?.json ?? const {};
    final t = (j['translation'] as List?)?.cast<num>() ?? const [0, 0, 0];
    final q = (j['rotation'] as List?)?.cast<num>() ?? const [0, 0, 0, 1];
    return JointValue(
      Quaternion(
        q[0].toDouble(),
        q[1].toDouble(),
        q[2].toDouble(),
        q[3].toDouble(),
      ),
      Vector3(t[0].toDouble(), t[1].toDouble(), t[2].toDouble()),
    );
  }

  /// The agent's parent symbol for the targeted-blocking gate (0x9e4e90):
  /// 0 when it has no parent or every ancestor's node is at the identity,
  /// else crc64(parent node name + parent agent name) — the node name is
  /// the agent's for its root (also when the node names no bone of its
  /// skeleton), the bone's for a bone (INFERRED for bones).
  /// The identity test reads each node's live local transform (q exactly
  /// (0,0,0,1), |t|² < 1e-8; node+0x1c/+0x2c), so a parent a chore moved
  /// off the origin (templeHubNight's `dummy_shelterAttachments`, placed by
  /// its idle chore) counts as a parent though the scene file puts it at
  /// the identity.
  String parentSymbol(String agent) {
    final li = _gateLocation(agent);
    if (li == null || !li.attached) return LocationInfo.rootNode;
    // Identity ancestors (e.g. a group at the origin) count as no parent.
    var identity = true;
    for (var a = li.agent, depth = 0; depth < 16; depth++) {
      if (slice.agent(a) == null) break;
      final local = _gateLocal(a);
      final q = local.rotation, t = local.translation;
      if (t.length2 >= 1e-8 || q.x != 0 || q.y != 0 || q.z != 0 || q.w != 1) {
        identity = false;
        break;
      }
      final up = _gateLocation(a);
      if (up == null || !up.attached) break;
      // A bone parent's node holds the bone's pose (INFERRED non-identity).
      if (up.node != LocationInfo.rootNode &&
          up.node != symbolOf(up.agent) &&
          _boneName(up.agent, up.node) != null) {
        identity = false;
        break;
      }
      a = up.agent;
    }
    // The parent node is the bone whose Symbol is the node, else the agent's
    // root (0x6d8de0: a node the skeleton lacks keeps the root). The mine
    // carts' riders name a seat Symbol their carts' skeleton lacks, and
    // their resources' names track is crc64(cart + cart) (d9409ffd3e483e57
    // for obj_mineCartJesse) [LOCAL: adv_theNetherTrainTile chores]. A rider
    // on a real bone names crc64(bone + agent): Axel on obj_mineCart's
    // "root" (3cd30d731db4d3ed, Ep102 netherAxel_1), the bow on Jesse's
    // hand. Slice skeletons keep joints whose names the slicer doesn't know
    // as their 16-hex Symbol, so the CRC continues from that Symbol.
    final bone =
        li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        ? null
        : _boneName(li.agent, li.node);
    if (bone != null) identity = false;
    if (identity) return LocationInfo.rootNode;
    return symbolOfConcat(bone ?? li.agent, li.agent);
  }

  LocationInfo? _manifestLocation(String agent) {
    final a = slice.agent(agent);
    final to = a?.json['attachAgent'] as String?;
    if (to == null || to.isEmpty) return null;
    return LocationInfo(
      to,
      (a!.json['attachNode'] as String?) ?? LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [0, 0, 0],
    );
  }

  String? _boneName(String agent, String node) {
    final stem = slice.agent(agent)?.skeleton;
    final sk = stem == null ? null : slice.skeleton(stem);
    for (final j in sk?.joints ?? const <SkeletonJoint>[]) {
      // Joints the slice couldn't name are stored as their 16-hex Symbol
      // (prop skeletons: obj_mineCart's "root" is 632fd7a5765ba466).
      if (j.name == node || symbolOf(j.name) == node) return j.name;
    }
    return null;
  }

  /// T ∘ v: (T.q·v.q, T.q·v.t + T.t), Hamilton product (the BlockingValue's
  /// composition, 0x9e5110).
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

  /// A clip LocationInfo value with its agent name resolved through [ai]'s
  /// remap chain and the scene (0x569eec).
  Object? _resolveLocation(ChoreAgentInst ai, Object? v) {
    if (v is! Map) return v;
    final name = v['mAttachmentAgent'];
    if (name is! String || name.isEmpty) return v;
    final resolved = ai.inst.resolveAgent(name);
    return {...v, 'mAttachmentAgent': slice.agent(resolved)?.name ?? resolved};
  }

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
  }) {
    final l = ClipLayer(agent, anm, controller, mover: mover, owned: owned);
    clipLayers.add(l);
    controller.onRemoved.add(stopClipFn(controller));
    return l;
  }

  /// [stopClip] of [controller] as its stop callback (with its recipe).
  void Function() stopClipFn(Controller controller) => snapFn(
    () => stopClip(controller),
    'chore.stopClip',
    [this, controller],
  );

  void stopClip(Controller controller) =>
      clipLayers.removeWhere((l) => identical(l.controller, controller));

  /// [anm]'s clip for [agent]: its skeleton's, or the prop clip of a
  /// skeleton-less agent; null when the slice has none.
  Clip? clipFor(String agent, String anm) => _clipFor(agent, anm);

  /// [SliceIndex.clip] / [SliceIndex.propClip] results by skeleton and
  /// name as asked (the slice keeps every answer, null included, so this
  /// only skips its key building; perf).
  final _clips = <String, Map<String, Clip?>>{};
  final _propClips = <String, Clip?>{};

  Clip? _clip(String stem, String anm) {
    final m = _clips[stem] ??= {};
    final hit = m[anm];
    if (hit != null || m.containsKey(anm)) return hit;
    return m[anm] = slice.clip(stem, anm);
  }

  Clip? _propClip(String anm) {
    final hit = _propClips[anm];
    if (hit != null || _propClips.containsKey(anm)) return hit;
    return _propClips[anm] = slice.propClip(anm);
  }

  Clip? _clipFor(String agent, String anm) {
    final stem = slice.agent(agent)?.skeleton;
    return stem != null ? _clip(stem, anm) : _propClip(anm);
  }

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
  /// WalkAnimator's chore-valued forward (paused by Update 0x5fc2f0, timed by
  /// SetTime): DirectControl alone moves the player, at the clip's speed
  /// [ORACLE 2026-10-24, Ep103 SorenInterior, skM1_move_jesseWalkHoldAmulet].
  static bool _pausedChain(Controller c) {
    for (Controller? x = c; x != null; x = x.parent) {
      if (x.paused) return true;
    }
    return false;
  }

  static final _relativeNodeCrc = symbolOf('relativeNode');
  static bool _isRelativeNode(Control c) =>
      c.name == 'relativeNode' || c.crc == _relativeNodeCrc;

  /// A kind-4 value flagged 0x100000 (transient): the Mover's mixer +0x74,
  /// else +0x70 (Mover::AddController 0x7da840, 0x7da99a–0x7da9b4).
  static bool _isTransient(Control c) => c.flags & 0x100000 != 0;

  /// A chore-valued WalkAnimator forward's velocity (0x6ddbb0 → 0x6db7c0):
  /// the `relativeNode` mixer of [inst]'s agent instance whose chore agent
  /// is named [agent] (Symbol compare, so case-insensitive; the chore
  /// agent's own name, not the remapped one: 0x7dcd30), evaluated at the
  /// root controller's time with the root's contribution forced to 1
  /// (0x6db7f8, restored after). Null when no chore agent has that name or
  /// nothing drives its relativeNode. The translation only (the mixer
  /// output's additive part is not composed: S1's forward chores have none).
  Vector3? relativeVelocity(ChoreInst inst, String agent) {
    final key = agent.toLowerCase();
    for (final ai in inst.agents) {
      if (ai.agent.name.toLowerCase() != key) continue;
      inst.update();
      final rel = _relativeMix(ai, inst.controller);
      if (rel == null || !rel.hasMain) return null;
      final t = rel.main!.translation;
      return Vector3(t.x, t.y, t.z);
    }
    return null;
  }

  /// [ai]'s relativeNode mixer (0x7df970), weights taken under [root] as if
  /// its contribution were 1; nested chores enter under their resource.
  MixParts<JointValue>? _relativeMix(ChoreAgentInst ai, Controller root) {
    double weight(Controller c) {
      var w = 1.0;
      for (Controller? k = c; k != null && !identical(k, root); k = k.parent) {
        w *= k.ownContribution;
      }
      return w;
    }

    final out = <MixEntry<JointValue>>[];
    final agentDrops = ai.agent.flags & 1 != 0;
    final stem = slice.agent(ai.sceneAgent)?.skeleton;
    for (final b in ai.bindings) {
      final r = b.resource;
      if (agentDrops || r.flags & 1 != 0) continue;
      final w = weight(b.controller);
      if (w < 1e-5) continue;
      void add(Control c) {
        if (c.disabled || c.kind != _kindMover) return;
        if (!_isRelativeNode(c) && r.flags & 0x20000 == 0) return;
        final v = c.transformAt(b.time);
        if (v == null) return;
        out.add(
          jointEntry(
            _joint(v),
            priority: b.controller.priority,
            weight: w,
            additiveMix: b.additiveMix,
            additive: c.additive,
          ),
        );
      }

      if (r.kind == ResourceKind.animation && r.file != null) {
        final clip = stem != null ? _clip(stem, r.file!) : _propClip(r.file!);
        clip?.movers.forEach(add);
      }
      r.controls.values.forEach(add);
      if (b.nested case final n?) {
        for (final nai in n.agents) {
          final p = _relativeMix(nai, root);
          if (p == null) continue;
          addJointEntriesTo(
            p,
            out,
            priority: b.controller.priority,
            additiveMix: b.additiveMix,
          );
        }
      }
    }
    return out.isEmpty ? null : mixJointParts(out, const JointOps());
  }

  SkeletonData? _skeleton(String agent) {
    final stem = slice.agent(agent)?.skeleton;
    return stem == null ? null : slice.skeleton(stem);
  }

  String _name(Control c) {
    if (c.name != c.crc) _names[c.crc] = c.name;
    return c.crc;
  }

  /// Each agent's joints as SklNode::Update last stored them (the blended
  /// absolute value, before the additive layer, 0x68cd07), by lower-cased
  /// agent name.
  final _current = <String, _Current>{};

  /// The agent was destroyed: a new agent of that name starts at rest.
  void forgetAgent(String agent) {
    _current.remove(lowerName(agent));
    _last.removeWhere((k, _) => lowerName(k) == lowerName(agent));
    _moverRotation.remove(lowerName(agent));
    _privateHeld.remove(lowerName(agent));
  }

  /// The private look-at nodes of [agent] onto its [posed] joints: node
  /// `<host>:procedural look` sits between the host and its parent with a
  /// zero translation, so the host's local becomes (P·Q, P·T). The absolute
  /// pose (stage 0's source, bones only, 0x824e00) doesn't see it.
  void _applyPrivateLooks(
    String agent,
    _Parts? parts,
    void Function(int joint, JointValue Function(JointValue) f) update,
  ) {
    final key = lowerName(agent);
    final posted = parts?.private ?? const {};
    var held = _privateHeld[key];
    if (posted.isNotEmpty) {
      held ??= _privateHeld[key] = {};
      for (final MapEntry(key: j, value: mix) in posted.entries) {
        held[j] = finishMix(
          mix,
          held[j] ?? JointValue.identity(),
          const JointOps(),
        ).kept;
      }
    }
    if (held == null) return;
    for (final MapEntry(key: j, value: p) in held.entries) {
      final r = p.rotation;
      if (r.x == 0 && r.y == 0 && r.z == 0) continue;
      update(j, (v) => _compose(p, v));
    }
  }

  /// An agent's values of the frame ([evaluateValues]): its properties
  /// and Mover mixes, with its previous pose (an undriven agent's idle
  /// state as it stands).
  AgentState _finish(String agent, _Layer? layer) {
    final parts = layer?.parts();
    if (layer == null) {
      _valuesUndriven.add(agent);
      _heldByAgent.remove(agent);
      // Undriven again: every joint holds its current value, so the state
      // is the one the last undriven frame made (nothing wrote since).
      final c = _current[lowerName(agent)];
      if (c != null && identical(c._sk, _skeleton(agent)) && c.idle != null) {
        return c.idle!;
      }
    }
    final prev = _last[agent];
    final pose = prev?.pose ?? const <String, JointValue>{};
    final absolute = prev?.absolutePose ?? pose;
    final props = <String, Object?>{}, transient = <String, Object?>{};
    final mixed = parts?.props;
    if (mixed != null && mixed.isNotEmpty) {
      // forEach: no MapEntry per key (perf4).
      mixed.forEach((key, value) {
        if (!value.hasMain) return;
        if (key.startsWith(_textureMark)) {
          final colon = key.indexOf(':', _textureMark.length);
          final crc = key.substring(colon + 1);
          (textureValues[agent] ??= []).add(
            TextureValue(
              _Layer._textureNames[crc] ?? crc,
              int.parse(key.substring(_textureMark.length, colon)),
              value.main,
              value.coverage,
            ),
          );
          return;
        }
        if (key.endsWith(_transientMark)) {
          final crc = key.substring(0, key.length - _transientMark.length);
          transient[_names[crc] ?? crc] = value.main;
        } else {
          props[_names[key] ?? key] = value.main;
        }
      });
    }
    // Registered transient keys with no value this frame (no keys, or no
    // contribution): E keeps R's live value for them ([transientHeldOf]).
    _noteHeld(agent, parts?.heldSets, transient);
    return _withMovers(
      AgentState(pose, props, null, 0, null, absolute, transient),
      agent,
      parts,
    );
  }

  /// [v] with [pose] and [absolute].
  static AgentState _withPose(
    AgentState v,
    Map<String, JointValue> pose,
    Map<String, JointValue> absolute,
  ) => AgentState(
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

  /// The latest state with a pose, by agent ([_finishPose]).
  final _last = <String, AgentState>{};

  /// An agent's pose of the frame ([evaluatePoses]) over its values [v].
  AgentState _finishPose(String agent, _Layer? layer, AgentState v) {
    if (layer == null && identical(v, _current[lowerName(agent)]?.idle)) {
      return v;
    }
    final sk = _skeleton(agent);
    final parts = layer?.parts();
    final Map<String, JointValue> pose, absolute;
    _Current? unique;
    if (sk == null) {
      pose = <String, JointValue>{};
      absolute = <String, JointValue>{};
    } else if (sk.uniqueNames) {
      // SklNode::Update (0x68cf70): T += (v.T − T)·w from the current value,
      // so a joint no layer covers holds and a partly covered one blends
      // from where it was (REPORT-property-restore Q6b).
      final current = unique = _current.putIfAbsent(
        lowerName(agent),
        _Current.new,
      )..bind(sk);
      final values = current.values;
      final js = parts?.joints;
      final f = _frame;
      final n = sk.joints.length;
      // The pose lists too are the agent's own, two of each, the one the
      // latest state does not hold (as the values below; perf4: two new
      // lists per agent per frame).
      final posed = current.posedList(n), absolutes = current.absoluteList(n);
      for (var j = 0; j < n; j++) {
        final base = values[j] ?? sk.joints[j].rest;
        if (js == null || !js.has(j)) {
          posed[j] = absolutes[j] = values[j] = base;
          continue;
        }
        // The main mix once (finishMain), then the additive part (finishMix
        // is finishMain plus it). Out of the frame into the agent's own
        // values (_Current.mainA/B, posedA/B): the one of each pair the
        // latest state does not hold.
        f.mix(js, j);
        final main = _finishMainSlot(f, base);
        final keptMain = main < 0
            ? base
            : f.store(
                main,
                identical(base, current.mainA[j])
                    ? current.mainB[j]
                    : current.mainA[j],
              );
        if (f.hasAdditive) {
          final ops = sk.jointOps[j];
          posed[j] = f.store(
            f.applyAdditive(
              main < 0 ? f.load(base) : main,
              f.additive,
              ops.scale,
              ops.adjust,
            ),
            current.posedOut(j),
          );
        } else {
          posed[j] = keptMain;
        }
        absolutes[j] = keptMain;
        values[j] = keptMain;
      }
      _applyPrivateLooks(agent, parts, (j, f) => posed[j] = f(posed[j]));
      current
        ..lastPosed = posed
        ..lastAbsolute = absolutes;
      pose = _JointMap(sk, posed);
      absolute = _JointMap(sk, absolutes);
    } else {
      // The same by name (a skeleton with repeated joint names).
      final current = (_current.putIfAbsent(
        lowerName(agent),
        _Current.new,
      )..bind(null)).others;
      final p0 = <String, JointValue>{}, a0 = <String, JointValue>{};
      final js = parts?.joints;
      final f = _frame;
      for (final (j, joint) in sk.joints.indexed) {
        final base = current[joint.name] ?? joint.rest;
        if (js == null || !js.has(j)) {
          p0[joint.name] = a0[joint.name] = current[joint.name] = base;
          continue;
        }
        f.mix(js, j);
        final main = _finishMainSlot(f, base);
        final keptMain = main < 0 ? base : f.toValue(main);
        if (f.hasAdditive) {
          final ops = sk.jointOps[j];
          p0[joint.name] = f.toValue(
            f.applyAdditive(
              main < 0 ? f.load(base) : main,
              f.additive,
              ops.scale,
              ops.adjust,
            ),
          );
        } else {
          p0[joint.name] = keptMain;
        }
        a0[joint.name] = current[joint.name] = keptMain;
      }
      _applyPrivateLooks(agent, parts, (j, f) {
        final name = sk.joints[j].name;
        if (p0[name] case final v?) p0[name] = f(v);
      });
      pose = p0;
      absolute = a0;
    }
    final state = _withPose(v, pose, absolute);
    // An undriven pose over values a chore still drove is no idle state: a
    // chore killed between the two passes (Lua at the frame's script step,
    // after the values mixed) left its values in [v], transient keys
    // included, and the next undriven frame would apply them again (Ep107
    // BadlandsTownExcavated: Spider01's `Runtime: Visible` from
    // MobGroupTownCenterSpeedPotion showed it again the frame after the
    // kill hid it, run 20261101-181456 dump 5).
    unique?.idle = layer == null && _valuesUndriven.contains(agent)
        ? state
        : null;
    _last[agent] = state;
    return state;
  }

  /// [finishMain] of the frame's last mix over [base]: the slot of the
  /// blended absolute value, or −1 when it is [base] itself (no main).
  static int _finishMainSlot(JointFrame f, JointValue base) {
    if (!f.hasMain) return -1;
    if (f.coverage >= 1 - 1e-5) return f.main;
    return f.lerp(f.load(base), f.main, f.coverage);
  }

  /// [st] with the movers of [parts] (the Mover's mixers), updating the
  /// agent's mover rotation history.
  AgentState _withMovers(AgentState st, String agent, _Parts? parts) {
    final m = parts?.mover;
    final rel = parts?.relative;
    final tr = parts?.transient;
    final driven = m != null && m.hasMain;
    if (driven) {
      final q = m.main!.rotation;
      final mix = [q.x, q.y, q.z, q.w];
      final key = lowerName(agent);
      final prev = _moverRotation[key];
      if (_gateRead.containsKey(key)) _gateMoverRotation[key] ??= (prev,);
      _moverRotation[key] = prev == null || m.coverage >= 0.99999
          ? mix
          : qslerp(prev, mix, m.coverage);
    }
    // Kept out of the frame's arena.
    return AgentState(
      st.pose,
      st.properties,
      driven ? m.main!.kept : null,
      driven ? m.coverage : 0,
      m != null && m.hasAdditive ? m.additive!.kept : null,
      st.absolutePose,
      st.transientProperties,
      rel != null && rel.hasMain ? rel.main!.kept : null,
      rel != null && rel.hasMain ? rel.coverage : 0,
      tr != null && tr.hasMain ? tr.main!.kept : null,
      tr != null && tr.hasMain ? tr.coverage : 0,
      tr != null && tr.hasAdditive ? tr.additive!.kept : null,
    );
  }

  /// One agent instance's values (0x6ed1a0 → meta-op 3 per resource, 0x7df970
  /// per value), nested chores entering as mixers under their resource
  /// controller (0x6ede50 → 0x6ee2fb).
  /// [frame] is an outer resource's targeted-blocking T: it is composed onto
  /// every non-additive mover entry of this (nested) agent (REPORT-blocking-
  /// movers §2 S5).
  /// The transient (0x100000) kind-5 values of [ai]'s resources by key crc:
  /// AnimationManager::AddAnimation (0x95fae0, 0x95ffa5–0x960147) registers
  /// each at Play in map +0x44, a value with no keys included, whatever its
  /// block; values the resource drops (group include without the
  /// non-skeletal pref, 0x7e04f6; 0x400000 under mFlags & 1, 0x7df9b1) are
  /// left out. Fixed per instance.
  Set<String> _transientKeys(ChoreAgentInst ai) =>
      _transientKeysOf[ai] ??= () {
        final out = <String>{};
        final agentDrops = ai.agent.flags & 1 != 0;
        for (final b in ai.bindings) {
          final r = b.resource;
          if (r.groupInclude.isNotEmpty &&
              !groupFilterIncludesNonSkeleton &&
              ai.agent.flags & 2 == 0) {
            continue;
          }
          for (final c in r.controlList) {
            if (c.disabled ||
                c.kind != _kindProperty ||
                c.flags & 0x100000 == 0) {
              continue;
            }
            if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
              continue;
            }
            out.add(_name(c));
          }
        }
        return out;
      }();

  final _transientKeysOf = Expando<Set<String>>('transient keys');

  /// The kind-5 transient (0x100000) keys AddAnimation (0x95fae0) registers
  /// for [ai] when its chore plays, by name.
  Set<String> transientKeysOf(ChoreAgentInst ai) => _transientKeys(ai);

  static final _maskIdentity = JointValue.identity();

  /// Per skeleton joint, whether [clip]'s pose or additive layer (as bound,
  /// mirrored joints by name) animates it; cached per clip and skeleton.
  List<bool> _animatedJoints(
    Clip clip,
    SkeletonData sk,
    List<ClipJoint> pose,
    List<ClipJoint> add,
  ) => (_animatedOf[clip] ??= {})[sk] ??= () {
    final out = List<bool>.filled(sk.joints.length, false);
    for (final cj in [...pose, ...add]) {
      if (cj.joint >= 0 && cj.joint < out.length) out[cj.joint] = true;
    }
    return out;
  }();

  final _animatedOf = Expando<Map<SkeletonData, List<bool>>>('animated joints');

  /// The agent's registered transient keys with no value this frame, by
  /// name: AnimationManager::AddAnimation (0x95fae0) makes a node in map
  /// +0x44 for every kind-5 0x100000 value of the chore agent at Play, and
  /// while the mixed contribution is 0 step 16 writes R's live value into E
  /// (0x95ee97–0x95eede), so the E key stays and its removal at the chore's
  /// end fires the callbacks (REPORT-property-restore Q1–Q2). Valid until
  /// the next [evaluateValues].
  Set<String> transientHeldOf(String agent) =>
      _heldByAgent[agent] ?? const {};

  final _heldByAgent = <String, Set<String>>{};

  void _noteHeld(
    String agent,
    List<Set<String>>? sets,
    Map<String, Object?> transient,
  ) {
    Set<String>? held;
    if (sets != null) {
      for (final set in sets) {
        for (final crc in set) {
          final name = _names[crc] ?? crc;
          if (transient.containsKey(name)) continue;
          held ??= (_heldByAgent[agent]?..clear()) ?? {};
          held.add(name);
        }
      }
    }
    if (held == null) {
      _heldByAgent.remove(agent);
    } else {
      _heldByAgent[agent] = held;
    }
  }

  _Layer _gather(ChoreAgentInst ai, SkeletonData? sk, {JointValue? frame}) {
    final layer = _layer(sk);
    final stem = slice.agent(ai.sceneAgent)?.skeleton;
    // Kind-4 values of the resource (and nested mixes) are dropped on
    // mFlags & 1 of the resource (0x569bc7) or the receiving chore agent
    // (0x7df9b1).
    final agentDrops = ai.agent.flags & 1 != 0;
    if (_wantValues) {
      final hk = _transientKeys(ai);
      if (hk.isNotEmpty) (layer.heldSets ??= []).add(hk);
    }
    // The pose mixer's entries go in its own list order (_PoseOrder), the
    // other values in resource order: both halves at once take two loops.
    switch (_pass) {
      case _Pass.joints:
        _gatherLoop(
          ai,
          sk,
          frame,
          layer,
          stem,
          agentDrops,
          _poseOrder(ai, sk, stem),
        );
      case _Pass.nonJoints:
        _gatherLoop(ai, sk, frame, layer, stem, agentDrops, _indexOrder(ai));
      case _Pass.all:
        try {
          _pass = _Pass.joints;
          _gatherLoop(
            ai,
            sk,
            frame,
            layer,
            stem,
            agentDrops,
            _poseOrder(ai, sk, stem),
          );
          _pass = _Pass.nonJoints;
          _gatherLoop(ai, sk, frame, layer, stem, agentDrops, _indexOrder(ai));
        } finally {
          _pass = _Pass.all;
        }
    }
    return layer;
  }

  /// [ai]'s bindings in resource order.
  List<int> _indexOrder(ChoreAgentInst ai) {
    final n = ai.bindings.length;
    var o = _indexOrders.length > n ? _indexOrders[n] : null;
    if (o == null) {
      while (_indexOrders.length <= n) {
        _indexOrders.add(null);
      }
      o = _indexOrders[n] = List<int>.generate(n, (i) => i, growable: false);
    }
    return o;
  }

  final _indexOrders = <List<int>?>[];

  /// [ai]'s bindings in its pose mixer's order: the members of the
  /// ChoreAgentInst's SkeletonPose mixer (one per value kind, 0x7df970 →
  /// map +0x60) as the mixer lists them, then the rest in resource order.
  ///
  /// The exe's mixer keeps an active and an inactive list (0x6b3710): a new
  /// entry goes to the head of the inactive list (0x6b3fbb–0x6b3fdc), and a
  /// contribution crossing 1e-5 (0x6b38e0), an additiveMix crossing 1
  /// (0x6b3950) or an add marks it dirty. Its next mix rebuilds: the
  /// active list, then the inactive one, walked in order; a disabled entry
  /// or one whose controller contribution is under 1e-5 goes to the head
  /// of the inactive list, the others are sorted in by priority, highest
  /// first, after the ones already there with the same priority (0x6b3680).
  /// So among equal priorities the order is when each became active, and
  /// the resources a chore adds at once go in reverse resource order. The
  /// order is what the additive layers of one priority are composed in
  /// (0x9ed610): Ep105 cs_freeFalling_8, Isa's lookRight (resource 31)
  /// goes under her two lookUpNoEyes (28, 30) [ORACLE 2026-10-29].
  List<int> _poseOrder(ChoreAgentInst ai, SkeletonData? sk, String? stem) {
    final bindings = ai.bindings;
    var po = ai.poseOrder as _PoseOrder?;
    if (po == null || po.member.length != bindings.length) {
      final member = [for (final b in bindings) _isPoseMember(b, sk, stem)];
      final old = po;
      po = _PoseOrder(member);
      if (old != null) {
        // Bindings added since (none in S1's chores): the kept ones keep
        // their places, the new ones are added.
        po.active.addAll(old.active.where((i) => i < member.length));
        po.inactive.addAll(old.inactive.where((i) => i < member.length));
        for (var i = 0; i < old.member.length && i < member.length; i++) {
          po.wasActive[i] = old.wasActive[i];
          po.wasMasking[i] = old.wasMasking[i];
        }
      }
      for (var i = old?.member.length ?? 0; i < member.length; i++) {
        if (member[i]) po.inactive.insert(0, i);
      }
      ai.poseOrder = po;
    }
    // The crossings since the last mix.
    for (var i = 0; i < bindings.length; i++) {
      if (!po.member[i]) continue;
      final b = bindings[i];
      final active = b.controller.ownContribution >= 1e-5;
      final masking = b.additiveMix < 1;
      if (active != po.wasActive[i] || masking != po.wasMasking[i]) {
        po.dirty = true;
        po.wasActive[i] = active;
        po.wasMasking[i] = masking;
      }
    }
    if (po.dirty) {
      po.dirty = false;
      final work = [...po.active, ...po.inactive];
      po.active.clear();
      po.inactive.clear();
      for (final i in work) {
        final b = bindings[i];
        if (b.controller.ownContribution < 1e-5) {
          po.inactive.insert(0, i);
          continue;
        }
        final p = b.controller.priority;
        var k = 0;
        while (k < po.active.length &&
            bindings[po.active[k]].controller.priority >= p) {
          k++;
        }
        po.active.insert(k, i);
      }
      po.order = [
        ...po.active,
        for (var i = 0; i < bindings.length; i++)
          if (!po.member[i]) i,
      ];
    }
    return po.order;
  }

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
    po.order = r.ints();
    po.dirty = r.boolean();
    return po;
  }

  /// Whether [b] makes an entry in its ChoreAgentInst's SkeletonPose mixer
  /// (0x7df970 kind 8): a clip with joint values for the skeleton, a lip
  /// sync, a look-at, a nested chore or SkeletonPose values, unless its
  /// group mask leaves it no bone (REPORT-chores: not added at all).
  bool _isPoseMember(ResourceBinding b, SkeletonData? sk, String? stem) {
    if (sk == null) return false;
    final r = b.resource;
    if (_groupMask(r.groupInclude, sk).drop) return false;
    if (r.poses.isNotEmpty) return true;
    Clip? clip;
    switch (r.kind) {
      case ResourceKind.animation:
        if (stem != null && r.file != null) clip = _clip(stem, r.file!);
      case ResourceKind.languageRes:
        if (r.flags & 0x402 != 0 || stem == null) return false;
        final line = slice.line(r.nameCrc);
        if (line != null) clip = slice.clip(stem, '${line.clip}.anm');
      case ResourceKind.lookAt:
        return true;
      case ResourceKind.chore:
        return b.nested != null;
      default:
        return false;
    }
    if (clip == null) return false;
    final (pose, add) = clip.bind(sk, sk.indexOf);
    return pose.isNotEmpty || add.isNotEmpty;
  }

  /// [_gather]'s binding loop over [order] (binding indices), for the
  /// values [_pass] asks for.
  void _gatherLoop(
    ChoreAgentInst ai,
    SkeletonData? sk,
    JointValue? frame,
    _Layer layer,
    String? stem,
    bool agentDrops,
    List<int> order,
  ) {
    final f = _frame, jl = layer.joints;
    // Indexed, and no per-binding closures (perf4: each allocated a
    // context and a closure per binding per frame).
    final bindings = ai.bindings;
    for (var oi = 0; oi < order.length; oi++) {
      final b = bindings[order[oi]];
      // A resource whose chore has not updated it yet (played after this
      // frame's chore update, e.g. a WalkAnimator idle a key callback
      // starts) adds nothing: its curves aren't on its controller, whose
      // defaults (contribution 1, time 0) would pose every bone it keys
      // [ORACLE 2026-11-02, Wine oracle, ep107d: Ep107 Town Excavated Dawn,
      // the townpeople_01 idle the cutscenes start on Townsperson02 never
      // puts petra_headGesture_rollEyes' eye-socket keys (contribution 0
      // until 5.18 s) on her; the port mixed them at 1 in the play frame and
      // the bones held them, her irises below the whites].
      if (!b.updated) continue;
      final w = b.contribution;
      if (w < 1e-5) continue;
      final r = b.resource;
      final rc = b.controller;
      // The targeted-blocking frame wraps movers only (values pass).
      final target = _wantValues ? _target(ai, b) : null;
      // A non-additive mover value: T (this resource's), then the outer
      // frame ([_framed]).
      final gm = _groupMask(r.groupInclude, sk);
      // Non-skeletal values under a non-empty include are kept when the pref
      // is on or the receiving chore agent has mFlags & 2 (0x7e04f6).
      final dropProps =
          r.groupInclude.isNotEmpty &&
          !groupFilterIncludesNonSkeleton &&
          ai.agent.flags & 2 == 0;
      Clip? clip;
      switch (r.kind) {
        case ResourceKind.animation:
          if (stem != null && r.file != null) {
            clip = _clip(stem, r.file!);
            if (clip == null) problems.add('no clip ${r.file} for $stem');
          } else if (r.file != null) {
            // A skeleton-less agent's prop clip (sidecar only).
            clip = _propClip(r.file!);
            if (clip == null) {
              problems.add('no prop clip ${r.file} for ${ai.sceneAgent}');
            }
          }
        case ResourceKind.languageRes:
          final line = slice.line(r.nameCrc);
          // Resource mFlags & 0x2 / 0x400 skip the lip-sync (0x627054).
          if (r.flags & 0x402 != 0) break;
          if (line == null) {
            problems.add('no voice line ${r.nameCrc}');
          } else if (stem != null) {
            clip = slice.clip(stem, '${line.clip}.anm');
            if (clip == null) problems.add('no lipsync ${line.clip} for $stem');
          }
        case ResourceKind.lookAt:
          final la = b.lookAt;
          // A pose mixer value: solved with the poses (evaluatePoses).
          if (la == null || !_wantJoints) break;
          final spec = la.spec ??= LookAtSpec.read(r.properties, [
            for (final p in r.propertyParents) slice.prop(p) ?? const {},
          ]);
          if (spec.rotateHostNode &&
              !spec.usePrivateNode &&
              spec.targetAgent.isNotEmpty) {
            problems.add(
              'look-at on ${ai.sceneAgent}: Rotate Host Node without Use '
              'Private Node (the host joint value, 0x829775) is not '
              'supported; only its axis chores play',
            );
          }
          final solved = _solveLookAt(ai, sk, la, spec);
          // Rotate Host Node with Use Private Node (AddToChoreInst
          // 0x825a94): a Procedural_LookAt_Value on the private node,
          // qY(yawC)·qX(−pitchC) when Solve succeeds, else identity
          // (0x82959f). Without a world (no input) nothing is posted.
          if (spec.rotateHostNode &&
              spec.usePrivateNode &&
              lookAtInput != null &&
              sk != null) {
            final j = _hostIndex(sk, spec.hostNode);
            if (j != null) {
              final q = solved && la.last != null
                  ? lookAtHostRotation(la.last!)
                  : const [0.0, 0.0, 0.0, 1.0];
              layer.private
                  .putIfAbsent(j, () => [])
                  .add(
                    jointEntry(
                      JointValue(
                        Quaternion(q[0], q[1], q[2], q[3]),
                        Vector3.zero(),
                      ),
                      priority: rc.priority,
                      weight: w,
                    ),
                  );
            }
          }
          // Until a first solution the layer stays out (a target-less
          // look-at has no effect).
          if (la.last == null) break;
          // The value is a SkeletonPose value: only the axis chores' joints
          // reach the agent (0x8247d0), as additive entries at this
          // resource's priority and mask.
          for (final axis in [la.x, la.y]) {
            if (axis == null) continue;
            final (ci, _) = axis;
            ci.update();
            for (final nai in ci.agents) {
              layer.addParts(
                _gather(nai, sk, frame: frame).parts(),
                priority: rc.priority,
                mask: gm,
                maskScale: w,
                dropMover: true,
                dropProps: true,
                additiveMix: b.additiveMix,
              );
            }
          }
          for (final (src, fr) in [
            (la.xSource, la.xFraction),
            (la.ySource, la.yFraction),
          ]) {
            final anim = src?.anim;
            if (anim == null || stem == null || sk == null || gm.drop) continue;
            final ac = _clip(stem, anim);
            if (ac == null) {
              problems.add('no look-at axis clip $anim for $stem');
              continue;
            }
            final (acPose, acAdd) = ac.bind(sk, sk.indexOf);
            for (var k = 0; k < 2; k++) {
              final additive = k == 1;
              for (final cj in additive ? acAdd : acPose) {
                final j = cj.joint;
                final mw = gm.weights?[j] ?? 1;
                if (mw <= 0) continue;
                final ew = w * mw;
                f.add(
                  jl,
                  j,
                  ac.sampleJointSlot(cj, fr * ac.length, additive, f),
                  rc.priority,
                  ew,
                  b.additiveMix,
                  additive,
                  ew,
                );
              }
            }
          }
        case ResourceKind.chore:
          final n = b.nested;
          if (n != null) {
            final masks = _wantJoints &&
                sk != null &&
                !gm.drop &&
                b.additiveMix < 1 - 1e-6;
            final covered = masks ? <JointLayer>[] : null;
            for (final nai in n.agents) {
              final parts = _gather(
                nai,
                sk,
                frame: _composeOrNull(frame, target),
              ).parts();
              covered?.add(parts.joints);
              layer.addParts(
                parts,
                priority: rc.priority,
                mask: gm,
                // The nested mixer's entry masks lower additive layers at its
                // resource controller's contribution (0x9ed610 w): a fading
                // nested chore lets the look-at under it through as it fades
                // [ORACLE 2026-10-24: Ep102 cs_potionOfSwiftness_3, Gabriel's
                // head turns to his look-at target as the sword lunge fades].
                maskScale: w,
                dropMover: r.flags & 1 != 0 || agentDrops,
                dropProps: dropProps,
                // The nested chore's 0x400000 values (clip Location Info)
                // go with its movers (0x7df9b1): skM5_action_reubenRides
                // OnHorseExcited's attach to "Horse" under the biome
                // montage's mFlags-1 resource.
                dropLocation: r.flags & 1 != 0 || agentDrops,
                additiveMix: b.additiveMix,
              );
            }
            // A nested chore whose `additive` curve is above 0 masks the
            // lower groups' additive layers on every bone its group mask
            // reaches, as a clip resource does, not only on the bones its
            // own values animate: the bones they don't cover get an
            // additive identity entry carrying the mask (mask · ctrl
            // contribution, 0x9ed610). [ORACLE 2026-11-01, Wine oracle,
            // Ep107 BadlandsTownConstruct: under struggle_yankHeartSecond
            // Time_3's `jesse_eyes_lookAtsOff.chore` (additive 1, a face
            // clip only) killing jesse_eyes_default changes no bone of
            // Jesse (head, heel, wrist equal to 1e-6); the port let the
            // head look-at's whole-body noMask axis clips through on every
            // other bone and his feet jumped as the look-at swung (run
            // 20261101-181456 dump 12).]
            if (covered != null) {
              final weights = gm.weights;
              final am = b.additiveMix;
              for (var j = 0; j < sk!.joints.length; j++) {
                if (covered.any((c) => c.has(j))) continue;
                final mw = weights?[j] ?? 1;
                if (mw < 1e-5) continue;
                final f = _frame;
                f.add(
                  layer.joints,
                  j,
                  f.load(_maskIdentity),
                  rc.priority,
                  mw,
                  am,
                  true,
                  mw * w,
                );
              }
            }
          }
        default:
      }
      if (clip != null) {
        // Resource mFlags & 0x10000 mirrors the clip's skeletal values
        // (controller bit 27, 0x6ed34e; read by 0x843910 / 0x83c6a0): each
        // joint's value goes to its mMirrorBoneIndex joint, reflected in
        // stored space; the bone mask applies at that joint (0x843600).
        final mirror = r.flags & 0x10000 != 0 ? sk?.mirror : null;
        if (r.flags & 0x10000 != 0 && sk != null && mirror == null) {
          problems.add(
            'mirrored resource ${r.file ?? r.nameCrc} played unmirrored',
          );
        }
        if (_wantJoints && !gm.drop && sk != null) {
          final (clipPose, clipAdd) = clip.bind(sk, sk.indexOf);
          final weights = gm.weights;
          final t = b.time, pri = rc.priority, am = b.additiveMix;
          for (var k = 0; k < 2; k++) {
            final additive = k == 1;
            final cjs = additive ? clipAdd : clipPose;
            for (var i = 0; i < cjs.length; i++) {
              final cj = cjs[i];
              var j = cj.joint;
              final int slot;
              if (mirror != null && cj.mirrors) {
                j = mirror[j];
                // −1: no mirror bone in this skeleton, the value is dropped.
                if (j < 0 || j >= sk.joints.length) continue;
                final v = clip.sampleMirrored(
                  cj.name,
                  sk.joints[j].name,
                  t,
                  additive: additive,
                );
                if (v == null) continue;
                final mw = weights?[j] ?? 1;
                if (mw <= 0) continue;
                slot = f.load(v);
              } else {
                final mw = weights?[j] ?? 1;
                if (mw <= 0) continue;
                slot = clip.sampleJointSlot(cj, t, additive, f);
              }
              final ew = w * (weights?[j] ?? 1);
              f.add(jl, j, slot, pri, ew, am, additive, ew);
            }
          }
          // A resource whose `additive` curve is above 0 masks the lower
          // groups' additive layers on every bone its group mask reaches,
          // not only on the bones its clip animates: the mask's w[bone] is
          // the bone mask · contribution · wParent (0x9e7da6–0x9e7dcc,
          // 0x9ed610). [ORACLE 2026-10-28, VM 3, Ep105 use_reggie_5: Reggie's
          // face-only style idle skM1_idle_reggieSurpriseA (petra_face_
          // moodSurpriseA.anm, additive 1) hides the guards idle's
          // skM1_mineCraftGMStandA_handToChinThinking_add on his arm; killing
          // it raises the hand to his chin.] The bones the clip lacks get an
          // additive identity entry that only carries the mask.
          if (am < 1 - 1e-6 && w >= 1e-5) {
            final animated = _animatedJoints(clip, sk, clipPose, clipAdd);
            for (var j = 0; j < sk.joints.length; j++) {
              if (animated[j]) continue;
              final mw = weights?[j] ?? 1;
              if (mw <= 0) continue;
              final ew = w * mw;
              f.add(jl, j, f.load(_maskIdentity), pri, ew, am, true, ew);
            }
          }
        }
        if (_wantValues && !dropProps) {
          final cs = clip.propertyList;
          for (var ci = 0; ci < cs.length; ci++) {
            final c = cs[ci];
            if (c.disabled || c.kind != _kindProperty) continue;
            // Resource or chore-agent mFlags & 1 drops the values flagged
            // 0x400000 (clip `Scene: Location Info` keys) with the kind-4
            // ones (0x569bcd, 0x7df9b1): the biome montage riders' idle
            // clips key an attach to "skM5_horse", which their resources
            // (mFlags 1) never apply.
            if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
              continue;
            }
            layer.prop(
              _name(c),
              c,
              b.time,
              rc.priority,
              w,
              b.additiveMix,
              // 0x400000: each LocationInfo key's agent name resolves up the
              // remap chain (0x569eec, REPORT-attachments §3.4).
              engine: this,
              resolveIn: c.flags & 0x400000 != 0 ? ai : null,
            );
          }
        }
        // Clip movers reach the Mover unless the resource or the chore agent
        // has mFlags & 1. Additive ones are composed onto the anchor;
        // non-additive ones are absolute in the parent's space, wrapped by
        // the resource's targeted-blocking T when it applies (T ∘ clip,
        // BlockingValue 0x9e5110), with the clip's weight.
        if (_wantValues && r.flags & 1 == 0 && !agentDrops) {
          for (final c in clip.movers) {
            if (c.disabled || c.kind != _kindMover) continue;
            // relativeNode (or any kind-4 value of a relative resource) is
            // the Mover's velocity, never absolute (0x7da840). A paused
            // controller pushes nothing (see [_pausedChain]).
            if (_isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (_pausedChain(rc)) continue;
              if (c.transformAt(b.time) case final v?) {
                layer.relative.add(
                  jointEntry(
                    _joint(v),
                    priority: rc.priority,
                    weight: w,
                    additiveMix: b.additiveMix,
                    additive: c.additive,
                  ),
                );
              }
              continue;
            }
            final to = _isTransient(c) ? layer.transient : layer.mover;
            if (!c.additive) {
              if (c.transformAt(b.time) case final v?) {
                to.add(
                  jointEntry(
                    _framed(frame, target, _joint(v)),
                    priority: rc.priority,
                    weight: w,
                  ),
                );
              }
              continue;
            }
            if (c.transformAt(b.time) case final v?) {
              to.add(
                jointEntry(
                  _joint(v),
                  priority: rc.priority,
                  weight: w,
                  additiveMix: b.additiveMix,
                  additive: true,
                ),
              );
            }
          }
        }
      }
      // The control animation's own values (meta-op 3 on it, 0x6ed706),
      // routed by value kind (0x7df970): kind 4 is the mover, kind 5 a
      // property; Time/contribution/additive, kind-7 targeted absoluteNode and
      // audio parameters (33+) never reach the agent; disabled values are
      // parked (0x6b3710).
      final cs = _wantValues ? r.controlList : const <Control>[];
      for (var ci = 0; ci < cs.length; ci++) {
        final c = cs[ci];
        if (c.disabled || c.values.isEmpty) continue;
        switch (c.kind) {
          case _kindMover:
            // Resource or chore-agent mFlags & 1 drops kind 4 (0x569bc7,
            // 0x7df9b1).
            if (agentDrops || r.flags & 1 != 0) break;
            // A relative resource's kind-4 values (controller 0x10000000,
            // from mFlags & 0x20000) and relativeNode go to the Mover's
            // velocity mixer +0x78 (0x7da840).
            if (_isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (_pausedChain(rc)) break;
              if (c.transformAt(b.time) case final v?) {
                layer.relative.add(
                  jointEntry(
                    _joint(v),
                    priority: rc.priority,
                    weight: w,
                    additiveMix: b.additiveMix,
                    additive: c.additive,
                  ),
                );
              }
              break;
            }
            // Flag 0x100000: the transient mixer +0x74 (0x7da99a).
            if (c.transformAt(b.time) case final v?) {
              (_isTransient(c) ? layer.transient : layer.mover).add(
                jointEntry(
                  _framed(frame, target, _joint(v)),
                  priority: rc.priority,
                  weight: w,
                ),
              );
            }
          case >= _kindTextureFirst && <= _kindTextureLast:
            // AddAnimation passes them on when the agent has a render
            // object (0x95fe95–0x95fec0), whatever the resource's flags.
            layer.texture(c, b.time, rc.priority, w, b.additiveMix);
          case _kindProperty when !dropProps:
            // mFlags & 1 drops 0x400000 values too (0x569bcd, 0x7df9b1).
            if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
              break;
            }
            // A control-animation LocationInfo key flagged 0x400000 names
            // its agent through the remap chain too, as a clip's does (the
            // flag is the value's): CombatZombieAI's skM1_action_zombieDies
            // keys fx_smokePuffDeathEmitter to "default", the dying zombie.
            layer.prop(
              _name(c),
              c,
              b.time,
              rc.priority,
              w,
              b.additiveMix,
              engine: this,
              resolveIn: c.flags & 0x400000 != 0 ? ai : null,
            );
          default:
        }
      }
      // CompressedPathBlockingValues (kind 4 `pathDistanceNode`, the
      // editor's walk paths): their own per-name mixer, which meets the
      // absoluteNode mixer in the Mover at the chore's priority (0x7da8a6).
      // Dropped with the other kind-4 values on resource or chore-agent
      // mFlags & 1 (0x569bc7, 0x7df9b1); never wrapped by targeted blocking
      // (0x7e07b2 wraps absoluteNode only). Parked when disabled (0x6b3710).
      if (_wantValues && r.flags & 1 == 0 && !agentDrops) {
        for (final p in r.paths) {
          if (p.disabled || p.isEmpty) continue;
          final v = _path(ai, b, p);
          if (v == null) continue;
          // Flag 0x100000 routes it to the transient mixer (0x7da99a; no
          // S1 walk path has it).
          (p.flags & 0x100000 != 0 ? layer.transient : layer.path).add(
            jointEntry(v, priority: rc.priority, weight: w),
          );
        }
      }
      // Kind-8 SkeletonPoseValues (the chore editor's bone poses on blocking
      // resources): evaluated at the resource time (0x83c6a0), each bone
      // into the skeleton pose mixer like a clip's pose value, at this
      // resource's priority and contribution × group mask (0x7df970 kind 8
      // → 0x690db0 → 0x68e030). Bones the skeleton lacks are skipped
      // (index −1, 0x83c37c). A mirrored resource (mFlags & 0x10000; none
      // in S1) maps each bone to its mMirrorBoneIndex joint and reflects
      // the stored value (0x83c200, 0x83c310).
      if (_wantJoints && sk != null && !gm.drop) {
        for (final p in r.poses) {
          if (p.disabled) continue;
          final mirror = r.flags & 0x10000 != 0 ? sk.mirror : null;
          if (r.flags & 0x10000 != 0 && mirror == null) {
            problems.add(
              'mirrored SkeletonPose ${r.nameCrc} played unmirrored',
            );
          }
          final vals = p.sample(b.time);
          if (vals == null) continue;
          for (final (i, bone) in p.bones.indexed) {
            var j = sk.indexOfSymbol(bone.crc);
            if (j == null) continue;
            var homogeneous = bone.homogeneous;
            if (mirror != null) {
              j = mirror[j];
              if (j < 0 || j >= sk.joints.length) continue;
              // SetHomogeneous goes by bone name (0x690db0), so the joint
              // written takes the flag of the entry naming it, if any.
              // (A loop, not `every` with a closure: one capturing [sk]
              // made every call of this method allocate a context; perf4.)
              homogeneous = true;
              for (final o in p.bones) {
                if (!o.homogeneous && sk.indexOfSymbol(o.crc) == j) {
                  homogeneous = false;
                  break;
                }
              }
            }
            final mw = gm.weights?[j] ?? 1;
            if (mw <= 0) continue;
            final v = vals[i];
            var q = Quaternion(
              v.rotation[0],
              v.rotation[1],
              v.rotation[2],
              v.rotation[3],
            );
            var ts = Vector3(
              v.translation[0],
              v.translation[1],
              v.translation[2],
            );
            if (mirror != null) {
              final m = mirrorStored(JointValue(q, ts));
              q = m.rotation;
              ts = m.translation;
            }
            final JointValue jv;
            if (p.additive) {
              // Stored-space delta: JointOps scales and applies it
              // (0x83c310 additive branch, 0x68c960).
              jv = JointValue(q, ts);
            } else if (homogeneous) {
              // localT = R·(S·Ts), localQ = Qs (0x68cf70; visual.md).
              final ops = sk.jointOps[j];
              final t = ts * ops.scale;
              jv = JointValue(
                q,
                ops.adjust == null ? t : JointOps.rotate(ops.adjust!, t),
              );
            } else {
              // Non-homogeneous: T = A ⊙ Ts (0x68c790 h = false); no S1
              // chore bone (337/337 carry 0x200).
              final a = sk.joints[j].animTranslationScale;
              jv = JointValue(q, Vector3(ts.x * a.x, ts.y * a.y, ts.z * a.z));
            }
            f.add(
              jl,
              j,
              f.load(jv),
              rc.priority,
              w * mw,
              b.additiveMix,
              p.additive,
              w * mw,
            );
          }
        }
      }
    }
  }

  /// A non-additive mover value through the resource's targeted-blocking
  /// T, then the outer frame: `_compose(frame, _compose(target, v))`.
  static JointValue _framed(
    JointValue? frame,
    JointValue? target,
    JointValue v,
  ) => _compose(frame, _compose(target, v));

  static JointValue _joint(Trs t) => JointValue(
    Quaternion(t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]),
    Vector3(t.translation[0], t.translation[1], t.translation[2]),
  );

  /// Voice, sound and snapshot resource events.
  ///
  /// A LanguageRes's window is its Subtitle's (the Subtitle periodic,
  /// 0x6d9fe0): it starts when the resource controller's contribution rises
  /// above 0 and ends when it falls to 0 again (or the chore stops); its time
  /// plays no part, so a `Time` track that runs back while the contribution
  /// holds starts nothing.
  ///
  /// Sound and snapshot resources follow the exe's block watcher (0x7b1650),
  /// as the audio bridge does: a channel starts when the chore's time enters
  /// one of the resource's `mBlocks` with the chore's contribution above 0,
  /// once per block, and is stopped when the time is back before that block,
  /// when the chore is paused outside it, or (a snapshot) past its end, or
  /// when the chore stops. Neither the resource's own time nor its
  /// contribution start anything: Ep101 `env_townFairHall_cs_kickedOut_1`'s
  /// cut 2 keys `WLA_HallCrowd_applause_4`'s `Time` from 1 back to 0 and its
  /// contribution from 1 to 0 between its two blocks, and the old rule
  /// (restart when the resource time falls) restarted it every frame for
  /// 38 s. A chore played backwards (ControllerSetTimeScale −1: the bow draw
  /// released early, WeaponRanged's AttackRelease) runs back through the
  /// block it is in without entering it.
  void _emitEvents() {
    final seen = _seen..clear();
    void walk(ChoreInst root, ChoreInst ci) {
      // Indexed loops rather than ci.bindings' expand iterator (perf).
      for (var i = 0; i < ci.agents.length; i++) {
        final bs = ci.agents[i].bindings;
        for (var bi = 0; bi < bs.length; bi++) {
          final b = bs[bi];
          // A nested chore is watched once its resource in the parent has
          // been updated (the bridge's rule, harness 2026-10-24).
          if (b.nested case final n? when b.updated) walk(root, n);
          final k = b.resource.kind;
          if (k == ResourceKind.languageRes) {
            seen.add(b);
            final on = b.contribution > 0;
            final prev = _active[b];
            if (prev != null && !on) {
              _end(b, prev.$1);
              _active.remove(b);
            } else if (on && prev == null) {
              _start(b, ci, root);
              _active[b] = (root, b.time);
            }
          } else if (k == ResourceKind.soundEvent ||
              k == ResourceKind.soundSnapshot) {
            if (!b.resource.enabled) continue;
            seen.add(b);
            _watchBlocks(b, ci, root, k == ResourceKind.soundSnapshot);
          }
        }
      }
    }

    for (final r in _roots) {
      walk(r, r);
    }
    final ended = _ended..clear();
    for (final b in _active.keys) {
      if (!seen.contains(b)) ended.add(b);
    }
    for (final b in ended) {
      _end(b, _active[b]!.$1);
      _active.remove(b);
    }
    ended.clear();
    for (final b in _triggered.keys) {
      if (!seen.contains(b)) ended.add(b);
    }
    for (final b in ended) {
      _stopBlocks(b);
    }
  }

  /// One frame of the block watcher (0x7b1650) for sound resource [b] of
  /// chore instance [ci] (the bridge's `_updateChoreSounds`).
  void _watchBlocks(
    ResourceBinding b,
    ChoreInst ci,
    ChoreInst root,
    bool snapshot,
  ) {
    final c = ci.controller;
    if (!b.controller.active) {
      _stopBlocks(b);
      return;
    }
    // At a bound scene time scale ≤ 0.01 the watcher does nothing.
    if (c.sceneScale <= 0.01) return;
    final t = c.time;
    final blocks = b.resource.blocks;
    var on = _triggered[b];
    for (var i = 0; i < blocks.length; i++) {
      final (s, e) = blocks[i];
      if (s <= t && t < e && c.contribution > 0) {
        if (on == null || !on.contains(i)) {
          (on ??= _triggered[b] = <int>{}).add(i);
          _start(b, ci, root);
        }
      } else if (on != null &&
          on.contains(i) &&
          (s > t || c.paused || (snapshot && t > e))) {
        on.remove(i);
        _end(b, root);
      }
    }
    if (on != null && on.isEmpty) _triggered.remove(b);
  }

  /// [b]'s started blocks all end (its chore stopped or let it go).
  void _stopBlocks(ResourceBinding b) {
    final on = _triggered.remove(b);
    if (on == null) return;
    final root = _rootOf(b.agentInst.inst);
    for (var i = 0; i < on.length; i++) {
      _end(b, root);
    }
  }

  static ChoreInst _rootOf(ChoreInst ci) {
    var r = ci;
    while (r.parent != null) {
      r = r.parent!;
    }
    return r;
  }

  void _start(ResourceBinding b, ChoreInst ci, ChoreInst root) => _events.add(
    ResourceStarted(
      b,
      ci.data.name,
      b.agentInst.sceneAgent,
      b.resource.nameCrc,
      b.resource.kind,
      root.controller.time,
      b.time,
    ),
  );

  // _emitEvents' scratch, reused each frame (perf).
  final _seen = <ResourceBinding>{};
  final _ended = <ResourceBinding>[];

  /// Sound resources' started blocks (indices into `mBlocks`).
  final _triggered = <ResourceBinding, Set<int>>{};

  void _end(ResourceBinding b, ChoreInst root) => _events.add(
    ResourceEnded(
      b,
      b.agentInst.inst.data.name,
      b.agentInst.sceneAgent,
      b.resource.nameCrc,
      b.resource.kind,
      root.controller.time,
      b.time,
    ),
  );
}

/// The mixing-key suffix of a transient (0x100000) property value.
const _transientMark = '#transient';

/// The mixing-key prefix of a texture-instance value (kinds 0x10–0x1f):
/// `<prefix><kind>:<texture name crc>`. They mix in the render object's own
/// mixers, never in the property sets.
const _textureMark = '#texture:';

/// `Scene: Location Info`'s Symbol: the only property S1's 0x400000 values
/// key (REPORT-attachments §3.4 census), dropped with the movers.
final _locationKey = symbolOf('Scene: Location Info');

/// Mixer inputs for one agent at one level: per joint, per property (by
/// Symbol), and the mover.
/// [ChoreEngine._gather]'s pass: every value, or the frame's two halves.
enum _Pass { all, nonJoints, joints }

/// One ChoreAgentInst's SkeletonPose mixer lists ([ChoreEngine._poseOrder]):
/// binding indices, the active list priority-sorted, the inactive list
/// head first.
class _PoseOrder {
  _PoseOrder(this.member)
    : wasActive = List<bool>.filled(member.length, false),
      wasMasking = List<bool>.filled(member.length, false);

  final List<bool> member;
  final List<bool> wasActive, wasMasking;
  final active = <int>[], inactive = <int>[];
  List<int> order = const [];
  bool dirty = true;
}

class _Layer {
  /// [joints]: the joint entries, in [frame] (sized to the skeleton the
  /// joint indices are of).
  _Layer(this.frame, this.joints);

  final JointFrame frame;

  /// Per joint index, its entries (struct-of-arrays in [frame]; perf).
  final JointLayer joints;

  // The other mixers' entries, made when first written (perf: most layers
  // have none).
  Map<String, List<MixEntry<Object?>>>? _props;
  Map<String, MixOps<Object?>>? _propOps;
  List<MixEntry<JointValue>>? _mover, _relative, _transient, _path;
  Map<int, List<MixEntry<JointValue>>>? _private;

  /// The transient (0x100000) property keys registered by the chore agents
  /// gathered into this layer (AddAnimation's map +0x44 nodes), by key crc:
  /// the instances' cached sets, not copied.
  List<Set<String>>? heldSets;

  Map<String, List<MixEntry<Object?>>> get props => _props ??= {};
  Map<String, MixOps<Object?>> get propOps => _propOps ??= {};
  List<MixEntry<JointValue>> get mover => _mover ??= [];

  /// The `relativeNode` mixer's entries (the Mover's velocity mixer +0x78).
  List<MixEntry<JointValue>> get relative => _relative ??= [];

  /// Transient kind-4 entries (flag 0x100000; the Mover's mixer +0x74).
  List<MixEntry<JointValue>> get transient => _transient ??= [];

  /// The `pathDistanceNode` mixer's entries (walk paths): mixed apart from
  /// [mover] through nesting, merged into the agent's mover at the top.
  List<MixEntry<JointValue>> get path => _path ??= [];

  /// Rotate Host Node values (0x829650, Use Private Node) by host joint
  /// index: the private node `<host>:procedural look` (0x825450 inserts it
  /// between the host and its parent) is a plain node with its own mixer, so
  /// its entries nest like the other non-skeletal values.
  Map<int, List<MixEntry<JointValue>>> get private => _private ??= {};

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
    if (c.flags & 0x100000 != 0) key = '$key$_transientMark';
    final f = c.floats;
    propOps[key] ??= f != null
        ? const _FloatValues()
        : c.isColor
        ? const _ColorValues()
        : c.type.startsWith('Handle<')
        ? const StepOps<Object?>(topGroup: true)
        : c.type == 'LocationInfo'
        ? const LocationOps()
        : const StepOps<Object?>();
    props
        .putIfAbsent(key, () => [])
        .add(
          MixEntry<Object?>(
            f != null
                ? f.evalFloat(t)
                : c.isColor
                ? c.colorAt(t)
                : _mapped(
                    engine,
                    resolveIn,
                    c.type == 'LocationInfo'
                        ? c.locationAt(t)
                        : c.values.step(t),
                  ),
            priority: priority,
            weight: weight,
            additiveMix: additiveMix,
            // 0x10000: the value lands in the additive slot (strings never show).
            additive: c.additive,
          ),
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
    propOps[key] ??= f != null ? const _FloatValues() : const StepOps<Object?>();
    props
        .putIfAbsent(key, () => [])
        .add(
          MixEntry<Object?>(
            f != null ? f.evalFloat(t) : c.values.step(t),
            priority: priority,
            weight: weight,
            additiveMix: additiveMix,
            additive: c.additive,
          ),
        );
    _textureNames[c.crc] = c.name;
  }

  /// The texture values' names by crc (the value's own name when resolved).
  static final _textureNames = <String, String>{};

  /// [props] mixed by key, in their order (forEach: no MapEntry per key;
  /// perf4).
  static Map<String, MixParts<Object?>> _mixProps(
    Map<String, List<MixEntry<Object?>>> props,
    Map<String, MixOps<Object?>> ops,
  ) {
    final out = <String, MixParts<Object?>>{};
    props.forEach((key, value) => out[key] = mixParts(value, ops[key]!));
    return out;
  }

  /// A stepped value, its LocationInfo agent resolved up [ai]'s remap
  /// chain when given (0x400000 values).
  static Object? _mapped(ChoreEngine? e, ChoreAgentInst? ai, Object? v) =>
      ai == null ? v : e!._resolveLocation(ai, v);

  static MixParts<JointValue>? _mixed(List<MixEntry<JointValue>>? l) =>
      l == null || l.isEmpty ? null : mixJointParts(l, const JointOps());

  /// The layer's mixes; the joints are mixed where the parts are used
  /// ([addParts], [ChoreEngine._finish]).
  _Parts parts() {
    // No maps for the layers without property or private entries (most):
    // the shared empty ones (perf4).
    final props = _props, private = _private;
    return _Parts(
      joints,
      props == null || props.isEmpty ? const {} : _mixProps(props, _propOps!),
      _propOps ?? const {},
      _mixed(_mover),
      _mixed(_path),
      _mixed(_relative),
      _mixed(_transient),
      private == null || private.isEmpty
          ? const {}
          : {
              for (final MapEntry(:key, :value) in private.entries)
                key: mixJointParts(value, const JointOps()),
            },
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
  }) {
    if (!mask.drop) {
      frame.addMixed(
        p.joints,
        joints,
        priority,
        mask: mask.weights,
        outerAdditiveMix: additiveMix,
        maskScale: maskScale,
      );
    }
    if (!dropProps && p.props.isNotEmpty) {
      // forEach: no MapEntry per key (perf4).
      final ops = propOps, props = this.props;
      p.props.forEach((key, value) {
        if (dropLocation && key.startsWith(_locationKey)) return;
        ops[key] ??= p.propOps[key]!;
        value.addEntriesTo(
          props[key] ??= [],
          priority: priority,
          additiveMix: additiveMix,
          maskScale: maskScale,
        );
      });
    }
    if (!dropProps && p.heldSets != null) {
      final to = heldSets ??= [];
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
      for (final MapEntry(:key, :value) in p.private.entries) {
        addJointEntriesTo(
          value,
          private.putIfAbsent(key, () => []),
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
  _Parts(
    this.joints,
    this.props,
    this.propOps,
    this.mover,
    this.path, [
    this.relative,
    this.transient,
    this.private = const {},
    this.heldSets,
  ]);

  /// The joint entries, not yet mixed ([JointFrame.mix] per joint).
  final JointLayer joints;
  final Map<String, MixParts<Object?>> props;
  final Map<String, MixOps<Object?>> propOps;
  final MixParts<JointValue>? mover, path, relative, transient;

  /// [_Layer.private] mixed, by host joint index.
  final Map<int, MixParts<JointValue>> private;

  /// [_Layer.heldSets].
  final List<Set<String>>? heldSets;
}

/// Float properties through [FloatOps], as Object? values.
class _FloatValues extends MixOps<Object?> {
  const _FloatValues();
  static const _f = FloatOps();
  @override
  Object? weightedSum(List<(Object?, double)> items) =>
      _f.weightedSum([for (final (v, w) in items) ((v as num).toDouble(), w)]);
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

/// A skeleton's per-joint values as a read-only map by joint name, in
/// joint order (a skeleton with unique names): what a map built joint by
/// joint holds, without the hashing (perf).
/// The skeleton and per-joint values (in its joint order) behind [pose], when
/// the engine made it for a skeleton with unique joint names; null for any
/// other map. For packing a pose flat (perf: the sim isolate's snapshot).
(SkeletonData, List<JointValue>)? poseJoints(Map<String, JointValue> pose) =>
    pose is _JointMap ? (pose._sk, pose._values) : null;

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
  });
  final String agent, anm;
  final Controller controller;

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
      make: (r) =>
          _JointMap(r.ref<SkeletonData>(), r.ref<List<JointValue>>()),
    );
}
