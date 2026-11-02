// DlgNodeInstance<Kind> (docs/formats/dialog-runtime.md, "Node kinds").
import 'package:mcsm_snap/mcsm_snap.dart';

import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'commands.dart';
import 'conditions.dart';
import 'host.dart';
import 'instance.dart';
import 'manager.dart';
import 'snap_refs.dart';
import 'state.dart';

/// One activation of a node: status 1 new, 2 running, 3 done.
abstract class NodeInstance {
  NodeInstance(this.inst, this.dlg, this.node);
  final DlgInstance inst;
  final FlowDoc dlg;
  final FlowNode node;
  int status = 1;

  DlgManager get m => inst.ctx.manager;
  FlowHost get host => m.host;

  /// The context's run mode (1 run, 2/3 evaluation).
  int get mode => inst.ctx.mode;

  /// The current node through nested runs (a Conditional's or a
  /// jump-and-return Jump's), 0x70a240's `vfunc[7]`.
  NodeInstance get leaf => this;

  /// `DlgPause`/`DlgResume` of the running node.
  void pause() {}
  void resume() {}

  /// Kinds whose update starts with a visibility test (REPORT-rules Q9).
  bool get prologue => true;

  /// The node's update (after the prologue): the new status.
  int step();

  /// Retire (vfunc 14, Stop).
  void stop() {}

  /// Released (destructors: input ids).
  void release() {}

  void count() => m.state.countExecution(node.id);
}

NodeInstance createNodeInstance(DlgInstance inst, FlowDoc dlg, FlowNode node) =>
    switch (node) {
      StartNode() ||
      TextNode() ||
      NotesNode() ||
      MarkerNode() => _Simple(inst, dlg, node),
      ExitNode() => _Exit(inst, dlg, node),
      LogicNode() => _Logic(inst, dlg, node),
      ScriptNode() => _Script(inst, dlg, node),
      IdleNode() => _Idle(inst, dlg, node),
      ExchangeNode() => ExchangeInstance(inst, dlg, node),
      WaitNode() => _Wait(inst, dlg, node),
      JumpNode() => _Jump(inst, dlg, node),
      ConditionalNode() => _Conditional(inst, dlg, node),
      ChoicesNode() => _Choices(inst, dlg, node),
      SequenceNode() => _Sequence(inst, dlg, node),
      ChoreNode() => ChoreInstance(inst, dlg, node),
      ParallelNode() => _Parallel(inst, dlg, node),
    };

class _Simple extends NodeInstance {
  _Simple(super.inst, super.dlg, super.node);
  @override
  bool get prologue => false;
  @override
  int step() {
    if (status == 1 && mode != 2) count();
    return 3;
  }
}

/// Exit (0x96e840; no visibility prologue). Run mode: counts, posts a
/// stop-after command (type 3, priority 1000 [0xc626c8], 0x7d03c0) and
/// stays at status 2, so it gets no end callback and no `NoteExecuted`. The
/// top-level executor (flags 1|2) takes the command in the same step loop
/// and releases its current node (0x7cdd80); the next `Update` finds none
/// and the instance ends (dialog-end callbacks, retire scripts). Nested runs
/// can't take a type 3, so an Exit in a case, element or jump-and-return
/// chain ends the whole top-level instance too. Mode 2 halts the walk
/// (status 2, no count); mode 3 counts and walks past it.
class _Exit extends NodeInstance {
  _Exit(super.inst, super.dlg, super.node);
  @override
  bool get prologue => false;
  @override
  int step() {
    switch (mode) {
      case 2:
        return 2;
      case 3:
        if (status == 1) count();
        return 3;
      default:
        if (status == 1) {
          count();
          inst.ctx.queue.post(DlgCommand(DlgCommandType.stopAfter));
        }
        return 2;
    }
  }
}

/// An evaluation's update of a kind that does its work in mode 1 only:
/// status 3 at once, counted in mode 3.
int _evaluated(NodeInstance n) {
  if (n.status == 1 && n.mode == 3) n.count();
  return 3;
}

class _Logic extends NodeInstance {
  _Logic(super.inst, super.dlg, LogicNode super.node);
  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      m.rules.execute((node as LogicNode).rule);
      for (final f in m.onLogicRan) {
        f(dlg, node as LogicNode);
      }
    }
    return 3;
  }
}

