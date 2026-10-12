// DlgNodeInstance<Kind> (docs/formats/dialog-runtime.md, "Node kinds").
import '../model/flow.dart';
import '../model/nodes.dart';
import 'conditions.dart';
import 'host.dart';
import 'instance.dart';
import 'manager.dart';

/// A reached node kind the executor doesn't run yet.
class UnsupportedNode implements Exception {
  UnsupportedNode(this.node);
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
      LogicNode() => _Logic(inst, dlg, node),
      ScriptNode() => _Script(inst, dlg, node),
      IdleNode() => _Idle(inst, dlg, node),
      ExchangeNode() => ExchangeInstance(inst, dlg, node),
      WaitNode() => _Wait(inst, dlg, node),
      _ => _Unsupported(inst, dlg, node),
    };

class _Unsupported extends NodeInstance {
  _Unsupported(super.inst, super.dlg, super.node);
  @override
  bool get prologue => false;
  @override
  int step() => throw UnsupportedNode(node);
}

class _Simple extends NodeInstance {
  _Simple(super.inst, super.dlg, super.node);
  @override
  bool get prologue => false;
  @override
  int step() {
    if (status == 1) count();
    return 3;
  }
}

class _Logic extends NodeInstance {
  _Logic(super.inst, super.dlg, LogicNode super.node);
  @override
  int step() {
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
}

class _Wait extends NodeInstance {
  _Wait(super.inst, super.dlg, WaitNode super.node)
    : _set = ConditionSetInstance(inst.ctx.manager, node.conditions);
  final ConditionSetInstance _set;

  @override
  int step() {
    if (status == 1) count();
    return _set.test() ? 3 : 2;
  }

  @override
  void release() => _set.release();
}
