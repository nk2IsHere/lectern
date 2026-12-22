// DlgManager: dialog instances, the frame update, visibility, callbacks
// (see formats/telltale/dialog-runtime.md).
import 'dart:collection';

import 'package:prismarine_snap/prismarine_snap.dart';

import '../model/conditions.dart';
import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'conditions.dart';
import 'host.dart';
import 'instance.dart';
import 'node_instances.dart';
import 'random.dart';
import 'rules.dart';
import 'state.dart';
import 'symbol.dart';

part 'manager_snap.dart';

/// A `DlgRun` start argument.
sealed class DlgStart {
  const DlgStart();

  /// `"dlg_id: N"` (base-10 u64) → an id; a 38-character `{…}` GUID → null
  /// (neither); anything else → a name (its Symbol, case-insensitive).
  static DlgStart? parse(String arg) {
    if (arg.startsWith('dlg_id: ')) {
      final b = BigInt.tryParse(arg.substring(8));
      return DlgStartId(
        b == null || b.isNegative
            ? nullDlgObjId
            : b.toUnsigned(64).toSigned(64).toInt(),
      );
    }
    if (arg.length == 38 && arg.startsWith('{') && arg.endsWith('}')) {
      return null;
    }
    return DlgStartName(symbolOf(arg));
  }
}

final class DlgStartName extends DlgStart {
  const DlgStartName(this.crc);
  final int crc;
}

final class DlgStartId extends DlgStart {
  const DlgStartId(this.id);
  final int id;
}

/// GameApp.exe's `DlgManager` over a [FlowHost].
class DlgManager {
  /// [dialogNodeItems]: rules read a GUID-named item as a dialog node's
  /// execution count, as Minecraft2.exe does ([RuleEngine.nodeExecutions]).
  DlgManager(
    FlowHost host, {
    DlgState? state,
    int Function()? random,
    bool dialogNodeItems = false,
  }) : this._(
         host,
         state ?? DlgState(),
         random,
         random == null ? XorShift128() : null,
         dialogNodeItems,
       );

  DlgManager._(
    this.host,
    this.state,
    int Function()? random,
    this._xor,
    bool dialogNodeItems,
  ) : random = random ?? _xor!.next {
    rules = RuleEngine(
      host.properties,
      warn: host.warn,
      nodeExecutions: dialogNodeItems ? state.executions : null,
    );
  }

  /// The engine's global generator: a uint32 per
  /// call. A Shuffle Sequence draws its order from it.
  final int Function() random;

  /// The generator behind [random] when none was given (a snapshot keeps
  /// its state).
  final XorShift128? _xor;

  final FlowHost host;
  final DlgState state;
  late final RuleEngine rules;
  final callbacks = DlgCallbacks();

  /// Dart observers (event logs; no exe counterpart): a Choices node
  /// registered instance [id]'s choices, before choices-available fires.
  final onChoicesRegistered = <void Function(int id, ChoiceRegistration reg)>[];

  /// The choice pass took choice [index] of [reg] (visible-child order).
  final onChoiceTaken =
      <void Function(int id, ChoiceRegistration reg, int index)>[];

  /// A Logic node of [dlg] applied its actions (the preloader follows the
  /// dialog nodes they name).
  final onLogicRan = <void Function(FlowDoc dlg, LogicNode node)>[];

  /// A Script node of [dlg] is about to run its script in a normal run.
  final onScriptRan = <void Function(FlowDoc dlg, ScriptNode node)>[];

  /// A Start node of [dlg] began in a normal run of top-level instance
  /// [instance].
  final onStartBegan =
      <void Function(FlowDoc dlg, StartNode node, int instance)>[];

  /// An Exchange node of [dlg] started its chore [controller] in a normal
  /// run of instance [instance]. [last] is true when the node is the
  /// current node of the top-level run and nothing waits in that run's
  /// pending chains. The run then ends once the node's own chain ends.
  final onExchangePlayed =
      <
        void Function(
          FlowDoc dlg,
          ExchangeNode node,
          int instance,
          FlowController controller, {
          required bool last,
        })
      >[];

  /// The engine's "Executing Dialog Node" event: a
  /// visible new node of a normal run (mode 1) opens an event with the
  /// node's id before its begin callback; it ends after the node's first
  /// update. The host logs it (the event log).
  void Function(int nodeId)? onNodeEventBegin;
  void Function()? onNodeEventEnd;

  /// The top-level executor's flags: jump and stop-after.
  static const topFlags = 1 | 2;