class _Script extends NodeInstance {
  _Script(super.inst, super.dlg, ScriptNode super.node);
  FlowThread? _thread;
  ScriptNode get _n => node as ScriptNode;

  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      if (_n.script == '') return 3;
      if (_n.executeOnRetire) {
        inst.ctx.retireScripts.add(_n.script);
        return 3;
      }
      _thread = host.startScript(_n.script);
      if (!_n.blocking) return 3;
    }
    return (_thread?.finished ?? true) ? 3 : 2;
  }
}

class _Idle extends NodeInstance {
  _Idle(super.inst, super.dlg, IdleNode super.node);
  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      final n = node as IdleNode;
      host.setIdle(
        'DlgContext${inst.ctx.id}',
        n.slot,
        n.idle,
        style: n.overrideOptionStyle == 2 ? n.transitionStyleOverride : 1,
        time: n.overrideOptionTime == 2 ? n.transitionTimeOverride : -1.0,
      );
    }
    return 3;
  }
}

class ExchangeInstance extends NodeInstance {
  ExchangeInstance(super.inst, super.dlg, ExchangeNode super.node);
  FlowController? controller;

  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      final n = node as ExchangeNode;
      // cvttss2si: truncation toward zero (0x96e329). DlgManager+0x40 holds
      // the instance only around the Chore::Play (0x96e258 / 0x96e34d), so
      // the chore's lines are tagged with it (LanguageRes 0x626ef0).
      m.lastExchangeInstance = inst.ctx.id;
      controller = host.playExchange(n, n.priority.truncate());
      m.lastExchangeInstance = -1;
      if (controller == null) {
        // An exchange with neither a chore nor a line plays nothing in the
        // exe either (0x96e1e3, 0x96ddc0). A chore handle with no name is
        // one no file of the install answers (the slicer names every one):
        // missing to the game too, so not warned (Ep108 env_arenaWalls
        // 64e4075af2bcdd37, chore e7c78a30f14d8471, no lines).
        if ((!n.chore.isNull && (n.chore.file ?? '').isNotEmpty) ||
            n.entries.any((e) => e.type == 1)) {
          host.warn(
            'exchange ${n.id.toRadixString(16)} played nothing (${n.chore})',
          );
        }
        return 3;
      }
      inst.ctx.controller = controller;
      return 2;
    }
    return controller!.finished ? 3 : 2;
  }

  @override
  void stop() {
    final c = controller;
    if (c != null && !c.finished) c.stopAndKill();
  }

  @override
  void pause() => controller?.pause();

  @override
  void resume() => controller?.resume();
}

class _Wait extends NodeInstance {
  _Wait(super.inst, super.dlg, WaitNode super.node)
    : _set = ConditionSetInstance(inst.ctx.manager, node.conditions);
  _Wait._snap(super.inst, super.dlg, WaitNode super.node, this._set);
  final ConditionSetInstance _set;

  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) count();
    return _set.test() ? 3 : 2;
  }

  @override
  void release() => _set.release();

  @override
  void pause() => _set.pause();

  @override
  void resume() => _set.resume();
}

/// A nested run (the jump-and-return Jump's and the Conditional's organizer,
/// 0x9f1700; each Parallel element's executor): one instance sharing the
/// context, stepped at once on creation (`runNow`) and then from its owner's
/// update, with no dialog callbacks, idle clearing or retire scripts.
class Organizer {
  Organizer(DlgContext ctx, this.flags, FlowDoc dlg, FlowNode start)
    : inst = DlgInstance(ctx, dlg, start, nested: true);
  Organizer._snap(this.inst, this.flags);
  final DlgInstance inst;
  final int flags;
  bool done = false;

  /// Steps the nested instance; true once it has ended.
  bool step() {
    if (!done && stepInstance(inst, flags)) done = true;
    return done;
  }

  void stop() {
    inst.retire();
    done = true;
  }
}

/// `DlgNodeJump::GetTarget` (0x635440).
(FlowDoc, FlowNode)? jumpTarget(DlgManager m, FlowDoc dlg, JumpNode j) {
  switch (j.targetClass) {
    case 1:
      final d = j.jumpToDlg.isNull ? dlg : (m.host.dialog(j.jumpToDlg) ?? dlg);
      if (j.jumpToName.crc == 0) return null;
      final n = d.nodesNamed(j.jumpToName.crc).firstOrNull;
      return n == null ? null : (d, n);
    case 2:
      final p = parentOf(dlg, j);
      return p == null ? null : (dlg, p);
    case 3:
      final p = parentOf(dlg, j);
      var n = p == null ? null : dlg.node(p.next.id);
      for (var guard = 0; n != null && guard <= dlg.nodes.length; guard++) {
        if (n is WaitNode) {
          final t = dlg.node(n.next.id);
          return t == null ? null : (dlg, t);
        }
        n = dlg.node(n.next.id);
      }
      return null;
    default:
      return null;
  }
}

