// Node kinds that finish in one update or wait on a condition: Start, Text,
// Notes, Marker, Exit, Logic, Script, Idle, Wait, Choices.
part of '../node_instances.dart';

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
