// The process-global dialog state (REPORT-rules Q2, Q4).

/// `all_dlg_state.prop` (execution counts by node DlgObjID, global across
/// dialogs; died flags by visibility-owner id) and the input-condition id
/// generator with its map (0xdd8e60/0xdd8e6c). Only [clear]
/// (`DlgClearRuntimeState`) resets the counts and died flags.
class DlgState {
  final _executions = <int, int>{};
  final _died = <int>{};

  /// The next input-condition id (starts at 1; wraps to 1 at INT_MAX).
  int nextInputId = 1;

  /// Input-condition id → selected (`DlgSelectChoice` sets true).
  final inputs = <int, bool>{};

  int executions(int nodeId) => _executions[nodeId] ?? 0;

  /// 0x7d1760.
  void countExecution(int nodeId) =>
      _executions[nodeId] = executions(nodeId) + 1;

  bool died(int ownerId) => _died.contains(ownerId);

  /// `NoteExecuted` of a diesOff owner (0x9e2c60).
  void setDied(int ownerId) => _died.add(ownerId);

  /// A `DlgConditionInstanceInput` (0x9c6e20): a fresh id, unselected.
  int allocateInput() {
    final id = nextInputId;
    nextInputId = nextInputId >= 0x7fffffff ? 1 : nextInputId + 1;
    inputs[id] = false;
    return id;
  }

  /// Its destructor (0x9c6f10).
  void releaseInput(int id) => inputs.remove(id);

  /// `DlgClearRuntimeState` (0x709cc0).
  void clear() {
    _executions.clear();
    _died.clear();
  }
}
