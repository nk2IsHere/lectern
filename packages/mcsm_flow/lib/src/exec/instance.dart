// DlgContext and DlgInstance: one running chain, its step loop and commands
// (see formats/telltale/dialog-runtime.md, "The instance").
import 'dart:collection';

import 'package:prismarine_snap/prismarine_snap.dart';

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
  DlgContext(this.manager, this.id, {this.mode = 1, this.finder});
  final DlgManager manager;
  final int id;

  /// The run mode: 1 runs the dialog; 2 and 3 evaluate it (`DlgEvaluateToNode`
  /// without and with update).
  final int mode;

  /// An evaluation's node finder (the context's visitor).
  final NodeFinder? finder;
  final queue = CommandQueue();
  final retireScripts = <String>[];
  FlowController? controller;

  /// Registered choices by Choices node id, in registration order.
  final choices = <int, ChoiceRegistration>{};

  /// A snapshot of the context's state (a live run's: no finder).
  void snapWrite(SnapWriter w) {
    if (finder != null) throw SnapError('an evaluation in a snapshot');
    w
      ..list(queue.snapItems, w.ref)
      ..strs(retireScripts)
      ..ref(controller)
      ..map(choices, w.int_, w.ref);
  }

  void snapRead(SnapReader r) {
    r.listInto(queue.snapItems, r.ref<DlgCommand>);
    r.listInto(retireScripts, r.str);
    controller = r.ref<FlowController?>();
    r.mapInto(choices, r.int_, r.ref<ChoiceRegistration>);
  }
}

/// `DlgVisitorNodeFinderCrit`: visited objects whose class id is in
/// [classIds] (21 matches any). Stop-on-first (+0x44, the factory default)
/// records the first and posts a type-4 command; `DlgCollectNodesOfType`
/// clears it and every match is only recorded, in visit order. Children
/// are never visited (see formats/telltale/dialog-choices.md, "Node
/// finders").
class NodeFinder {
  NodeFinder(
    this.classIds, {
    this.stopOnFirst = true,
    this.test,
    this.onVisit,
    this.onVisitChild,
  });

  /// Criteria other than a class set (DlgChoicesGetDisplayProps' class-flag
  /// bit 0 and its Jump-transparency test).
  NodeFinder.where(
    bool Function(FlowDoc dlg, int id) this.test, {
    this.onVisit,
    this.onVisitChild,
  }) : classIds = const {},
       stopOnFirst = true;

  final Set<int> classIds;
  final bool stopOnFirst;
  final bool Function(FlowDoc dlg, int id)? test;

  /// Every visited node, before the criteria (a DlgVisitorPropCollector's
  /// node visit).
  final void Function(FlowDoc dlg, int id)? onVisit;

  /// Every child whose chain the evaluation enters: a Conditional's case, a
  /// Sequence's element (a DlgVisitorPropCollector's child visit, which
  /// reads the child's props as the node visit reads a node's).
  final void Function(FlowDoc dlg, FlowChild child)? onVisitChild;
  (FlowDoc, int)? found;

  /// Every match, in visit order (no dedupe).
  final matches = <(FlowDoc, int)>[];

  /// Records a match; with stop-on-first, posts a type-4 command
  /// and returns true.
  bool visit(DlgContext ctx, FlowDoc dlg, int id, int classId) {
    onVisit?.call(dlg, id);
    final match = switch (test) {
      final t? => t(dlg, id),
      null => classIds.contains(classId) || classIds.contains(21),
    };
    if (!match) return false;
    if (!stopOnFirst) {
      matches.add((dlg, id));
      return false;
    }
    if (found != null) return false;
    found = (dlg, id);
    ctx.queue.post(DlgCommand(DlgCommandType.found));
    return true;
  }
}

/// The kinds a match stops before they update.
const _stopOnMatch = {
  NodeKind.choices,
  NodeKind.conditional,
  NodeKind.chore,
  NodeKind.exchange,
  NodeKind.idle,
  NodeKind.jump,
  NodeKind.logic,
  NodeKind.script,
  NodeKind.sequence,
  NodeKind.parallel,
  NodeKind.wait,
};

/// One chain being run: its current node, the pending deque (post-jump
/// chains), and the stop-after flag.
class DlgInstance {
  DlgInstance(this.ctx, FlowDoc dlg, FlowNode start, {this.nested = false}) {
    current = createNodeInstance(this, dlg, start);
  }

  /// An instance a snapshot's restore makes (its node comes with the
  /// snapshot).
  DlgInstance.snapNew(this.ctx, {this.nested = false});

  /// A snapshot of the instance's state.
  void snapWrite(SnapWriter w) {
    w
      ..ref(current)
      ..list(pending.toList(), (p) {
        w.ref(p.$1);
        w.int_(p.$2);
      })
      ..boolean(finished)
      ..boolean(paused)
      ..boolean(stopAfter)
      ..boolean(stopAfterFlag)
      ..values(onFinished)
      ..boolean(_finishedFired);
  }

