// Parallel nodes: every visible element's chain at once.
part of '../node_instances.dart';

/// Parallel (`DlgNodeInstanceParallel`): every element visible when the
/// instance is made runs its chain at the same time, each in an executor of
/// its own (flags 0: jumps stay queued for the top level), and the node is
/// done once all of them have ended. The first update starts and steps every
/// chain and returns 2 even if all ended, so the node takes one more update.
/// No child callbacks or `NoteExecuted` for elements; the leaf is the
/// Parallel itself, and pause and resume do nothing (see
/// formats/telltale/dialog-runtime.md, "Parallel").
class _Parallel extends NodeInstance {
  _Parallel(super.inst, super.dlg, ParallelNode super.node) {
    for (final c in (node as ParallelNode).elements) {
      if (m.isVisible(c.visibility, c.id, dlg: dlg)) _elements.add(c);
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
        // A missing chain start: RunDlg makes no instance.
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
