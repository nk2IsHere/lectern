import 'package:prismarine_snap/prismarine_snap.dart';

import '../clip/clip.dart' show Clip;
import '../mix/location_info.dart';
import '../mix/lookat.dart';
import '../model/curve.dart';
import '../model/model.dart';
import '../model/symbol.dart';
import '../pose/clock_system.dart';
import '../pose/pose_store.dart';
import 'controller.dart';

/// Finds a nested chore's data by file name (`json/chore/<name>.json`); null
/// when the slice doesn't have it.
typedef ChoreLoader = ChoreData? Function(String file);

/// The scene's own name for an agent [name] (lookup is case-insensitive), or
/// null when the scene has no such agent.
typedef SceneAgentLookup = String? Function(String name);

/// `Rule::TestConditions` on a non-empty `Rule` (its typed
/// mirror): a chore resource's or agent's enabled rule.
typedef RuleTest = bool Function(Map<String, Object?> rule);

/// Some bone groups of an agent, such as `{'AG_BodyUpper': 1}`, in the form of
/// a chore resource's include.
final class BodyPart {
  const BodyPart(this.agent, this.groups);

  /// The agent's name in the scene.
  final String agent;
  final Map<String, double> groups;
}

/// A resource bound to one agent of its chore: a manual child controller
/// driven by the resource's `Time` / `contribution` / `additive` curves (see
/// formats/telltale/chore.md, "Runtime basics").
class ResourceBinding {
  ResourceBinding(this.agentInst, this.resource, this.index, this.controller)
    : timeCurve = _float(resource, 'Time'),
      contributionCurve = _float(resource, 'contribution'),
      additiveCurve = _float(resource, 'additive');

  final ChoreAgentInst agentInst;
  final ResourceData resource;

  /// The resource's index in its chore (agents list resources by index).
  final int index;
  final Controller controller;
  final Curve<double>? timeCurve, contributionCurve, additiveCurve;

  /// For a chore resource: the nested chore, run by [controller].
  ChoreInst? nested;

  /// For a Procedural_LookAt resource: its axis chores and solver state.
  LookAtAxes? lookAt;

  /// Its clip's joints as the poses pass samples them for one skeleton and
  /// group mask, with this player's key search hints. Kept by the engine.
  Object? posePlan;

  /// Its group mask over the skeleton [maskSkeleton], once [maskMade]. Kept
  /// by the engine.
  Object? mask, maskSkeleton;
  bool maskMade = false;

  /// The transient keys of the chore that it nests. Kept by the engine.
  List<Set<String>>? nestedKeys;

  /// Its animation's clip for the skeleton [clipStem], found at the engine's
  /// clip epoch [clipAt]. Kept by the engine.
  Clip? clip;
  String? clipStem;
  int clipAt = -1;

  /// Without a `Time` curve the resource is time-synced: its time is the
  /// chore's eval time, with no clamp or wrap of its own.
  bool get timeSynced => timeCurve == null;

  @pragma('vm:prefer-inline')
  double get time => controller.time;
  @pragma('vm:prefer-inline')
  double get contribution => controller.contribution;
  @pragma('vm:prefer-inline')
  double get additiveMix => controller.additiveMix;

  /// The owning chore's time at the last [update] (where the resource's own
  /// curves, and its targeted-blocking frame, are evaluated).
  @pragma('vm:prefer-inline')
  double get choreTime {
    final c = controller;
    return c.clock < 0 ? _choreTime : c.clocks!.tables.clock.choreTime(c.clock);
  }

  @pragma('vm:prefer-inline')
  set choreTime(double v) {
    final c = controller;
    if (c.clock < 0) {
      _choreTime = v;
    } else {
      c.clocks!.tables.clock.setChoreTime(c.clock, v);
    }
  }

  /// [update] has run since the chore started: the resource's curves are on
  /// its controller (a nested chore's controller is still at its defaults,
  /// contribution 1, before that).
  @pragma('vm:prefer-inline')
  bool get updated {
    final c = controller;
    return c.clock < 0
        ? _updated
        : c.clocks!.tables.clock.flags(c.clock) & clockUpdated != 0;
  }

  @pragma('vm:prefer-inline')
  set updated(bool v) {
    final c = controller;
    if (c.clock < 0) {
      _updated = v;
      return;
    }
    final t = c.clocks!.tables.clock, f = t.flags(c.clock);
    t.setFlags(c.clock, v ? f | clockUpdated : f & ~clockUpdated);
  }

  double _choreTime = 0;
  bool _updated = false;

