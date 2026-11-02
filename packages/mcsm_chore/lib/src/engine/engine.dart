import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../clip/joint_frame.dart';
import '../clip/mirror.dart';
import '../clip/quat.dart';
import '../mix/groups.dart';
import '../mix/location_info.dart';
import '../mix/lookat.dart';
import '../mix/mixer.dart';
import '../mix/path_blocking.dart';
import '../model/curve.dart';
import '../model/model.dart';
import '../model/problems.dart';
import '../model/symbol.dart';
import '../slice/slice_index.dart';
import 'chore_inst.dart';
import 'controller.dart';

part 'engine_events.dart';
part 'engine_finish.dart';
part 'engine_gather.dart';
part 'engine_layers.dart';
part 'engine_location.dart';
part 'engine_types.dart';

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
    r.mapInto(
      _active,
      r.ref<ResourceBinding>,
      () => (r.ref<ChoreInst>(), r.f64()),
    );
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
  void Function() _rootStopped(ChoreInst inst, List<ChoreAgentInst> attached) =>
      () {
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
  void Function() stopClipFn(Controller controller) =>
      snapFn(() => stopClip(controller), 'chore.stopClip', [this, controller]);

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

  /// [finishMain] of the frame's last mix over [base]: the slot of the
  /// blended absolute value, or −1 when it is [base] itself (no main).
  static int _finishMainSlot(JointFrame f, JointValue base) {
    if (!f.hasMain) return -1;
    if (f.coverage >= 1 - 1e-5) return f.main;
    return f.lerp(f.load(base), f.main, f.coverage);
  }

  final _transientKeysOf = Expando<Set<String>>('transient keys');

  static final _maskIdentity = JointValue.identity();

  final _animatedOf = Expando<Map<SkeletonData, List<bool>>>('animated joints');

  final _heldByAgent = <String, Set<String>>{};

  final _indexOrders = <List<int>?>[];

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

  static ChoreInst _rootOf(ChoreInst ci) {
    var r = ci;
    while (r.parent != null) {
      r = r.parent!;
    }
    return r;
  }

  // _emitEvents' scratch, reused each frame (perf).
  final _seen = <ResourceBinding>{};
  final _ended = <ResourceBinding>[];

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
/// key (REPORT-attachments §3.4 census), dropped with the movers.
final _locationKey = symbolOf('Scene: Location Info');

/// Mixer inputs for one agent at one level: per joint, per property (by
/// Symbol), and the mover.
/// [ChoreEngine._gather]'s pass: every value, or the frame's two halves.
enum _Pass { all, nonJoints, joints }

/// A skeleton's per-joint values as a read-only map by joint name, in
/// joint order (a skeleton with unique names): what a map built joint by
/// joint holds, without the hashing (perf).
/// The skeleton and per-joint values (in its joint order) behind [pose], when
/// the engine made it for a skeleton with unique joint names; null for any
/// other map. For packing a pose flat (perf: the sim isolate's snapshot).
(SkeletonData, List<JointValue>)? poseJoints(Map<String, JointValue> pose) =>
    pose is _JointMap ? (pose._sk, pose._values) : null;
