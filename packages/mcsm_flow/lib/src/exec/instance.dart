// DlgContext and DlgInstance: one running chain, its step loop and commands
// (0x7ceb50, 0x7ce490, 0x7cf010, 0x7cb3d0; docs/formats/dialog-runtime.md).
import 'dart:collection';

import '../model/flow.dart';
import '../model/nodes.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'commands.dart';
import 'host.dart';
import 'manager.dart';
import 'node_instances.dart';

/// What a top-level instance and its nested runs share: the instance id, the
/// command queue, the retire scripts (`post_exit_script_calls`) and the
/// current playback controller.
class DlgContext {
  DlgContext(this.manager, this.id);
  final DlgManager manager;
  final int id;
  final queue = CommandQueue();
  final retireScripts = <String>[];
  FlowController? controller;

  /// Registered choices by Choices node id, in registration order.
  final choices = <int, ChoiceRegistration>{};
}

/// One chain being run: its current node, the pending deque (post-jump
/// chains), and the stop-after flag.
class DlgInstance {
  DlgInstance(this.ctx, FlowDoc dlg, FlowNode start, {this.nested = false}) {
    current = createNodeInstance(this, dlg, start);
  }

  final DlgContext ctx;

  /// A nested run (an organizer's): an unsupported node ends the top-level
  /// instance, so it is passed up rather than handled here.
  final bool nested;
  NodeInstance? current;
  final pending = Queue<(FlowDoc, int)>();
  bool finished = false, paused = false, stopAfter = false;

  DlgManager get m => ctx.manager;

  /// 0x7ceb50: runs nodes until one relinquishes control (false) or the
  /// chain ends (true).
  bool update() {
    while (true) {
      final cur = current;
      if (cur == null) return finished = true;
      final n = cur.node;
      if (cur.status == 1) {
        if (!m.isVisible(n.visibility, n.id)) {
          advance();
          continue;
        }
        m.callbacks.fireNode(
          m.host,
          begin: true,
          type: callbackType(n.kind),
          dlg: cur.dlg,
          objectId: n.id,
          instance: ctx.id,
          count: m.state.executions(n.id),
        );
      }
      if (cur.prologue) m.isVisible(n.visibility, n.id);
      final int s;
      try {
        s = cur.step();
      } on UnsupportedNode catch (e) {
        if (nested) rethrow;
        m.host.warn(
          'unsupported node kind ${e.node.kind.json} at ${u64Decimal(e.node.id)} in ${e.dlg.dlog}; terminating instance ${ctx.id}',
        );
        retire();
        return finished = true;
      }
      cur.status = s;
      if (s == 2) return false;
      m.callbacks.fireNode(
        m.host,
        begin: false,
        type: callbackType(n.kind),
        dlg: cur.dlg,
        objectId: n.id,
        instance: ctx.id,
        count: m.state.executions(n.id),
      );
      advance();
    }
  }

  /// 0x7ce490: leaves the current node (NoteExecuted), then the first visible
  /// node along `next`, else the front of the pending deque.
  void advance() {
    final left = current!;
    m.noteExecuted(left.node.visibility, left.node.id);
    left.release();
    current = null;
    if (stopAfter) {
      pending.clear();
      return;
    }
    final dlg = left.dlg;
    var next = dlg.node(left.node.next.id);
    while (next != null) {
      final c = createNodeInstance(this, dlg, next);
      if (m.isVisible(next.visibility, next.id)) {
        current = c;
        return;
      }
      c.release();
      next = dlg.node(next.next.id);
    }
    if (pending.isNotEmpty) {
      final (d, id) = pending.removeFirst();
      final n = d.node(id);
      if (n != null) current = createNodeInstance(this, d, n);
    }
  }

  /// 0x7cf010: retire the current node (no end callback), make the target
  /// current, replace the pending deque.
  void jumpTo(FlowDoc dlg, int id, List<(FlowDoc, int)> list) {
    retire();
    pending
      ..clear()
      ..addAll(list);
    final n = dlg.node(id);
    if (n != null) {
      current = createNodeInstance(this, dlg, n);
    } else if (pending.isNotEmpty) {
      // A choice with no chain of its own: go on with the pending chains.
      final (d, pid) = pending.removeFirst();
      final p = d.node(pid);
      if (p != null) current = createNodeInstance(this, d, p);
    }
  }

  /// Stops and releases the current node.
  void retire() {
    final c = current;
    if (c == null) return;
    c.stop();
    c.release();
    current = null;
  }
}

/// 0x7cb3d0's body for one instance: up to 25 updates, each followed by one
/// command [flags] allow; true when the instance finished or was terminated.
bool stepInstance(DlgInstance inst, int flags) {
  for (var i = 0; i < 25; i++) {
    if (inst.update()) return true;
    if (!processCommands(inst, flags)) return false;
  }
  inst.m.host.warn(
    'Warning, dialog instance ${inst.ctx.id} appears to be in an infinite loop w/o a node that relinquishes control.  Terminating.',
  );
  inst.retire();
  inst.finished = true;
  return true;
}

/// 0x7cf200: runs the head command if [flags] allow its type.
bool processCommands(DlgInstance inst, int flags) {
  final c = inst.ctx.queue.head;
  if (c == null || c.type.flag & flags == 0) return false;
  inst.ctx.queue.pop();
  switch (c.type) {
    case DlgCommandType.jump:
      inst.jumpTo(c.dlg!, c.target!, c.pending);
    case DlgCommandType.ret:
      inst.retire();
    case DlgCommandType.stopAfter:
      inst.stopAfter = true;
  }
  return true;
}
