// A node activation, the factory by node kind, and nested runs.
part of '../node_instances.dart';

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
  /// jump-and-return Jump's), the leaf queries' `vfunc[7]`.
  NodeInstance get leaf => this;

  /// `DlgPause`/`DlgResume` of the running node.
  void pause() {}
  void resume() {}

  /// Kinds whose update starts with a visibility test.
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
      MarkerNode() ||
      // StoryBoard's update is Marker's (formats/s2/dialog.md).
      StoryBoardNode() => _Simple(inst, dlg, node),
      // Its message to the dialog UI is S2 playback's to port
      // (formats/s2/dialog.md "CancelChoices").
      CancelChoicesNode() => throw UnsupportedError(
        'DlgNodeCancelChoices is not played yet',
      ),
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

/// An evaluation's update of a kind that does its work in mode 1 only:
/// status 3 at once, counted in mode 3.
int _evaluated(NodeInstance n) {
  if (n.status == 1 && n.mode == 3) n.count();
  return 3;
}

/// A nested run (the jump-and-return Jump's and the Conditional's organizer;
/// each Parallel element's executor): one instance sharing the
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
