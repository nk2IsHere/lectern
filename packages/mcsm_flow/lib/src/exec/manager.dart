// DlgManager: dialog instances, the frame update, visibility, callbacks
// (docs/formats/dialog-runtime.md; REPORT-executor, REPORT-rules).
import 'dart:collection';

import 'package:mcsm_snap/mcsm_snap.dart';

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

/// A `DlgRun` start argument (0x517d50).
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

/// GameApp.exe's `DlgManager` (0x55aec0) over a [FlowHost].
class DlgManager {
  DlgManager(FlowHost host, {DlgState? state, int Function()? random})
    : this._(
        host,
        state ?? DlgState(),
        random,
        random == null ? XorShift128() : null,
      );

  DlgManager._(this.host, this.state, int Function()? random, this._xor)
    : random = random ?? _xor!.next {
    rules = RuleEngine(host.properties, warn: host.warn);
  }

  /// The engine's global generator (0xda3f94, step 0x640aa0): a uint32 per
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

  /// The engine's "Executing Dialog Node" event (0x7cecdd–0x7ced6e): a
  /// visible new node of a normal run (mode 1) opens an event with the
  /// node's id before its begin callback; it ends after the node's first
  /// update. The host logs it (the event log).
  void Function(int nodeId)? onNodeEventBegin;
  void Function()? onNodeEventEnd;

  /// The top-level executor's flags: jump and stop-after (0x55a93d).
  static const topFlags = 1 | 2;

  final _instances = SplayTreeMap<int, DlgInstance>();

  /// The running instances by id (read-only; for debug views).
  Iterable<(int, DlgInstance)> get instances =>
      _instances.entries.map((e) => (e.key, e.value));
  int _nextId = 1;
  bool _inUpdate = false;
  final _deferredStops = <(int, bool)>[];

  /// `DlgManager+0x40`: the instance whose Exchange or Chore node is
  /// playing its chore, set only around that Chore::Play (Exchange 0x96e258 /
  /// 0x96e34d, its generated chore 0x96e3d9 / 0x96e548, Chore 0x96991c /
  /// 0x9699d2), −1 otherwise. A LanguageRes added to a chore while it holds
  /// an instance tags the chore's controller with `dialog_instance`
  /// (0x626ef0), which the line's subtitle keeps (0x6daa64) and
  /// `SubtitleGetDlgInstanceID` returns [EXE; ORACLE 2026-10-23].
  int? lastExchangeInstance;

  /// A snapshot of the manager: its instances, the id generator, the
  /// callbacks, the dialog state, the rules' inactive names, the generator.
  void snapWrite(SnapWriter w) {
    if (_inUpdate) throw SnapError('a snapshot inside the dialog update');
    w
      ..map(_instances, w.int_, w.ref)
      ..int_(_nextId)
      ..list(_deferredStops, (s) {
        w.int_(s.$1);
        w.boolean(s.$2);
      })
      ..intOrNull(lastExchangeInstance);
    callbacks.snapWrite(w);
    state.snapWrite(w);
    w.strs(rules.inactive);
    final x = _xor;
    w.boolean(x != null);
    if (x != null) {
      w
        ..uint(x.x)
        ..uint(x.y)
        ..uint(x.z)
        ..uint(x.w);
    }
  }

  void snapRead(SnapReader r) {
    _instances.clear();
    final n = r.uint();
    for (var i = 0; i < n; i++) {
      final id = r.int_();
      _instances[id] = r.ref<DlgInstance>();
    }
    _nextId = r.int_();
    r.listInto(_deferredStops, () => (r.int_(), r.boolean()));
    lastExchangeInstance = r.intOrNull();
    callbacks.snapRead(r);
    state.snapRead(r);
    r.setInto(rules.inactive, r.str);
    if (r.boolean()) {
      final x = _xor!;
      x
        ..x = r.uint()
        ..y = r.uint()
        ..z = r.uint()
        ..w = r.uint();
    }
  }

  /// The context-id generator (`DlgManager+0x28`, from 1): `run` takes one,
  /// as do the visibility and evaluation bindings (4d).
  int newContextId() {
    final id = _nextId;
    _nextId = _nextId >= 0x7fffffff ? 1 : _nextId + 1;
    return id;
  }

  /// `DlgRun` (0x70d0c0 → 0x7ca2b0): the instance id, or −1 when [start]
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

  /// 0x7ca740: a child start: the parent's and the child's instances (a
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

  /// A start argument's node, else its child (0x70a3f0).
  (FlowNode?, FlowChild?) resolve(FlowDoc dlg, DlgStart start) {
    final (FlowNode? node, FlowChild? child) = switch (start) {
      DlgStartName(:final crc) => (
        dlg.nodesNamed(crc).firstOrNull,
        _children(dlg).where((c) => c.name.crc == crc && crc != 0).firstOrNull,
      ),
      DlgStartId(:final id) => (
        id == nullDlgObjId ? null : dlg.node(id),
        _children(
          dlg,
        ).where((c) => c.id == id && id != nullDlgObjId).firstOrNull,
      ),
    };
    return node != null ? (node, null) : (null, child);
  }

