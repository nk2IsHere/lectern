// DlgManager: dialog instances, the frame update, visibility, callbacks
// (docs/formats/dialog-runtime.md; REPORT-executor, REPORT-rules).
import 'dart:collection';

import '../model/conditions.dart';
import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'commands.dart';
import 'host.dart';
import 'instance.dart';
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
  DlgManager(this.host, {DlgState? state}) : state = state ?? DlgState() {
    rules = RuleEngine(host.properties, warn: host.warn);
  }

  final FlowHost host;
  final DlgState state;
  late final RuleEngine rules;
  final callbacks = DlgCallbacks();

  /// The top-level executor's flags: jump and stop-after (0x55a93d).
  static const topFlags = 1 | 2;

  final _instances = SplayTreeMap<int, DlgInstance>();
  int _nextId = 1;
  bool _inUpdate = false;
  final _deferredStops = <int>[];

  /// The instance of the latest Exchange that played (`DlgManager+0x40`).
  int? lastExchangeInstance;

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
    final node = _resolveNode(dlg, start);
    if (node == null) return -1;
    final id = newContextId();
    _instances[id] = DlgInstance(DlgContext(this, id), dlg, node);
    callbacks.fireList(host, callbacks.dialogBegin, id);
    return id;
  }

  FlowNode? _resolveNode(FlowDoc dlg, DlgStart start) {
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
    if (node != null) return node;
    if (child != null) {
      host.warn(
        'DlgRun of a child (${u64Decimal(child.id)} in ${dlg.dlog}) is not supported',
      );
    }
    return null;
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
    stops.forEach(stop);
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

  /// `DlgStop`: deferred during an update; otherwise the current node is
  /// retired and the instance removed. Unknown ids are ignored.
  void stop(int id) {
    if (_inUpdate) {
      _deferredStops.add(id);
      return;
    }
    final inst = _instances[id];
    if (inst == null) return;
    inst.retire();
    _remove(inst);
  }

  /// `DlgExecutor_StopAll` (0x7c9d00, scene RemoveAll): every instance
  /// stopped, in id order.
  void stopAll() {
    for (final id in [..._instances.keys]) {
      stop(id);
    }
  }

  /// The running instance ids, ascending.
  Iterable<int> get instanceIds => _instances.keys;

  bool isRunning(int id) => _instances.containsKey(id);

  void setPaused(int id, bool paused) => _instances[id]?.paused = paused;

  /// `DlgStopAfterNodeCompletes`: a stop-after command (priority 1000).
  void stopAfterNodeCompletes(int id) =>
      _instances[id]?.ctx.queue.post(DlgCommand(DlgCommandType.stopAfter));

  FlowNode? currentNode(int id) => _instances[id]?.current?.node;
  FlowDoc? currentDialog(int id) => _instances[id]?.current?.dlg;

  /// `DlgGetCurPlaybackController`: the latest Exchange's controller.
  FlowController? currentPlaybackController(int id) =>
      _instances[id]?.ctx.controller;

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

/// A node's own children (Choices, Conditional, Sequence, Parallel).
List<FlowChild> nodeChildren(FlowNode n) => switch (n) {
  ChoicesNode() => [...n.choices, ...n.preChoice, ...n.postChoice],
  ConditionalNode() => n.cases,
  SequenceNode() => n.elements,
  ParallelNode() => n.elements,
  _ => const [],
};