  final _instances = SplayTreeMap<int, DlgInstance>();

  /// The running instances by id (read-only; for debug views).
  Iterable<(int, DlgInstance)> get instances =>
      _instances.entries.map((e) => (e.key, e.value));
  int _nextId = 1;
  bool _inUpdate = false;
  final _deferredStops = <(int, bool)>[];

  /// `DlgManager+0x40`: the instance whose Exchange or Chore node is
  /// playing its chore, set only around that Chore::Play, −1 otherwise. Its
  /// lines' subtitles keep it for `SubtitleGetDlgInstanceID` (see
  /// formats/telltale/engine-api/dialog.md, "The dialog instance of a
  /// line").
  int? lastExchangeInstance;

  /// The context-id generator (`DlgManager+0x28`, from 1): `run` takes one,
  /// as do the visibility and evaluation bindings.
  int newContextId() {
    final id = _nextId;
    _nextId = _nextId >= 0x7fffffff ? 1 : _nextId + 1;
    return id;
  }

  /// `DlgRun`: the instance id, or −1 when [start]
  /// names no node. Dialog-begin fires now; the first node steps at the next
  /// [update].
  int run(FlowDoc dlg, DlgStart start) {
    final (node, child) = resolve(dlg, start);
    if (node == null && child == null) return -1;
    final id = newContextId();
    final ctx = DlgContext(this, id);
    final inst = node != null
        ? DlgInstance(ctx, dlg, node)
        : _startChild(ctx, dlg, child!);
    if (inst == null) return -1;
    _instances[id] = inst;
    callbacks.fireList(host, callbacks.dialogBegin, id);
    return id;
  }

  /// A child start: the parent's and the child's instances (a
  /// choice's input conditions take ids), the child executed in mode 1
  /// (finders never see children), then its chain runs. Null when its link
  /// is empty.
  DlgInstance? _startChild(DlgContext ctx, FlowDoc dlg, FlowChild child) {
    final parent = dlg.node(child.parent.id);
    final probe = parent == null ? null : DlgInstance(ctx, dlg, parent);
    final conds = ConditionSetInstance(this, child.conditions);
    if (ctx.mode == 1) noteExecuted(child.visibility, child.id);
    final head = dlg.node(child.link.id);
    final inst = head == null ? null : DlgInstance(ctx, dlg, head);
    conds.release();
    probe?.current?.release();
    return inst;
  }

  /// A start argument's node, else its child.
  (FlowNode?, FlowChild?) resolve(FlowDoc dlg, DlgStart start) {
    // The node, else the first child of the name or id, from the doc's
    // index of its children (perf: every child walked through a generator
    // per ask, also when the node was found; scripts ask every frame).
    switch (start) {
      case DlgStartName(:final crc):
        final node = dlg.nodesNamed(crc).firstOrNull;
        if (node != null) return (node, null);
        return (null, crc == 0 ? null : _childIndex(dlg).byName[crc]);
      case DlgStartId(:final id):
        if (id == nullDlgObjId) return (null, null);
        final node = dlg.node(id);
        if (node != null) return (node, null);
        return (null, _childIndex(dlg).byId[id]);
    }
  }

  static final _childIndexes = HashMap<FlowDoc, _ChildIndex>.identity();

  static _ChildIndex _childIndex(FlowDoc dlg) =>
      _childIndexes[dlg] ??= _ChildIndex(_children(dlg));

  /// `DlgEvaluateToNode`: a throw-away run in mode 2
  /// (3 with [update]) from [start] to the first visible object of class
  /// [typeName]; null when nothing matches or [start] isn't found (then no
  /// context id is taken).
  DlgEvaluation? evaluate(
    FlowDoc dlg,
    DlgStart start,
    String typeName, {
    required bool update,
  }) {
    final f = evaluateTypes(dlg, start, {nodeTypeId(typeName)}, update: update);
    return f == null ? null : DlgEvaluation(f.nodeId, f.dlg, typeName);
  }

  /// [evaluate] to the first visible object of any of the type ids [types]
  /// (Minecraft2.exe's `DlgEvaluateGetNextChore` asks for chore, exchange
  /// and idle nodes).
  DlgEvaluation? evaluateTypes(
    FlowDoc dlg,
    DlgStart start,
    Set<int> types, {
    required bool update,
  }) {
    final finder = NodeFinder(types);
    if (!_find(dlg, start, finder, update: update)) return null;
    final f = finder.found;
    return f == null ? null : DlgEvaluation(f.$2, f.$1, '');
  }