/// The node owning the child chain [n] is in: walk `prev` to the chain head
/// (a child id), then the child's `parent`.
FlowNode? parentOf(FlowDoc dlg, FlowNode n) {
  var id = n.prev.id;
  for (var guard = 0; guard <= dlg.nodes.length; guard++) {
    final p = dlg.node(id);
    if (p == null) break;
    id = p.prev.id;
  }
  for (final o in dlg.nodes) {
    for (final c in nodeChildren(o)) {
      if (c.id == id) return dlg.node(c.parent.id);
    }
  }
  return null;
}

class _Jump extends NodeInstance {
  _Jump(super.inst, super.dlg, JumpNode super.node);
  JumpNode get _j => node as JumpNode;
  Organizer? _nested;
  DlgCommand? _return;

  @override
  int step() {
    final j = _j;
    if (status == 1) {
      // Behaviours 1 and 3 count in every mode (0x96fa8f); 2 in modes 1, 3.
      if (j.behavior != 2 || mode != 2) count();
      if (mode == 1) m.noteExecuted(j.visibility, j.id);
      if (j.behavior == 3) {
        inst.ctx.queue.post(
          _return = DlgCommand(DlgCommandType.ret, owner: this),
        );
        return 2;
      }
      final t = jumpTarget(m, dlg, j);
      if (t == null) return 3;
      final (d, target) = t;
      if (j.visibilityBehavior == 2) {
        // 0x96f290: a throw-away instance of the target, then its visibility.
        final probe = createNodeInstance(inst, d, target);
        final visible = m.isVisible(target.visibility, target.id);
        probe.release();
        if (!visible) return 3;
      }
      if (j.behavior == 2) {
        _nested = Organizer(inst.ctx, 1 | 4, d, target);
        return _nested!.step() ? 3 : 2;
      }
      if (j.behavior != 1) {
        host.warn(
          'jump behaviour ${j.behavior} at ${u64Decimal(j.id)} is unknown',
        );
        return 3;
      }
      inst.ctx.queue.post(
        DlgCommand(DlgCommandType.jump, dlg: d, target: target.id),
      );
      return 2;
    }
    if (_nested != null) return _nested!.step() ? 3 : 2;
    if (_return != null && identical(inst.ctx.queue.head, _return)) {
      inst.ctx.queue.pop();
      return 3;
    }
    return 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}

class _Conditional extends NodeInstance {
  _Conditional(super.inst, super.dlg, ConditionalNode super.node);
  Organizer? _nested;

  @override
  int step() {
    if (status == 1) {
      if (mode != 2) count();
      for (final c in (node as ConditionalNode).cases) {
        if (!m.isVisible(c.visibility, c.id)) continue;
        final first = dlg.node(c.link.id);
        if (first == null) continue;
        if (mode != 2) {
          m.callbacks.fireNode(
            host,
            begin: true,
            type: 23,
            dlg: dlg,
            objectId: c.id,
            instance: 0,
            count: 0,
          );
          m.noteExecuted(c.visibility, c.id);
        }
        inst.ctx.finder?.onVisitChild?.call(dlg, c);
        _nested = Organizer(inst.ctx, 0, dlg, first);
        return _nested!.step() ? 3 : 2;
      }
      return 3;
    }
    return (_nested?.step() ?? true) ? 3 : 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}

class _Choices extends NodeInstance {
  _Choices(super.inst, super.dlg, ChoicesNode super.node);
  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      return registerChoices(inst, dlg, node as ChoicesNode);
    }
    return 3;
  }
}