  /// `DlgEvaluateToNode` (0x70edf0 → 0x7cb940): a throw-away run in mode 2
  /// (3 with [update]) from [start] to the first visible object of class
  /// [typeName]; null when nothing matches or [start] isn't found (then no
  /// context id is taken).
  DlgEvaluation? evaluate(
    FlowDoc dlg,
    DlgStart start,
    String typeName, {
    required bool update,
  }) {
    final finder = NodeFinder({nodeTypeId(typeName)});
    if (!_find(dlg, start, finder, update: update)) return null;
    final f = finder.found;
    return f == null ? null : DlgEvaluation(f.$2, f.$1, typeName);
  }

  /// `DlgCollectNodesOfType` (0x70fa90 → 0x7cbc60): the same throw-away run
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

  /// `DlgNodeGetChildNodes` (0x70df80, REPORT-dlgnodes Q2): [start]'s node's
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
      if (visibleOnly && !_childVisible(c)) continue;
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

  /// `DlgChoicesGetDisplayProps` (0x7119a0, REPORT-dlgnodes Q3): per linked,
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
      if (!_childVisible(c)) continue;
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

  /// The kinds whose class-flag word (vfunc[3]) has bit 0 [EXE 0x6339c0,
  /// 0x635810, 0x53b160; Start, Jump, Text clear]; the other kinds' words
  /// are untraced and taken as clear.
  static const _classFlag0 = {
    NodeKind.exchange,
    NodeKind.logic,
    NodeKind.choices,
  };

  /// A child's visibility from its own instance: one context id, a
  /// choice's input ids (DlgChild.vfunc[6]), then IsVisible.
  bool _childVisible(FlowChild c) {
    newContextId();
    final conds = c.kind == ChildKind.choice
        ? ConditionSetInstance(this, c.conditions)
        : null;
    final v = isVisible(c.visibility, c.id);
    conds?.release();
    return v;
  }

  /// The evaluation runner (0x7cb010): a context (one id) in mode 2, or 3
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

  /// "First Line" (0x7bf3f0): a mode-2 evaluation from [choice] to the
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

  /// `DlgIsObjVisible` (0x710430): the object's instance (a context id and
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
    final v = isVisible(child.visibility, child.id);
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
      for (final inst in [..._instances.values]) {
        choicePass(inst);
      }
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
      for (final inst in [..._instances.values]) {
        if (inst.finished) _remove(inst);
      }
    } finally {
      _inUpdate = false;
    }
    final stops = [..._deferredStops];
    _deferredStops.clear();
    for (final (id, fire) in stops) {
      stop(id, fire: fire);
    }
  }

  /// Releases an instance's choice registrations.
  void _releaseChoices(DlgInstance inst) {
    for (final r in inst.ctx.choices.values) {
      r.release();
    }
    inst.ctx.choices.clear();
  }

  /// `DlgSelectChoice` (0x70a790): selects [choiceId] only if it is one of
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

  /// `DlgGetChoices`: [id]'s registered choices with an input condition (or,
  /// [timed], with a time condition), in registration order.
  List<DlgChoiceEntry> choices(int id, {bool timed = false}) {
    final inst = _instances[id];
    return inst == null ? const [] : choiceEntries(inst, timed: timed);
  }

  /// `OnInstanceRemoved` (0x55aef0).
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

  /// `DlgStop` (0x7cab40): deferred during an update; otherwise the current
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

  /// `DlgExecutor_StopAll` (0x7c9d00, scene RemoveAll): every instance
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

  /// `DlgPause`/`DlgResume` (0x7cac70/0x7cae40): the executor skips a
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

  /// `DlgStopAfterNodeCompletes(id, b)` (0x7cdf60): the instance's flag.
  void stopAfterNodeCompletes(int id, [bool on = true]) =>
      _instances[id]?.stopAfterFlag = on;

  /// The leaf current node (0x70a240): through nested runs.
  FlowNode? currentNode(int id) => _instances[id]?.current?.leaf.node;
  FlowDoc? currentDialog(int id) => _instances[id]?.current?.leaf.dlg;

  /// `DlgGetCurPlaybackController` (0x70b740): the leaf Chore's controller
  /// (cast at 0x70b824), else the leaf Exchange's (0x70b883), once played.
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

  /// `DlgVisibilityConditionsOwnerInstance::IsVisible` (0x9e2ea0): the rule
  /// (flags & 1), not died (diesOff), the downstream test, then the script,
  /// which always runs.
  bool isVisible(FlowVisibility v, int ownerId) {
    var visible = true;
    final died = state.died(ownerId);
    if (v.flags & 1 != 0 && v.rule != null && !rules.test(v.rule!)) {
      visible = false;
    }
    if (v.diesOff && died) visible = false;
    if (v.downstreamNodeTypeFlags != 0) {
      host.warn(
        'downstream visibility (${v.downstreamNodeTypeFlags}) is not supported; treated as visible',
      );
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

  /// `NoteExecuted` (0x9e2dc0): a diesOff owner dies.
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