  /// Moves the controller's values, the chore time and the updated flag into
  /// a new clock entity of [store] whose chore's time is in entity [chore] at
  /// [depth], a clock of a look-at's axis chore with [axis]. Returns the
  /// entity.
  int bindClock(ChorePoses store, int chore, int depth, {bool axis = false}) {
    final k = resource.kind;
    final id = store.spawnClock(
      sound:
          !axis &&
          (k == ResourceKind.languageRes ||
              k == ResourceKind.soundEvent ||
              k == ResourceKind.soundSnapshot),
    );
    controller.bindClock(store, id);
    final t = store.tables.clock;
    final a = store.assets;
    final tc = timeCurve, cc = contributionCurve, ac = additiveCurve;
    t
      ..setChoreTime(id, _choreTime)
      ..setChore(id, chore)
      ..setDepth(id, depth)
      ..setCurves(id, curveTime, tc == null ? -1 : a.curve(tc))
      ..setCurves(id, curveContribution, cc == null ? -1 : a.curve(cc))
      ..setCurves(id, curveAdditive, ac == null ? -1 : a.curve(ac));
    if (_updated) t.setFlags(id, t.flags(id) | clockUpdated);
    return id;
  }

  /// Takes the values of a bound binding back into its objects and lets its
  /// entity go.
  void unbindClock() {
    final c = controller;
    if (c.clock < 0) return;
    final store = c.clocks!, id = c.clock;
    _choreTime = choreTime;
    _updated = updated;
    c.unbindClock();
    store.despawnClock(id);
  }

  /// `ChoreAgentInst::Update` for this resource at [choreTime].
  void update(double choreTime) {
    this.choreTime = choreTime;
    updated = true;
    if (timeSynced) {
      controller.time = choreTime;
    } else {
      // SetTimePercent: Time × length through SetTime.
      controller.setTime(timeCurve!.evalFloat(choreTime) * controller.length);
    }
    // Explicit null checks: `?.`/`??` on a double boxes it (perf).
    final cc = contributionCurve, ac = additiveCurve;
    controller
      ..ownContribution = cc == null ? 1.0 : cc.evalFloat(choreTime)
      ..additiveMix = 1 - (ac == null ? 0.0 : ac.evalFloat(choreTime));
    nested?.update();
  }

  static Curve<double>? _float(ResourceData r, String name) {
    for (final MapEntry(:key, :value) in r.controls.entries) {
      if (key.toLowerCase() == name.toLowerCase()) return value.floats;
    }
    return null;
  }
}

/// One chore agent bound to a scene agent, with its resources.
class ChoreAgentInst {
  ChoreAgentInst(this.inst, this.agent, this.sceneAgent);
  final ChoreInst inst;
  final AgentData agent;

  /// The scene agent it drives (a nested agent drives its parent's).
  final String sceneAgent;
  final bindings = <ResourceBinding>[];

  /// Its `ChoreAgent::Attachment` as the `Scene: Location Info` it writes
  /// when the chore plays; null without one, or when the target has no
  /// scene agent (the value is written back unchanged).
  LocationInfo? attach;

  /// The engine's pose-mixer order for these bindings (its `_PoseOrder`:
  /// history, so a snapshot carries it); null until the first mix.
  Object? poseOrder;

  /// The engine's lookups of [sceneAgent] in the slice, kept while the
  /// slice's names resolve the same. Null until the first evaluation.
  Object? lookups;
}

/// A playing chore: its controller, agent instances and remap.
class ChoreInst {
  /// A top-level chore (`ChorePlay` → `CreateAgents`).
  /// [remap] holds the ChorePlay pairs {chore agent: scene agent}; [sceneAgent]
  /// finds scene agents (all exist when null); [bottomScene] names the
  /// bottom scene for the `.scene` / audio-interface fallback; [scene]: the
  /// scene whose agents the chore drives ([scene]'s doc).
  ChoreInst(
    this.data, {
    Controller? controller,
    Map<String, String> remap = const {},
    SceneAgentLookup? sceneAgent,
    String? bottomScene,
    ChoreLoader? loader,
    bool Function(String file)? knownMissing,
    RuleTest? ruleTest,
    String? scene,
    bool nestedMasterCuts = false,
    bool camelAudioInterfaces = false,
    ChoreData? ruleOwner,
  }) : _scene = scene,
       _nestedMasterCuts = nestedMasterCuts,
       controller =
           controller ??
           Controller(length: data.length, endPause: data.endPause),
       parent = null,
       _sceneAgent = sceneAgent,
       _knownMissing = knownMissing,
       _ruleTest = ruleTest,
       _loader = loader,
       _depth = 0,
       problems = [] {
    _remap.addAll(remap);
    for (final ca in data.agents) {
      // CreateAgents: an agent whose enabled rule tests
      // false is not instanced.
      if (!_enabled(ca.enabledRule ?? _ownerRule(ruleOwner, ca.name))) {
        continue;
      }
      final name = remap[ca.name] ?? ca.name;
      if (name.isEmpty || name == '__skip') continue;
      var scene = sceneAgent == null ? name : sceneAgent(name);
      if (scene == null && sceneAgent != null && bottomScene != null) {
        scene = _bottomSceneAgent(
          name,
          bottomScene,
          sceneAgent,
          camel: camelAudioInterfaces,
        );
      }
      // No scene agent → skipped unless the chore agent's mFlags & 4.
      if (scene == null && ca.flags & 4 == 0) continue;
      _createAgentInst(ca, scene ?? name);
    }
  }