/// Chore (0x969730): plays `mChore` like an Exchange plays its own, with
/// the ChorePlayer slots (tick 0x7d3fc0, Stop 0x7d4010, pause/resume
/// 0x7d3f90/0x7d3fa0). Mode 2: done at once, uncounted; mode 3: counted,
/// done. Run mode, status 1: count; a chore that doesn't load is done (status
/// 3 is set first, 0x96985e); otherwise `DlgManager+0x40` = the instance id
/// for the play and −1 after it [0x96991c, 0x9699d2], `Chore::Play` at
/// `mPriority` (an int, +0xe4), looping per `mLooping` (+0xe8), the
/// controller registered as current (0x7d4220), status 2. Done once the
/// controller's finished flag (0x1000) is set, as an Exchange: a looping
/// chore never finishes, so its node holds the chain until a jump, stop or
/// `DlgStop` retires it (Stop + Kill, no fade).
class ChoreInstance extends NodeInstance {
  ChoreInstance(super.inst, super.dlg, ChoreNode super.node);
  FlowController? controller;

  @override
  int step() {
    if (mode == 2) return 3;
    if (mode == 3) {
      if (status == 1) count();
      return 3;
    }
    if (status == 1) {
      count();
      final n = node as ChoreNode;
      if (n.chore.isNull) return 3;
      m.lastExchangeInstance = inst.ctx.id;
      controller = host.playChore(n, n.priority);
      m.lastExchangeInstance = -1;
      if (controller == null) {
        host.warn('chore node ${u64Decimal(n.id)} played nothing (${n.chore})');
        return 3;
      }
      inst.ctx.controller = controller;
      return 2;
    }
    return controller!.finished ? 3 : 2;
  }

  @override
  void stop() {
    final c = controller;
    if (c != null && !c.finished) c.stopAndKill();
  }

  @override
  void pause() => controller?.pause();

  @override
  void resume() => controller?.resume();
}

/// A Sequence element's instance (`ElemInstance`, ctor 0x9711c0): its
/// child id and remaining plays.
class _Elem {
  _Elem(this.id, this.remaining);
  final int id;
  int remaining;
}

/// Sequence (`DlgNodeInstanceSequence`; update 0x9716e0 is the
/// Conditional's: visibility prologue, then the organizer 0x9f1700, whose
/// `GetTarget` is 0x973900). Each visit plays at most one element: the
/// organizer counts (modes 1, 3), takes the target element's chain and runs
/// it nested (flags 0, like a Conditional's), and the node is done when that
/// run ends; no target → done at once. The element choice and its bookkeeping
/// persist per node id in the dialog state ([SequenceState]): an instance
/// loads it when created (Init 0x9738b0 → 0x973520) and saves it after each
/// change.
class _Sequence extends NodeInstance {
  _Sequence(super.inst, super.dlg, SequenceNode super.node) {
    _init();
  }
  _Sequence._snap(super.inst, super.dlg, SequenceNode super.node);
  SequenceNode get _n => node as SequenceNode;
  Organizer? _nested;

  // The working copy (+0x88..+0xac).
  int _cycles = 0, _index = 0, _uses = 0;
  bool _finished = false;
  int? _finalShuffle;
  final _elems = <_Elem>[];

  /// A look-ahead copy ([sequencePeekTarget]): nothing is saved, and a
  /// shuffle that would draw leaves [_undecided] set instead.
  bool _dry = false, _undecided = false;

  /// 0x9738b0 → 0x973520: a fresh state is rebuilt and saved, a saved one
  /// loaded; then a mode-2 `GetTarget` (no play) settles the current element,
  /// and the state is saved.
  void _init() {
    if (!m.state.sequences.containsKey(node.id)) {
      _reset();
    } else {
      _load();
    }
    _getTarget(2);
    _save();
  }

  /// vfunc 16 (0x973a90).
  void _save() {
    if (_dry) return;
    final s = SequenceState()
      ..completeCycles = _cycles
      ..index = _index
      ..finished = _finished
      ..finalShuffle = _finalShuffle
      ..usesInCycle = _uses;
    s.elems.addAll([
      for (final e in _elems) SequenceElemState(e.id, e.remaining),
    ]);
    m.state.sequences[node.id] = s;
  }

  /// vfunc 15 (0x973d40): the saved fields and elements; a stale element
  /// list (0x971e10) or one that no longer matches the node's elements
  /// (0x971ee0) is rebuilt.
  void _load() {
    final s = m.state.sequences[node.id]!;
    _cycles = s.completeCycles;
    _index = s.index;
    _finished = s.finished;
    _finalShuffle = s.finalShuffle;
    _uses = s.usesInCycle;
    _elems
      ..clear()
      ..addAll([for (final e in s.elems) _Elem(e.childId, e.remaining)]);
    if (_stale() || !_matches()) _reset();
  }