  /// `DlgCollectNodesOfType`: the same throw-away run
  /// without stopping, so every visible [typeName] object it passes, in
  /// visit order; null when none match, the start isn't found or the type
  /// is unknown (no context id is taken for the last two).
  List<(FlowDoc, int)>? collect(
    FlowDoc dlg,
    DlgStart start,
    String typeName, {
    required bool update,
  }) {
    final type = nodeTypeId(typeName);
    if (type == 20) return null;
    final finder = NodeFinder({type}, stopOnFirst: false);
    if (!_find(dlg, start, finder, update: update)) return null;
    return finder.matches.isEmpty ? null : finder.matches;
  }

  /// `DlgNodeGetChildNodes`: [start]'s node's
  /// children (choices, pre, post; cases; elements), keyed `PreChoice` /
  /// `PostChoice` or 1, 2, … over those included; with [visibleOnly] each
  /// child's visibility from its own instance (one context id, a choice's
  /// input ids). Null for a child start, no node, or nothing included.
  List<(Object, FlowChild)>? childNodes(
    FlowDoc dlg,
    DlgStart start, {
    bool visibleOnly = false,
  }) {
    final (node, _) = resolve(dlg, start);
    if (node == null) return null;
    final out = <(Object, FlowChild)>[];
    var k = 0;
    for (final c in nodeChildren(node)) {
      if (visibleOnly && !_childVisible(dlg, c)) continue;
      out.add((
        switch (c.kind) {
          ChildKind.preChoice => 'PreChoice',
          ChildKind.postChoice => 'PostChoice',
          _ => ++k,
        },
        c,
      ));
    }
    return out.isEmpty ? null : out;
  }

  /// `DlgChoicesGetDisplayProps`: per linked,
  /// visible choice of [start]'s node whose link reaches a node with
  /// class-flag bit 0 (Exchange, Logic, Choices; evaluation A), the [keys]
  /// of the choice's and every visited node's own user props up to a Jump
  /// with choiceTransparency 0 (evaluation B; later wins), by child id.
  /// Null for a child start, no node, or nothing included.
  Map<int, Map<int, FlowProp>>? choiceDisplayProps(
    FlowDoc dlg,
    DlgStart start,
    Set<int> keys,
  ) {
    final (node, _) = resolve(dlg, start);
    if (node == null) return null;
    final out = <int, Map<int, FlowProp>>{};
    for (final c in nodeChildren(node)) {
      if (c.kind == ChildKind.preChoice || c.kind == ChildKind.postChoice) {
        continue;
      }
      if (c.link.id == nullDlgObjId) continue;
      if (!_childVisible(dlg, c)) continue;
      final a = NodeFinder.where(
        (d, id) => _classFlag0.contains(d.node(id)?.kind),
      );
      _find(dlg, DlgStartId(c.link.id), a, update: false);
      if (a.found == null) continue;
      final props = <int, FlowProp>{};
      void take(FlowObjectProps p) {
        for (final fp in p.user?.props ?? const <FlowProp>[]) {
          if (keys.contains(fp.key.crc)) props[fp.key.crc] = fp;
        }
      }

      take(c.props);
      final b = NodeFinder.where(
        (d, id) => switch (d.node(id)) {
          final JumpNode j => j.choiceTransparency == 0,
          _ => false,
        },
        onVisit: (d, id) {
          if (d.node(id) case final n?) take(n.props);
        },
        onVisitChild: (d, c) => take(c.props),
      );
      _find(dlg, DlgStartId(c.id), b, update: false);
      out[c.id] = props;
    }
    return out.isEmpty ? null : out;
  }

  /// The kinds whose class-flag word (vfunc[3]) has bit 0; the kinds not
  /// traced are taken as clear (see formats/telltale/dialog-choices.md,
  /// "Evaluation A").
  static const _classFlag0 = {
    NodeKind.exchange,
    NodeKind.logic,
    NodeKind.choices,
  };

  /// A child's visibility from its own instance: one context id, a
  /// choice's input ids (DlgChild.vfunc[6]), then IsVisible.
  bool _childVisible(FlowDoc dlg, FlowChild c) {
    newContextId();
    final conds = c.kind == ChildKind.choice
        ? ConditionSetInstance(this, c.conditions)
        : null;
    final v = isVisible(c.visibility, c.id, dlg: dlg);
    conds?.release();
    return v;
  }