  /// The prefixes of the scene audio agents `CreateAgents` moves to the
  /// bottom scene (a static table of 5 strings built once).
  static const _audioInterfaces = [
    'audio_ambience_interface_',
    'audio_listener_interface_',
    'audio_music_interface_',
    'audio_reverb_interface_',
    'audio_sfx_interface_',
  ];

  // alloc-cold: only at a chore's start, for an agent no scene has.
  /// `CreateAgents`' fallback for a chore agent [name] no scene has, against
  /// the bottom scene named [bottom]: a `.scene` name (case-sensitive) is
  /// that scene's own agent; a name starting with one of [_audioInterfaces]
  /// is that prefix + the bottom scene's name without its extension
  /// (`audio_sfx_interface_adv_wildernessMine` in the town fair →
  /// `audio_sfx_interface_adv_townFair`), so shared chores sound in whichever
  /// scene plays them. With [camel] (Minecraft2.exe) the prefix's camel-case
  /// form (`audio_sfxInterface_`) follows, its target without the `adv_`
  /// (`audio_sfxInterface_terminalMontage` in the Control Center →
  /// `audio_sfxInterface_terminalControlCenter`). Null when that agent
  /// doesn't exist either (formats/telltale/chore.md "Agents no scene has").
  static String? _bottomSceneAgent(
    String name,
    String bottom,
    SceneAgentLookup lookup, {
    bool camel = false,
  }) {
    if (name.endsWith('.scene')) return lookup(bottom);
    if (!name.startsWith('audio_')) return null;
    String cut(String s) {
      final dot = s.lastIndexOf('.');
      return dot >= 0 ? s.substring(0, dot) : s;
    }

    for (final prefix in _audioInterfaces) {
      if (name.startsWith(prefix)) return lookup(cut('$prefix$bottom'));
      if (!camel) continue;
      final c = prefix.replaceAll('_interface', 'Interface');
      if (!name.startsWith(c)) continue;
      return lookup(
        cut('$c$bottom').replaceAll('Interface_adv_', 'Interface_'),
      );
    }
    return null;
  }

  /// A nested chore on its resource controller.
  ChoreInst._nested(
    this.data,
    this.controller,
    ChoreInst this.parent,
    this._loader,
    this._depth,
  ) : problems = parent.problems,
      _sceneAgent = null,
      _knownMissing = null,
      _ruleTest = null,
      _nestedMasterCuts = false;

  /// A playing chore as a snapshot's restore makes it: no agents yet (the
  /// snapshot fills them), no lookups (a chore uses them only while it is
  /// built). [parent] null: a root, with its own problem list.
  ChoreInst.snapNew(this.data, this.controller, this.parent, this._depth)
    : problems = parent?.problems ?? [],
      _loader = null,
      _sceneAgent = null,
      _knownMissing = null,
      _ruleTest = null,
      _nestedMasterCuts = false;

  /// A snapshot of the chore's remap, agents and (a root's) problems and
  /// scene.
  void snapWrite(SnapWriter w) {
    w.map(_remap, w.str, w.str);
    w.list(agents, w.ref);
    if (parent == null) {
      w.strs(problems);
      w.strOrNull(_scene);
    }
  }

  void snapRead(SnapReader r) {
    r.mapInto(_remap, r.str, r.str);
    r.listInto(agents, r.ref<ChoreAgentInst>);
    if (parent == null) {
      r.listInto(problems, r.str);
      _scene = r.strOrNull();
    }
  }

