// DlgNodeInstance<Kind> (docs/formats/dialog-runtime.md, "Node kinds").
import '../model/flow.dart';
import '../model/nodes.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'commands.dart';
import 'conditions.dart';
import 'host.dart';
import 'instance.dart';
import 'manager.dart';

/// A reached node kind the executor doesn't run yet.
class UnsupportedNode implements Exception {
  UnsupportedNode(this.dlg, this.node);
  final FlowDoc dlg;
  final FlowNode node;
}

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
      _ => _Unsupported(inst, dlg, node),
    };

class _Unsupported extends NodeInstance {
  _Unsupported(super.inst, super.dlg, super.node);
  @override
  bool get prologue => false;
  @override
  int step() => throw UnsupportedNode(dlg, node);
}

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

/// Exit: in mode 2 the walk halts here; mode 3 walks past it. A dialog run
/// reaching one isn't supported yet (not in S1's treehouse).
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
        throw UnsupportedNode(dlg, node);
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
      // cvttss2si: truncation toward zero (0x96e329).
      controller = host.playExchange(n, n.priority.truncate());
      if (controller == null) {
        host.warn(
          'exchange ${n.id.toRadixString(16)} played nothing (${n.chore})',
        );
        return 3;
      }
      inst.ctx.controller = controller;
      m.lastExchangeInstance = inst.ctx.id;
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
/// 0x9f1700): one instance sharing the context, stepped at once on creation
/// (`runNow`) and then from its owner's update, with no dialog callbacks,
/// idle clearing or retire scripts.
class Organizer {
  Organizer(DlgContext ctx, this.flags, FlowDoc dlg, FlowNode start)
    : inst = DlgInstance(ctx, dlg, start, nested: true);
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
        inst.ctx.finder?.visit(
          inst.ctx,
          dlg,
          c.id,
          childClassId(ChildKind.conditionalCase),
        );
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