  /// 0x971e10: an element left the node, or a −1 (indefinitely) on a
  /// non-indefinite element that isn't the final one of a
  /// repeat-final sequence.
  bool _stale() {
    for (var i = 0; i < _elems.length; i++) {
      final c = _element(_elems[i]);
      if (c == null) return true;
      if (c.repeat == 1) continue;
      if (_elems[i].remaining != -1) continue;
      if (i != _elems.length - 1 || _n.lifetimeMode != 3) return true;
    }
    return false;
  }

  /// 0x971ee0: the same count, every id still one of the node's elements.
  bool _matches() {
    if (_n.elements.length != _elems.length) return false;
    return _elems.every((e) => _n.elements.any((c) => c.id == e.id));
  }

  /// The element child (0x971060, a cast of the instance's child).
  FlowChild? _element(_Elem e) {
    for (final c in _n.elements) {
      if (c.id == e.id) return c;
    }
    return null;
  }

  /// Snapshot (0x970f10, write-only), clear (0x972090), rebuild (0x9723e0),
  /// uses = 0, save.
  void _reset() {
    _elems.clear();
    _rebuild();
    _uses = 0;
    _save();
  }

  /// 0x9723e0: First-position elements in order, then the unspecified ones
  /// (Sequential: in order; Shuffle: drawn at random, the first draw never
  /// the last cycle's final shuffled element), then Last-position ones. A
  /// repeat-final sequence's last element repeats indefinitely. Index 0.
  void _rebuild() {
    final first = <_Elem>[], last = <_Elem>[], other = <_Elem>[];
    for (final c in _n.elements) {
      // ElemInstance ctor 0x9711c0 (0x9712c8–0x9712e3): eIndefinitely (1)
      // → −1; eOne..eSix (2..7) → value − 1 (dec eax), so eOne plays once;
      // others leave +0x60 at 0 (INFERRED).
      final r = c.repeat ?? 0;
      final e = _Elem(c.id, r == 1 ? -1 : (r >= 2 && r < 8 ? r - 1 : 0));
      switch (c.playPosition) {
        case 2:
          first.add(e);
        case 3:
          last.add(e);
        default:
          other.add(e);
      }
    }
    _elems.addAll(first);
    switch (_n.playbackMode) {
      case 1:
        _elems.addAll(other);
      case 2:
        if (_dry && other.length > 1) {
          _undecided = true;
          return;
        }
        if (other.isNotEmpty) {
          var avoid = other.length > 1 && _finalShuffle != null;
          while (other.isNotEmpty) {
            final r = m.random() % other.length;
            if (avoid && other[r].id == _finalShuffle) continue;
            avoid = false;
            _elems.add(other.removeAt(r));
          }
          _finalShuffle = _elems.last.id;
        }
    }
    _elems.addAll(last);
    if (_n.lifetimeMode == 3 && _elems.isNotEmpty) _elems.last.remaining = -1;
    _index = 0;
  }

  /// 0x971af0: none once finished or off the end.
  _Elem? _current() => _finished || _index < 0 || _index >= _elems.length
      ? null
      : _elems[_index];

  /// 0x971520: the element is visible and has plays left (or is
  /// indefinite).
  bool _playable(_Elem e) {
    final c = _element(e);
    if (c == null) return false;
    if (!m.isVisible(c.visibility, c.id)) return false;
    return e.remaining > 0 || e.remaining == -1;
  }

  /// 0x971c20.
  bool _curPlayable() {
    final e = _current();
    return e != null && _playable(e);
  }

  /// 0x9735a0: moves to the next playable element; at the end of the list
  /// a single sequence finishes, the others rebuild (at most twice per
  /// call).
  bool _pickNext() {
    if (_n.elements.isEmpty) return false;
    final cur = _current();
    if (cur == null) {
      _reset();
      final e = _current();
      if (e == null) return false;
      if (_playable(e)) return true;
    } else {
      _playable(cur); // evaluated, unused (0x973739)
    }
    _index++;
    var resets = 0;
    while (resets <= 1) {
      if (_index >= _elems.length) {
        if (_uses > 0) _cycles++;
        if (_n.lifetimeMode == 2) {
          _finished = true;
          _index = 0;
          return false;
        }
        _reset();
        resets++;
        continue;
      }
      if (_playable(_elems[_index])) return true;
      _index++;
    }
    return false;
  }

