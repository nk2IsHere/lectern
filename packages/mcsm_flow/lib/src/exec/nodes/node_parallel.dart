// Parallel nodes: every visible element's chain at once.
part of '../node_instances.dart';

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