  /// The evaluation runner: a context (one id) in mode 2, or 3
  /// with [update], up to three update rounds; false when [start] isn't
  /// found.
  bool _find(
    FlowDoc dlg,
    DlgStart start,
    NodeFinder finder, {
    required bool update,
  }) {
    final (node, child) = resolve(dlg, start);
    if (node == null && child == null) return false;
    final id = newContextId();
    final ctx = DlgContext(this, id, mode: update ? 3 : 2, finder: finder);
    final inst = node != null
        ? DlgInstance(ctx, dlg, node)
        : _startChild(ctx, dlg, child!);
    if (inst != null) {
      _instances[id] = inst;
      for (var i = 0; i < 3; i++) {
        if (inst.update()) break;
        if (!processCommands(inst, topFlags)) break;
      }
      inst.retire();
      _releaseChoices(inst);
      _instances.remove(id);
    }
    return true;
  }

  /// "First Line": a mode-2 evaluation from [choice] to the
  /// first visible Exchange, then that Exchange's first line.
  int? firstLineLangId(FlowDoc dlg, FlowChild choice) {
    final r = evaluate(dlg, DlgStartId(choice.id), 'exchange', update: false);
    final n = r?.dlg.node(r.nodeId);
    if (n is! ExchangeNode) return null;
    final lines = n.lines?.lines ?? const [];
    for (final e in n.entries) {
      if (e.type != 1) continue;
      for (final l in lines) {
        if (l.key == e.id) return l.langId;
      }
    }
    return null;
  }

  /// `DlgIsObjVisible`: the object's instance (a context id and
  /// its input ids taken), then its visibility; false when not found.
  bool isObjVisible(FlowDoc dlg, DlgStart obj) {
    final (node, child) = resolve(dlg, obj);
    if (node == null && child == null) return false;
    final ctx = DlgContext(this, newContextId());
    if (node != null) {
      final probe = DlgInstance(ctx, dlg, node);
      final v = isVisible(node.visibility, node.id);
      probe.current?.release();
      return v;
    }
    final parent = dlg.node(child!.parent.id);
    final probe = parent == null ? null : DlgInstance(ctx, dlg, parent);
    final conds = ConditionSetInstance(this, child.conditions);
    final v = isVisible(child.visibility, child.id, dlg: dlg);
    conds.release();
    probe?.current?.release();
    return v;
  }

  static Iterable<FlowChild> _children(FlowDoc dlg) sync* {
    for (final f in dlg.folders) {
      yield* f.children;
    }
    for (final n in dlg.nodes) {
      yield* nodeChildren(n);
    }
  }

  /// The frame's `DlgManager::Update`: the choice pass, the executor update
  /// (each unpaused instance in id order, live), the removals, then the stops
  /// deferred during it.
  void update() {
    _inUpdate = true;
    try {
      var n = _copyInstances();
      for (var i = 0; i < n; i++) {
        choicePass(_copy[i]!);
      }
      _copy.fillRange(0, n, null);
      int? last;
      while (true) {
        final id = last == null
            ? _instances.firstKey()
            : _instances.firstKeyAfter(last);
        if (id == null) break;
        last = id;
        final inst = _instances[id]!;
        if (inst.paused || inst.finished) continue;
        if (stepInstance(inst, topFlags)) inst.finished = true;
      }
      n = _copyInstances();
      for (var i = 0; i < n; i++) {
        final inst = _copy[i]!;
        if (inst.finished) _remove(inst);
      }
      _copy.fillRange(0, n, null);
    } finally {
      _inUpdate = false;
    }
    if (_deferredStops.isEmpty) return;
    final stops = [..._deferredStops];
    _deferredStops.clear();
    for (final (id, fire) in stops) {
      stop(id, fire: fire);
    }
  }

  /// [update]'s copy of the instances in key order, kept between frames.
  List<DlgInstance?> _copy = List<DlgInstance?>.filled(4, null);

  /// Copies the instances into [_copy]. Returns their count.
  int _copyInstances() {
    var n = 0;
    for (
      var k = _instances.firstKey();
      k != null;
      k = _instances.firstKeyAfter(k)
    ) {
      if (n == _copy.length) {
        // alloc: more instances than ever before, kept from then on
        _copy = List<DlgInstance?>.filled(n * 2, null)..setRange(0, n, _copy);
      }
      _copy[n++] = _instances[k];
    }
    return n;
  }

  /// S2's CancelChoices: [inst]'s registered choices go. The exe then runs
  /// the choices-changed callbacks, which only `DlgAddCallbackChoicesChanged`
  /// registers and no S2 script calls (formats/s2/dialog.md,
  /// "CancelChoices").
  void cancelChoices(DlgInstance inst) => _releaseChoices(inst);