  /// 0x971cc0: one play of the current element; the element dies off
  /// (`NoteExecuted`) when its plays run out.
  bool _consume({required bool note}) {
    final e = _current();
    if (e == null) return false;
    final c = _element(e);
    if (c == null) return false;
    var stay = false;
    if (e.remaining > 0) {
      e.remaining--;
      stay = e.remaining > 0;
    } else if (e.remaining == -1) {
      stay = true;
    } else {
      return false;
    }
    if (!stay && note) m.noteExecuted(c.visibility, c.id);
    _uses++;
    return true;
  }

  /// `GetTarget` (0x973900): the current playable element (else the next
  /// one); in modes 1 and 3 it is played (consumed) and the next one
  /// settled.
  FlowChild? _getTarget(int mode) {
    if (_finished) return null;
    var ok = _curPlayable();
    if (!ok) {
      ok = _pickNext();
      _save();
    }
    FlowChild? target;
    if (ok) {
      final e = _current();
      target = e == null ? null : _element(e);
    }
    if (mode == 1 || mode == 3) {
      if (ok) {
        _consume(note: true);
        if (!_curPlayable()) _pickNext();
      }
      _save();
    }
    return target;
  }

  @override
  int step() {
    if (status == 1) {
      if (mode != 2) count();
      final t = _getTarget(mode);
      final first = t == null ? null : dlg.node(t.link.id);
      if (first == null) return 3;
      inst.ctx.finder?.onVisitChild?.call(dlg, t!);
      _nested = Organizer(inst.ctx, 0, dlg, first);
      return _nested!.step() ? 3 : 2;
    }
    return (_nested?.step() ?? true) ? 3 : 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}

/// The element a Sequence's `GetTarget` would settle on now, as a mode-2
/// evaluation's Init (0x9738b0: load or rebuild, then a mode-2 GetTarget)
/// finds it, from the saved state (or a fresh build), without saving
/// anything. Null when there is none, or when a fresh shuffle would have to
/// draw (registration's Evaluation B walk, [presentationProps]; no S1
/// shuffled sequence holds presentation keys).
FlowChild? sequencePeekTarget(
  DlgInstance inst,
  FlowDoc dlg,
  SequenceNode node,
) {
  final s = _Sequence._snap(inst, dlg, node).._dry = true;
  if (s.m.state.sequences.containsKey(node.id)) {
    s._load();
  } else {
    s._reset();
  }
  final t = s._undecided ? null : s._getTarget(2);
  return s._undecided ? null : t;
}

/// Parallel (`DlgNodeInstanceParallel`, vtable 0xc623dc): every element
/// visible when the instance is made runs its chain at the same time, each in
/// an executor of its own, and the node is done once all of them have ended.
///
/// - **Init** (vfunc 4 = 0x975d60 → 0x975610, run by `CreateInstance` for
///   every instance, look-aheads and probes included): one `ElemInstance`
///   (vfunc 8 = 0x975050) per element in child order, kept only if the
///   element is visible (0x974be0 → the element's `IsVisible`), each with a
///   new `DlgExecutor` (0x7cc920: flags 0, so its run takes no jump, return
///   or stop-after; they stay queued for the top level). `mElemUseCriteria`
///   (+0x110) is never read.
/// - **Update** (0x974d80): the usual visibility prologue and finder check.
///   Status 1: count (modes 1, 3), then, in every mode, each kept element's
///   chain starts in its executor, nested in the shared context, and is
///   stepped at once (`RunDlg` 0x7ca2b0 with `runNow` 1 [0x974f7f]), in
///   element order; status 2 even when every chain ended at once or there is
///   none, so the node takes at least one more update. Later updates run each
///   executor's update (0x7cb3d0) in element order and are done (3) when the
///   executors hold no instance between them [0x97501c].
/// - No child callback and no `NoteExecuted` for elements.
/// - **Retire** (vfunc 9 = 0x974860): stops every element executor
///   (0x7c9d00), then the base Stop (a no-op).
/// - The leaf (vfunc 7) is the base 0x7bde30, the Parallel itself: the
///   leaf queries don't follow its element runs, so
///   `DlgGetCurPlaybackController` is nil while it runs. Pause and resume
///   (vfuncs 10, 11) are the base no-ops.
class _Parallel extends NodeInstance {
  _Parallel(super.inst, super.dlg, ParallelNode super.node) {
    for (final c in (node as ParallelNode).elements) {
      if (m.isVisible(c.visibility, c.id)) _elements.add(c);
    }
  }
  _Parallel._snap(super.inst, super.dlg, ParallelNode super.node);