  void snapRead(SnapReader r) {
    current = r.ref<NodeInstance?>();
    pending
      ..clear()
      ..addAll(r.list(() => (r.ref<FlowDoc>(), r.int_())));
    finished = r.boolean();
    paused = r.boolean();
    stopAfter = r.boolean();
    stopAfterFlag = r.boolean();
    r.listInto(onFinished, r.ref<void Function()>);
    _finishedFired = r.boolean();
  }

  final DlgContext ctx;

  /// A nested run (an organizer's or a Parallel element's): it fires no
  /// finished callbacks.
  final bool nested;
  NodeInstance? current;
  final pending = Queue<(FlowDoc, int)>();
  bool finished = false, paused = false, stopAfter = false;

  /// `DlgStopAfterNodeCompletes` (+0x70).
  bool stopAfterFlag = false;

  /// The "finished" callbacks (+0x78): `DlgWait` waiters.
  final onFinished = <void Function()>[];
  bool _finishedFired = false;

  DlgManager get m => ctx.manager;

  /// Fires the finished callbacks once (the chain emptied, or `DlgStop`).
  void fireFinished() {
    if (_finishedFired) return;
    _finishedFired = true;
    for (final f in [...onFinished]) {
      f();
    }
  }

  /// The stop-after flag at a node's completion: a stop-after command, the
  /// node released with no advance.
  bool _takeStopAfter() {
    if (!stopAfterFlag) return false;
    stopAfterFlag = false;
    ctx.queue.post(DlgCommand(DlgCommandType.stopAfter));
    current?.release();
    current = null;
    return true;
  }

  /// Runs nodes until one relinquishes control (false) or the
  /// chain ends (true).
  bool update() {
    // The "Executing Dialog Node" event is open (status 1 to the first
    // step's end).
    var eventOpen = false;
    while (true) {
      final cur = current;
      if (cur == null) {
        if (!nested) fireFinished();
        return finished = true;
      }
      final n = cur.node;
      if (cur.status == 1) {
        if (!m.isVisible(n.visibility, n.id)) {
          if (_takeStopAfter()) return false;
          advance();
          continue;
        }
        if (ctx.mode == 1) {
          m.onNodeEventBegin?.call(n.id);
          eventOpen = true;
          m.callbacks.fireNode(
            m.host,
            begin: true,
            type: callbackType(n.kind),
            dlg: cur.dlg,
            objectId: n.id,
            instance: ctx.id,
            count: m.state.executions(n.id),
          );
          if (n is StartNode && !nested) {
            final seen = m.onStartBegan;
            for (var i = 0; i < seen.length; i++) {
              seen[i](cur.dlg, n, ctx.id);
            }
          }
        }
      }
      // The prologue's visibility (scripts run every update) gates the
      // visit for these kinds; the others are visited unconditionally.
      final visible = !cur.prologue || m.isVisible(n.visibility, n.id);
      if (visible &&
          ctx.finder?.visit(ctx, cur.dlg, n.id, callbackType(n.kind)) == true &&
          _stopOnMatch.contains(n.kind)) {
        // Status 4: dropped, no end callback, no advance.
        cur.stop();
        cur.release();
        current = null;
        continue;
      }
      final int s;
      try {
        s = cur.step();
      } finally {
        if (eventOpen) {
          eventOpen = false;
          m.onNodeEventEnd?.call();
        }
      }
      cur.status = s;
      if (s == 2) return false;
      if (ctx.mode == 1) {
        m.callbacks.fireNode(
          m.host,
          begin: false,
          type: callbackType(n.kind),
          dlg: cur.dlg,
          objectId: n.id,
          instance: ctx.id,
          count: m.state.executions(n.id),
        );
      }
      if (_takeStopAfter()) return false;
      advance();
    }
  }

  /// Leaves the current node (NoteExecuted), then the first visible
  /// node along `next`, else the front of the pending deque.
  void advance() {
    final left = current!;
    if (ctx.mode == 1) m.noteExecuted(left.node.visibility, left.node.id);
    left.release();
    current = null;
    if (stopAfter) {
      pending.clear();
      return;
    }
    // A finder's match at the queue head stops the walk.
    if (ctx.queue.head?.type == DlgCommandType.found) return;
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

  /// Retires the current node (no end callback), makes the target
  /// current, replaces the pending deque.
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

/// The executor update's body for one instance: up to 25 updates, each
/// followed by one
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

/// Runs the head command if [flags] allow its type.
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
      // The current node is released, with no Stop and no end
      // callback; the next Update finds no node and the instance finishes.
      inst.stopAfter = true;
      inst.current?.release();
      inst.current = null;
    case DlgCommandType.found:
      break;
  }
  return true;
}