  /// Releases an instance's choice registrations.
  void _releaseChoices(DlgInstance inst) {
    for (final r in inst.ctx.choices.values) {
      r.release();
    }
    inst.ctx.choices.clear();
  }

  /// `DlgSelectChoice`: selects [choiceId] only if it is one of
  /// [id]'s registered inputs; otherwise a warning.
  void selectChoice(int id, int choiceId) {
    final inst = _instances[id];
    final known =
        inst != null &&
        inst.ctx.choices.values.any(
          (r) => r.choices.any((c) => c.conditions.inputIds.contains(choiceId)),
        );
    if (!known) {
      host.warn('DlgSelectChoice: no choice $choiceId in instance $id');
      return;
    }
    state.inputs[choiceId] = true;
  }

  /// `DlgPreSelectChoice`: [selectChoice], then [id]'s choice pass at once,
  /// so a choice the dialog UI picks before showing anything (the reticle's
  /// verb) is taken in the update that registered it, not the next one
  /// (formats/s2/bindings.md, "Past CaveWonders").
  void preSelectChoice(int id, int choiceId) {
    selectChoice(id, choiceId);
    final inst = _instances[id];
    if (inst != null) choicePass(inst);
  }

  /// `DlgGetChoices`: [id]'s registered choices with an input condition (or,
  /// [timed], with a time condition), in registration order.
  List<DlgChoiceEntry> choices(int id, {bool timed = false}) {
    final inst = _instances[id];
    return inst == null ? const [] : choiceEntries(inst, timed: timed);
  }

  /// `OnInstanceRemoved` (see formats/telltale/dialog-runtime.md, "Instance
  /// removal").
  void _remove(DlgInstance inst) {
    final id = inst.ctx.id;
    _instances.remove(id);
    _releaseChoices(inst);
    host.clearIdleGroup('DlgContext$id');
    callbacks.fireList(host, callbacks.dialogEnd, id);
    for (final s in inst.ctx.retireScripts) {
      host.doString(s);
    }
  }

  /// `DlgStop`: deferred during an update; otherwise the current
  /// node is retired, the finished callbacks fire if [fire], and the
  /// instance is removed. Unknown ids are ignored.
  void stop(int id, {bool fire = true}) {
    if (_inUpdate) {
      _deferredStops.add((id, fire));
      return;
    }
    final inst = _instances[id];
    if (inst == null) return;
    inst.retire();
    if (fire) inst.fireFinished();
    _remove(inst);
  }

  /// `DlgExecutor_StopAll` (scene RemoveAll): every instance
  /// stopped in id order, the finished callbacks not fired.
  void stopAll() {
    for (final id in [..._instances.keys]) {
      stop(id, fire: false);
    }
  }

  /// Registers [fn] on [id]'s finished callbacks (`DlgWait`); false when
  /// the instance doesn't exist.
  bool onFinished(int id, void Function() fn) {
    final inst = _instances[id];
    inst?.onFinished.add(fn);
    return inst != null;
  }

  /// The running instance ids, ascending.
  Iterable<int> get instanceIds => _instances.keys;

  bool isRunning(int id) => _instances.containsKey(id);

  /// `DlgPause`/`DlgResume`: the executor skips a
  /// paused instance; its running node (an Exchange's controller, a Wait's
  /// Time conditions) and its registered choices' Time conditions pause.
  void setPaused(int id, bool paused) {
    final inst = _instances[id];
    if (inst == null) return;
    inst.paused = paused;
    final cur = inst.current;
    paused ? cur?.pause() : cur?.resume();
    for (final r in inst.ctx.choices.values) {
      for (final c in r.choices) {
        paused ? c.conditions.pause() : c.conditions.resume();
      }
    }
  }

  /// `DlgStopAfterNodeCompletes(id, b)`: the instance's flag.
  void stopAfterNodeCompletes(int id, [bool on = true]) =>
      _instances[id]?.stopAfterFlag = on;

  /// The leaf current node: through nested runs.
  FlowNode? currentNode(int id) => _instances[id]?.current?.leaf.node;
  FlowDoc? currentDialog(int id) => _instances[id]?.current?.leaf.dlg;

  /// `DlgGetCurPlaybackController`: the leaf Chore's controller, else the
  /// leaf Exchange's, once played.
  FlowController? currentPlaybackController(int id) =>
      switch (_instances[id]?.current?.leaf) {
        ChoreInstance(:final controller) => controller,
        ExchangeInstance(:final controller) => controller,
        _ => null,
      };