  /// The scene whose agents an agent's own chore drives (its walk
  /// animator's idle, its base layers, a style idle, a chore played on it):
  /// in an episode two open scenes can hold agents of the same name (the
  /// recap and the treasure room it adds), and the exe binds a chore's
  /// agents in its own scene, so the engine applies this chore to a name
  /// only while that scene's agent is the one the name finds; null: any
  /// (cutscenes, dialogs). Nested chores take their root's.
  String? get scene => parent?.scene ?? _scene;
  String? _scene;

  /// The chore moves no agent: none of its kind-4 values (`absoluteNode`,
  /// `relativeNode`, walk paths, clip movers) reach the Mover, as resource
  /// or chore-agent `mFlags & 1` drops them. Minecraft2.exe's style idles
  /// play so: Jack's ArmsOut body idle keys an `absoluteNode` at the origin,
  /// and under its style play he keeps his place where his cutscene drives
  /// nothing, where the same chore played by `ChorePlay` takes him there
  /// (formats/s2/chores.md "Idles move nothing"). Nested chores take their
  /// root's. Not in snapshots: whoever plays such a chore marks it again
  /// after a restore (the Style, from its slots).
  bool get dropsMovers => parent?.dropsMovers ?? _dropsMovers;
  set dropsMovers(bool v) => _dropsMovers = v;
  bool _dropsMovers = false;

  /// The agents that the chore does not move, by their names in the scene, or
  /// null for none. [dropsMovers] keeps all of them in place. With this one the
  /// weapon in a fighter's hand still gets its grip, which is a mover of the
  /// weapon, while the fighter stays. Nested chores take their root's. Not in
  /// snapshots, as [dropsMovers] is not.
  bool Function(String agent)? get staysPut =>
      parent == null ? _staysPut : parent!.staysPut;
  set staysPut(bool Function(String agent)? v) => _staysPut = v;
  bool Function(String agent)? _staysPut;

  /// The part of an agent's body that the pose of this root chore reaches, or
  /// null for the whole body. The other agents of the chore keep all of
  /// theirs. Not in snapshots, as [dropsMovers] is not. Set it before the
  /// chore's first frame.
  BodyPart? part;

  int get snapDepth => _depth;

  /// Nested chores deeper than this are not instanced (bad data guard).
  static const maxDepth = 16;

  final ChoreData data;
  final Controller controller;
  final ChoreInst? parent;
  final ChoreLoader? _loader;

  /// The root's scene-agent lookup (nested instances use their root's).
  final SceneAgentLookup? _sceneAgent;

  /// Files the slice's manifest already lists as unresolved: skipped without
  /// a problem, as the game would (spec "Error handling").
  final bool Function(String file)? _knownMissing;
  bool _missingIsKnown(String file) =>
      (parent?._missingIsKnown(file) ?? false) ||
      (_knownMissing?.call(file) ?? false);
  SceneAgentLookup? get _lookup => parent?._lookup ?? _sceneAgent;

  /// The root's enabled-rule test (nested instances use their root's); null
  /// enables every resource and agent.
  final RuleTest? _ruleTest;
  RuleTest? get _test => parent?._test ?? _ruleTest;

  /// Whether a nested chore of another file plays as that file's master
  /// cut (`EngineRules.nestedPlaysMasterCut`); the root's.
  final bool _nestedMasterCuts;
  bool get _cuts => parent?._cuts ?? _nestedMasterCuts;

  /// A master cut's agent with an empty enabled rule takes its owner's
  /// same-named agent's ([EngineRules.cutsTakeOwnerRules]; [owner] null:
  /// none).
  static Map<String, Object?>? _ownerRule(ChoreData? owner, String agent) {
    if (owner == null) return null;
    final key = lowerName(agent);
    for (final a in owner.agents) {
      if (lowerName(a.name) == key) return a.enabledRule;
    }
    return null;
  }

  /// A non-empty enabled rule (null: empty, never tested) passes the test.
  bool _enabled(Map<String, Object?>? rule) {
    if (rule == null) return true;
    final t = _test;
    return t == null || t(rule);
  }

  final int _depth;

  /// {chore agent name → outer name}, case-sensitive.
  final _remap = <String, String>{};
  final agents = <ChoreAgentInst>[];

  /// Data problems met while instancing, shared by the whole tree.
  final List<String> problems;

  /// The entity of a root's or a look-at axis chore's time in the engine's
  /// store and a root's deepest depth of its bindings, -1 while it is not
  /// bound. Kept by the engine.
  int clockEntity = -1, clockDepth = -1;

