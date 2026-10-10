import 'controller.dart';
import 'curve.dart';
import 'model.dart';

/// Finds a nested chore's data by file name (`json/chore/<name>.json`); null
/// when the slice doesn't have it.
typedef ChoreLoader = ChoreData? Function(String file);

/// The scene's own name for an agent [name] (lookup is case-insensitive), or
/// null when the scene has no such agent.
typedef SceneAgentLookup = String? Function(String name);

/// A resource bound to one agent of its chore: a manual child controller
/// driven by the resource's `Time` / `contribution` / `additive` curves
/// (research/2026-10-10/sp3/REPORT-chores.md §2–5, REPORT-chore-nesting.md).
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

  /// For a chore resource: the nested chore, run by [controller] (0x6ede50).
  ChoreInst? nested;

  /// Without a `Time` curve the resource is time-synced (0x5fc4a0): its time
  /// is the chore's eval time, with no clamp or wrap of its own (0x5fc440).
  bool get timeSynced => timeCurve == null;

  double get time => controller.time;
  double get contribution => controller.contribution;
  double get additiveMix => controller.additiveMix;

  /// `ChoreAgentInst::Update` (0x7de590) for this resource at [choreTime].
  void update(double choreTime) {
    if (timeSynced) {
      controller.time = choreTime;
    } else {
      // SetTimePercent (0x5fca50): Time × length through SetTime.
      controller.setTime(timeCurve!.evalFloat(choreTime) * controller.length);
    }
    controller
      ..ownContribution = contributionCurve?.evalFloat(choreTime) ?? 1
      ..additiveMix = 1 - (additiveCurve?.evalFloat(choreTime) ?? 0);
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
}

/// A playing chore: its controller, agent instances and remap.
class ChoreInst {
  /// A top-level chore (`ChorePlay`, 0x6eda60 → `CreateAgents` 0x7dd560).
  /// [remap] holds the ChorePlay pairs {chore agent: scene agent}; [sceneAgent]
  /// finds scene agents (all exist when null).
  ChoreInst(
    this.data, {
    Controller? controller,
    Map<String, String> remap = const {},
    SceneAgentLookup? sceneAgent,
    ChoreLoader? loader,
  }) : controller =
           controller ??
           Controller(length: data.length, endPause: data.endPause),
       parent = null,
       _loader = loader,
       _depth = 0,
       problems = [] {
    _remap.addAll(remap);
    for (final ca in data.agents) {
      final name = remap[ca.name] ?? ca.name;
      if (name.isEmpty || name == '__skip') continue;
      final scene = sceneAgent == null ? name : sceneAgent(name);
      // 0x7de0fe: no scene agent → skipped unless the chore agent's mFlags & 4.
      if (scene == null && ca.flags & 4 == 0) continue;
      _createAgentInst(ca, scene ?? name);
    }
  }

  /// A nested chore on its resource controller (0x6ede50).
  ChoreInst._nested(
    this.data,
    this.controller,
    ChoreInst this.parent,
    this._loader,
    this._depth,
  ) : problems = parent.problems;

  /// Nested chores deeper than this are not instanced (bad data guard).
  static const maxDepth = 16;

  final ChoreData data;
  final Controller controller;
  final ChoreInst? parent;
  final ChoreLoader? _loader;
  final int _depth;

  /// {chore agent name → outer name}, case-sensitive (0x7dd140).
  final _remap = <String, String>{};
  final agents = <ChoreAgentInst>[];

  /// Data problems met while instancing, shared by the whole tree.
  final List<String> problems;

  /// Every binding of every agent instance, in agent order.
  Iterable<ResourceBinding> get bindings => agents.expand((a) => a.bindings);

  /// Sets every resource controller from the curves at the chore's eval time
  /// (`ChoreAgentInst::Update`, 0x7de590), then the nested chores.
  void update() {
    for (final b in bindings) {
      b.update(controller.time);
    }
  }

  /// `ChoreInst::Resolve` (0x7dce00): through this remap, then (with
  /// [recurse]) the parents'. Case-sensitive.
  String resolveAgent(String name, {bool recurse = true}) {
    final r = _remap[name] ?? name;
    if (!recurse || parent == null) return r;
    return parent!.resolveAgent(r);
  }

  /// `CreateAgentInst` (0x7dd140) + `AddResources` (0x6ed1a0). The remap gets
  /// {agent: scene agent}, then [extra], before the resources are added.
  ChoreAgentInst _createAgentInst(
    AgentData ca,
    String scene, [
    Map<String, String> extra = const {},
  ]) {
    _remap[ca.name] = scene;
    _remap.addAll(extra);
    final ai = ChoreAgentInst(this, ca, scene);
    agents.add(ai);
    for (final idx in ca.resources) {
      if (idx < 0 || idx >= data.resources.length) {
        problems.add('${data.name}: agent ${ca.name} lists resource $idx');
        continue;
      }
      final r = data.resources[idx];
      if (!r.enabled) continue;
      final rc = Controller(
        length: r.resLength,
        priority: r.priority,
        manualTime: true,
        parent: controller,
      )..play();
      // LanguageRes AddToChoreInst raises its controller to 10000 (0x626edf).
      if (r.kind == ResourceKind.languageRes) rc.priority = 10000;
      final b = ResourceBinding(ai, r, idx, rc);
      ai.bindings.add(b);
      if (r.kind == ResourceKind.chore) b.nested = _nest(ai, r, rc);
    }
    return ai;
  }

  /// Chore `AddToChoreInst` (0x6ede50): a new nested instance per (agent,
  /// resource) with exactly one agent, the parent chore agent's name through
  /// the resource's remap, else `default`, bound to the parent's scene agent.
  ChoreInst? _nest(ChoreAgentInst pai, ResourceData r, Controller rc) {
    final d =
        r.embeddedChore ?? (r.file == null ? null : _loader?.call(r.file!));
    if (d == null) {
      if (r.file != null && _loader != null) {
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
    // The nested remap maps nested names to this level's names (one level,
    // 0x6ee1b6); 0x7dd140 applies it after {nca: scene agent}.
    ci._createAgentInst(nca, pai.sceneAgent, {
      for (final MapEntry(:key, :value) in rm.entries)
        value: resolveAgent(key, recurse: false),
    });
    return ci;
  }
}
