// The executor's command queue (see formats/telltale/dialog-runtime.md,
// "Commands").
import '../model/flow.dart';

/// Command types: their priority and the executor flag that runs them.
enum DlgCommandType {
  jump(500, 1),
  ret(500, 4),
  stopAfter(1000, 2),

  /// An evaluation's node finder matched (type 4): no executor flag runs it.
  found(2000, 8);

  const DlgCommandType(this.priority, this.flag);
  final int priority, flag;
}

/// A queued command: a jump carries its target and the pending list.
class DlgCommand {
  DlgCommand(
    this.type, {
    this.dlg,
    this.target,
    this.pending = const [],
    this.owner,
  });
  final DlgCommandType type;
  final FlowDoc? dlg;
  final int? target;
  final List<(FlowDoc, int)> pending;

  /// The node instance that posted it (a return's Jump).
  final Object? owner;
}

/// Highest priority first, FIFO among equals; shared by a top-level instance
/// and its nested runs.
class CommandQueue {
  final _items = <DlgCommand>[];

  bool get isEmpty => _items.isEmpty;
  DlgCommand? get head => _items.isEmpty ? null : _items.first;

  void post(DlgCommand c) {
    var i = _items.length;
    while (i > 0 && _items[i - 1].type.priority < c.type.priority) {
      i--;
    }
    _items.insert(i, c);
  }

  DlgCommand pop() => _items.removeAt(0);

  /// The queued commands, in order (snapshots).
  List<DlgCommand> get snapItems => _items;
}