  /// Every binding of every agent instance, in agent order.
  Iterable<ResourceBinding> get bindings => agents.expand((a) => a.bindings);

  /// Sets every resource controller from the curves at the chore's eval time
  /// (`ChoreAgentInst::Update`), then the nested chores.
  void update() {
    // Indexed loops rather than [bindings]' expand iterator (perf).
    final t = controller.time;
    for (var i = 0; i < agents.length; i++) {
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        bs[k].update(t);
      }
    }
  }

  /// `ChoreInst::Resolve`: through this remap, then (with
  /// [recurse]) the parents'. Case-sensitive.
  String resolveAgent(String name, {bool recurse = true}) {
    final r = _remap[name] ?? name;
    if (!recurse || parent == null) return r;
    return parent!.resolveAgent(r);
  }

  /// `CreateAgentInst` + `AddResources`. The remap gets
  /// {agent: scene agent}, then [extra], before the resources are added.
  ChoreAgentInst _createAgentInst(
    AgentData ca,
    String scene, [
    Map<String, String> extra = const {},
  ]) {
    _remap[ca.name] = scene;
    _remap.addAll(extra);
    final ai = ChoreAgentInst(this, ca, scene)..attach = _attachOf(ca);
    agents.add(ai);
    for (final idx in ca.resources) {
      if (idx < 0 || idx >= data.resources.length) {
        problems.add('${data.name}: agent ${ca.name} lists resource $idx');
        continue;
      }
      final r = data.resources[idx];
      if (!r.enabled) continue;
      // AddResources: a resource whose enabled rule tests false is skipped.
      if (!_enabled(r.enabledRule)) continue;
      final rc = Controller(
        length: r.resLength,
        priority: r.priority,
        manualTime: true,
        parent: controller,
      )..play();
      // LanguageRes AddToChoreInst raises its controller to 10000.
      if (r.kind == ResourceKind.languageRes) rc.priority = 10000;
      final b = ResourceBinding(ai, r, idx, rc);
      ai.bindings.add(b);
      if (r.kind == ResourceKind.chore) b.nested = _nest(ai, r, rc);
      if (r.kind == ResourceKind.lookAt) b.lookAt = _lookAtAxes(ai, r, rc);
    }
    return ai;
  }

  /// The attachment: `"nothing"` detaches; else `mAttachTo` resolves through
  /// the remap chain (recursive) to a scene agent, with the node the Symbol
  /// of `mAttachToNode` (empty: the agent's root) and the transform
  /// (`mAttachQuat`, `mAttachPos`).
  LocationInfo? _attachOf(AgentData ca) {
    final at = ca.attachment;
    if (at == null) return null;
    if (at.to == 'nothing') {
      return LocationInfo('', LocationInfo.rootNode, at.rotation, at.position);
    }
    final name = resolveAgent(at.to);
    final lookup = _lookup;
    final scene = lookup == null ? name : lookup(name);
    if (scene == null) return null;
    if (at.preserveWorldPos) {
      problems.add(
        'attachment with preserve-world-pos is not modelled '
        '(${data.name}/${ca.name}): the local offset is used',
      );
    }
    return LocationInfo(
      scene,
      at.node.isEmpty ? LocationInfo.rootNode : symbolOf(at.node),
      at.rotation,
      at.position,
    );
  }

  /// A Procedural_LookAt's X/Y axis chores: each a
  /// nested instance on its own manual controller under the resource's
  /// (never self-advancing; the solver sets its time), its `default` agent
  /// the owner. Axis anims are sampled by the engine.
  LookAtAxes _lookAtAxes(ChoreAgentInst pai, ResourceData r, Controller rc) {
    AxisSource? axis(String name) {
      final p = r.properties;
      return AxisSource.fromJson(p[name] ?? p[symbolOf(name)]);
    }

    (ChoreInst, Controller)? inst(AxisSource? a) {
      final file = a?.chore;
      if (file == null) return null;
      final d = _loader?.call(file);
      if (d == null) {
        if (!_missingIsKnown(file)) {
          problems.add(
            '${data.name}: look-at axis chore $file is not in the slice',
          );
        }
        return null;
      }
      final c = Controller(length: d.length, manualTime: true, parent: rc)
        ..play();
      final ci = ChoreInst._nested(d, c, this, _loader, _depth + 1);
      AgentData? find(String n) {
        final lower = n.toLowerCase();
        for (final x in d.agents) {
          if (x.name.toLowerCase() == lower) return x;
        }
        return null;
      }

      final nca = find(pai.agent.name) ?? find('default');
      if (nca != null) ci._createAgentInst(nca, pai.sceneAgent);
      return (ci, c);
    }

    final x = axis('X Axis Chore'), y = axis('Y Axis Chore');
    return LookAtAxes(x, y, inst(x), inst(y))
      ..targetMissing = _lookAtTargetMissing(r);
  }

  /// Whether [r]'s `Target Agent`, through this chore's remap, names no
  /// agent now, as the chore is instanced. Such a look-at never aims for as
  /// long as its controller lives, even once the target exists
  /// [ORACLE ep107 BadlandsTownExcavatedDawn]. The camera (`cam`) and an
  /// empty target (the module default) are not names.
  bool _lookAtTargetMissing(ResourceData r) {
    final p = r.properties;
    final own = p['Target Agent'] ?? p[symbolOf('Target Agent')];
    if (own is! String || own.isEmpty) return false;
    final name = resolveAgent(own);
    if (name.isEmpty || name == 'cam') return false;
    final lookup = _lookup;
    return lookup != null && lookup(name) == null;
  }

  /// A nested chore resource's file. With [_cuts] it plays as the file's
  /// master cut, except a cut's own original (mFlags & 0x2000), which names
  /// the cut's owner and plays its top level (formats/s2/chores.md "Nested
  /// chores play their master cut").
  ChoreData? _nestedFile(ResourceData r) {
    final d = _loader?.call(r.file!);
    if (d == null || !_cuts || r.flags & 0x2000 != 0) return d;
    return d.masterCut.$1;
  }

  /// Chore `AddToChoreInst`: a new nested instance per (agent,
  /// resource) with exactly one agent, the parent chore agent's name through
  /// the resource's remap, else `default`, bound to the parent's scene agent.
  ChoreInst? _nest(ChoreAgentInst pai, ResourceData r, Controller rc) {
    // A master cut names its original by file, or a sibling cut of the same
    // owner by name CRC.
    final d =
        r.embeddedChore ??
        (r.file != null ? _nestedFile(r) : data.cutNamed(r.handleCrc));
    if (d == null) {
      if (r.file == null) {
        problems.add(
          '${data.name}: chore resource ${r.handleCrc} resolves to nothing',
        );
      } else if (_loader != null && !_missingIsKnown(r.file!)) {
        problems.add(
          '${data.name}: nested chore ${r.file} is not in the slice',
        );
      }
      return null;
    }
    if (_depth >= maxDepth) {
      problems.add(
        '${data.name}: nested chores deeper than $maxDepth at ${d.name}',
      );
      return null;
    }
    final ci = ChoreInst._nested(d, rc, this, _loader, _depth + 1);
    final rm = r.remap;
    final name = rm[pai.agent.name] ?? pai.agent.name;
    AgentData? find(String n) {
      final lower = n.toLowerCase();
      for (final a in d.agents) {
        if (a.name.toLowerCase() == lower) return a;
      }
      return null;
    }

    final nca = find(name) ?? find('default');
    if (nca == null) return ci;
    // The nested remap maps nested names to this level's names (one level);
    // CreateAgentInst applies it after {nca: scene agent}.
    ci._createAgentInst(nca, pai.sceneAgent, {
      for (final MapEntry(:key, :value) in rm.entries)
        value: resolveAgent(key, recurse: false),
    });
    return ci;
  }
}

/// A look-at resource's axes: chores instanced on manual controllers, or
/// anims, and the last solution (kept when the solver has no answer).
class LookAtAxes {
  LookAtAxes(this.xSource, this.ySource, this.x, this.y);
  final AxisSource? xSource, ySource;
  final (ChoreInst, Controller)? x, y;
  LookAtSpec? spec;
  LookAtSolution? last;

  /// Axis anim times (for anims rather than chores), as fractions of length.
  double xFraction = 0.5, yFraction = 0.5;

  /// The engine's poses pass of the last solve and its answer. A frame that
  /// keeps the agent's records solves before the walk, and the walk of that
  /// frame takes the answer.
  int solvedFrame = -1;
  bool solved = false;

  /// The target named no agent when the chore was instanced: the look-at
  /// never solves ([ChoreInst._lookAtTargetMissing]).
  bool targetMissing = false;

  /// The spec with its target through the chore's remap, kept while the
  /// spec and the remapped target hold (perf: a spec per look-at a frame;
  /// not snapshotted, made again on a miss).
  LookAtSpec? remapOf, remapped;
}