  void setNodeCallback({
    required bool begin,
    required String type,
    String? function,
  }) => callbacks.setNode(begin: begin, type: type, function: function);
  void addDialogBeginCallback(Object? function) =>
      callbacks.dialogBegin.add(function);
  void addDialogEndCallback(Object? function) =>
      callbacks.dialogEnd.add(function);
  void addChoicesAvailableCallback(Object? function) =>
      callbacks.choicesAvailable.add(function);

  /// `DlgVisibilityConditionsOwnerInstance::IsVisible`: the rule
  /// (flags & 1), not died (diesOff), the downstream test, then the script,
  /// which always runs. A child's downstream test needs its doc ([dlg]).
  bool isVisible(FlowVisibility v, int ownerId, {FlowDoc? dlg}) {
    var visible = true;
    final died = state.died(ownerId);
    if (v.flags & 1 != 0 && v.rule != null && !rules.test(v.rule!)) {
      visible = false;
    }
    if (v.diesOff && died) visible = false;
    if (v.downstreamNodeTypeFlags != 0 && !_downstream(v, ownerId, dlg)) {
      visible = false;
    }
    final s = _trim(v.script);
    if (s.isNotEmpty) {
      final chunk = s.contains('return ') ? s : 'return $s\n';
      for (final r in host.visibilityResults(chunk)) {
        final l = r.toLowerCase();
        if (l == 'false' || l == 'nil') visible = false;
      }
    }
    return visible;
  }

  // alloc-cold: only a child with downstream flags runs it (the games' one
  // is Ep205's grid "Look At"), when its choices are evaluated.
  /// A child's downstream visibility: a throw-away mode-2 evaluation from the
  /// child (one context id) finds a node of a type its node type flags name.
  /// Only children with no evaluation
  /// bound occur in the games' data; a node owner's test and a bound are
  /// untraced, and pass (see formats/telltale/dialog-runtime.md,
  /// "Downstream visibility").
  bool _downstream(FlowVisibility v, int ownerId, FlowDoc? dlg) {
    final child = dlg == null || dlg.node(ownerId) != null
        ? null
        : _childIndex(dlg).byId[ownerId];
    if (child == null || v.downstreamMaxNodeEvals >= 0) {
      host.warn(
        'downstream visibility (${v.downstreamNodeTypeFlags}, '
        '${v.downstreamMaxNodeEvals}) of a node or with a bound is not '
        'supported; treated as visible',
      );
      return true;
    }
    final finder = NodeFinder(downstreamTypeIds(v.downstreamNodeTypeFlags));
    _find(dlg!, DlgStartId(ownerId), finder, update: false);
    return finder.found != null;
  }

  /// `NoteExecuted`: a diesOff owner dies.
  void noteExecuted(FlowVisibility v, int ownerId) {
    if (v.diesOff) state.setDied(ownerId);
  }

  static String _trim(String s) {
    bool ws(int c) => c == 0x20 || c == 0x09 || c == 0x0D || c == 0x0A;
    var a = 0, b = s.length;
    while (a < b && ws(s.codeUnitAt(a))) {
      a++;
    }
    while (b > a && ws(s.codeUnitAt(b - 1))) {
      b--;
    }
    return s.substring(a, b);
  }
}

/// A `DlgEvaluateToNode` result: the node found, its dialog, the type
/// asked for.
class DlgEvaluation {
  DlgEvaluation(this.nodeId, this.dlg, this.typeName);
  final int nodeId;
  final FlowDoc dlg;
  final String typeName;
}

/// A node's own children (Choices, Conditional, Sequence, Parallel).
List<FlowChild> nodeChildren(FlowNode n) => switch (n) {
  ChoicesNode() => [...n.choices, ...n.preChoice, ...n.postChoice],
  ConditionalNode() => n.cases,
  SequenceNode() => n.elements,
  ParallelNode() => n.elements,
  _ => const [],
};

/// A doc's children by id and by name, the first of each (the order
/// [DlgManager._children] walks them in).
final class _ChildIndex {
  _ChildIndex(Iterable<FlowChild> children) {
    for (final c in children) {
      byId.putIfAbsent(c.id, () => c);
      byName.putIfAbsent(c.name.crc, () => c);
    }
  }
  final byId = <int, FlowChild>{}, byName = <int, FlowChild>{};
}