  /// The elements kept by Init (+0x5c), in child order.
  final _elements = <FlowChild>[];

  /// Their runs (the executors, +0x6c), started at status 1.
  final _runs = <Organizer>[];

  @override
  int step() {
    if (status == 1) {
      if (mode != 2) count();
      for (final c in _elements) {
        // A missing chain start: RunDlg makes no instance (0x7ca324).
        final first = dlg.node(c.link.id);
        if (first == null) continue;
        final run = Organizer(inst.ctx, 0, dlg, first);
        _runs.add(run);
        run.step();
      }
      return 2;
    }
    var running = false;
    for (final run in _runs) {
      if (!run.step()) running = true;
    }
    return running ? 2 : 3;
  }

  @override
  void stop() {
    for (final run in _runs) {
      run.stop();
    }
  }
}

// --- Snapshots ---------------------------------------------------------------

/// Adds the codecs of the node instances (and their organizers, choices,
/// commands) to [reg].
void registerNodeInstanceSnap(SnapRegistry reg) {
  void node<T extends NodeInstance>(
    String tag,
    T Function(DlgInstance inst, FlowDoc dlg, FlowNode node, SnapReader r)
    make, {
    void Function(SnapWriter w, T o)? writeNew,
    void Function(SnapWriter w, T o)? write,
    void Function(SnapReader r, T o)? read,
  }) => reg.codec<T>(
    tag,
    writeNew: (w, o) {
      w
        ..ref(o.inst)
        ..ref(o.dlg)
        ..int_(o.node.id);
      writeNew?.call(w, o);
    },
    make: (r) {
      final inst = r.ref<DlgInstance>();
      final dlg = r.ref<FlowDoc>();
      return make(inst, dlg, flowNode(dlg, r.int_()), r);
    },
    write: (w, o) {
      w.int_(o.status);
      write?.call(w, o);
    },
    read: (r, o) {
      o.status = r.int_();
      read?.call(r, o);
    },
  );

  node<_Simple>('flow.Simple', (i, d, n, _) => _Simple(i, d, n));
  node<_Exit>('flow.Exit', (i, d, n, _) => _Exit(i, d, n));
  node<_Logic>('flow.Logic', (i, d, n, _) => _Logic(i, d, n as LogicNode));
  node<_Script>(
    'flow.Script',
    (i, d, n, _) => _Script(i, d, n as ScriptNode),
    write: (w, o) => w.ref(o._thread),
    read: (r, o) => o._thread = r.ref<FlowThread?>(),
  );
  node<_Idle>('flow.Idle', (i, d, n, _) => _Idle(i, d, n as IdleNode));
  node<ExchangeInstance>(
    'flow.Exchange',
    (i, d, n, _) => ExchangeInstance(i, d, n as ExchangeNode),
    write: (w, o) => w.ref(o.controller),
    read: (r, o) => o.controller = r.ref<FlowController?>(),
  );
  node<ChoreInstance>(
    'flow.Chore',
    (i, d, n, _) => ChoreInstance(i, d, n as ChoreNode),
    write: (w, o) => w.ref(o.controller),
    read: (r, o) => o.controller = r.ref<FlowController?>(),
  );
  node<_Wait>(
    'flow.Wait',
    (i, d, n, r) => _Wait._snap(
      i,
      d,
      n as WaitNode,
      ConditionSetInstance.snapRead(r, flowManager(r), n.conditions),
    ),
    writeNew: (w, o) => o._set.snapWrite(w),
  );
  node<_Jump>(
    'flow.Jump',
    (i, d, n, _) => _Jump(i, d, n as JumpNode),
    write: (w, o) {
      w.ref(o._nested);
      w.ref(o._return);
    },
    read: (r, o) {
      o._nested = r.ref<Organizer?>();
      o._return = r.ref<DlgCommand?>();
    },
  );
  node<_Conditional>(
    'flow.Conditional',
    (i, d, n, _) => _Conditional(i, d, n as ConditionalNode),
    write: (w, o) => w.ref(o._nested),
    read: (r, o) => o._nested = r.ref<Organizer?>(),
  );
  node<_Choices>(
    'flow.Choices',
    (i, d, n, _) => _Choices(i, d, n as ChoicesNode),
  );
  node<_Sequence>(
    'flow.Sequence',
    (i, d, n, _) => _Sequence._snap(i, d, n as SequenceNode),
    write: (w, o) {
      w
        ..ref(o._nested)
        ..int_(o._cycles)
        ..int_(o._index)
        ..int_(o._uses)
        ..boolean(o._finished)
        ..intOrNull(o._finalShuffle)
        ..list(o._elems, (e) {
          w.int_(e.id);
          w.int_(e.remaining);
        });
    },
    read: (r, o) {
      o
        .._nested = r.ref<Organizer?>()
        .._cycles = r.int_()
        .._index = r.int_()
        .._uses = r.int_()
        .._finished = r.boolean()
        .._finalShuffle = r.intOrNull();
      r.listInto(o._elems, () => _Elem(r.int_(), r.int_()));
    },
  );
  node<_Parallel>(
    'flow.Parallel',
    (i, d, n, _) => _Parallel._snap(i, d, n as ParallelNode),
    write: (w, o) {
      w.list(o._elements, (c) => w.int_(c.id));
      w.list(o._runs, w.ref);
    },
    read: (r, o) {
      r.listInto(o._elements, () => flowChild(o.dlg, r.int_()));
      r.listInto(o._runs, r.ref<Organizer>);
    },
  );
  reg
    ..codec<Organizer>(
      'flow.Organizer',
      writeNew: (w, o) {
        w.ref(o.inst);
        w.int_(o.flags);
      },
      make: (r) => Organizer._snap(r.ref<DlgInstance>(), r.int_()),
      write: (w, o) => w.boolean(o.done),
      read: (r, o) => o.done = r.boolean(),
    )
    ..codec<DlgCommand>(
      'flow.Command',
      writeNew: (w, o) {
        w
          ..uint(o.type.index)
          ..ref(o.dlg)
          ..intOrNull(o.target)
          ..list(o.pending, (p) {
            w.ref(p.$1);
            w.int_(p.$2);
          })
          ..ref(o.owner);
      },
      make: (r) => DlgCommand(
        DlgCommandType.values[r.uint()],
        dlg: r.ref<FlowDoc?>(),
        target: r.intOrNull(),
        pending: r.list(() => (r.ref<FlowDoc>(), r.int_())),
        owner: r.ref<Object?>(),
      ),
    )
    ..codec<ChoiceRegistration>(
      'flow.ChoiceRegistration',
      writeNew: (w, o) {
        w.ref(o.dlg);
        w.int_(o.node.id);
      },
      make: (r) {
        final dlg = r.ref<FlowDoc>();
        return ChoiceRegistration(
          dlg,
          flowNode(dlg, r.int_()) as ChoicesNode,
          <ChoiceInstance>[],
        );
      },
      write: (w, o) => w.list(o.choices, w.ref),
      read: (r, o) => r.listInto(o.choices, r.ref<ChoiceInstance>),
    )
    ..codec<ChoiceInstance>(
      'flow.ChoiceInstance',
      writeNew: (w, o) {
        w
          ..ref(o.dlg)
          ..int_(o.child.id);
        final p = o.presentation;
        w.boolean(p != null);
        if (p != null) {
          // The dialog's own keys by their place (the live set shares them
          // with the dialog), anything else by value.
          w.map(p, w.int_, (fp) {
            final at = flowPropOrigin(o.dlg, fp);
            w.boolean(at != null);
            if (at != null) {
              w
                ..boolean(at.node)
                ..int_(at.id)
                ..uint(at.set)
                ..uint(at.index);
            } else {
              w
                ..int_(fp.key.crc)
                ..strOrNull(fp.key.name)
                ..str(fp.type)
                ..value(fp.value);
            }
          });
        }
        o.conditions.snapWrite(w);
      },
      make: (r) {
        final dlg = r.ref<FlowDoc>();
        final child = flowChild(dlg, r.int_());
        final presentation = r.boolean()
            ? r.map(
                r.int_,
                () => r.boolean()
                    ? flowPropAt(dlg, (
                        node: r.boolean(),
                        id: r.int_(),
                        set: r.uint(),
                        index: r.uint(),
                      ))
                    : FlowProp(
                        FlowSym(r.int_(), r.strOrNull()),
                        r.str(),
                        r.value(),
                      ),
              )
            : null;
        return ChoiceInstance.snapNew(
          dlg,
          child,
          ConditionSetInstance.snapRead(r, flowManager(r), child.conditions),
          presentation,
        );
      },
    );
}
