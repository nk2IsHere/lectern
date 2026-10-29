// The process-global dialog state (REPORT-rules Q2, Q4).

import 'package:mcsm_snap/mcsm_snap.dart';

/// `all_dlg_state.prop` (execution counts by node DlgObjID, global across
/// dialogs; died flags by visibility-owner id) and the input-condition id
/// generator with its map (0xdd8e60/0xdd8e6c). Only [clear]
/// (`DlgClearRuntimeState`) resets the counts and died flags.
class DlgState {
  final _executions = <int, int>{};
  final _died = <int>{};

  /// Sequence nodes' saved state by node id (the seven
  /// `crc64(nodeId, "<key>")` entries of 0x9719f0; [SequenceState]).
  final sequences = <int, SequenceState>{};

  /// The next input-condition id (starts at 1; wraps to 1 at INT_MAX).
  int nextInputId = 1;

  /// Input-condition id → selected (`DlgSelectChoice` sets true).
  final inputs = <int, bool>{};

  /// A snapshot of the dialog state.
  void snapWrite(SnapWriter w) {
    w
      ..map(_executions, w.int_, w.int_)
      ..iter(_died, w.int_)
      ..map(sequences, w.int_, (s) {
        w
          ..int_(s.completeCycles)
          ..int_(s.index)
          ..boolean(s.finished)
          ..intOrNull(s.finalShuffle)
          ..int_(s.usesInCycle)
          ..list(s.elems, (e) {
            w.int_(e.childId);
            w.int_(e.remaining);
          });
      })
      ..int_(nextInputId)
      ..map(inputs, w.int_, w.boolean);
  }

  void snapRead(SnapReader r) {
    r.mapInto(_executions, r.int_, r.int_);
    r.setInto(_died, r.int_);
    r.mapInto(sequences, r.int_, () {
      final s = SequenceState()
        ..completeCycles = r.int_()
        ..index = r.int_()
        ..finished = r.boolean()
        ..finalShuffle = r.intOrNull()
        ..usesInCycle = r.int_();
      r.listInto(s.elems, () => SequenceElemState(r.int_(), r.int_()));
      return s;
    });
    nextInputId = r.int_();
    r.mapInto(inputs, r.int_, r.boolean);
  }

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

  /// The execution counts by node id (`id_execution_count_map`).
  Map<int, int> get executionCounts => Map.unmodifiable(_executions);

  /// The diesOff owners that died.
  Set<int> get diedOwners => Set.unmodifiable(_died);

  /// A loaded save's state (`LoadGame` replaces `all_dlg_state.prop`'s keys
  /// with the saved copy): counts, died flags and sequences.
  void restore({
    required Map<int, int> executions,
    required Iterable<int> died,
    required Map<int, SequenceState> sequences,
  }) {
    clear();
    _executions.addAll(executions);
    _died.addAll(died);
    this.sequences.addAll(sequences);
  }

  /// `DlgClearRuntimeState` (0x709cc0).
  void clear() {
    _executions.clear();
    _died.clear();
    sequences.clear();
  }
}

/// A Sequence node's saved state (`DlgNodeInstanceSequence` save 0x973a90 /
/// load 0x973d40), kept in the context's runtime PropertySet under keys
/// derived from the node id, so global across instances and dialogs.
class SequenceState {
  /// "complete cycles" (+0x8c): ends of a cycle in which an element played.
  int completeCycles = 0;

  /// "cur elem index" (+0x88) into [elems].
  int index = 0;

  /// "finished" (+0x90): a single sequence ran out.
  bool finished = false;

  /// "final shuffle" (+0x98): the last shuffled element's child id, which
  /// the next shuffle doesn't put first; null = none.
  int? finalShuffle;

  /// "elem uses in cycle" (+0x94).
  int usesInCycle = 0;

  /// "elem data" (ElemInstanceData {id, remaining}): the cycle's element
  /// order and each one's remaining plays (−1 = indefinitely).
  final elems = <SequenceElemState>[];
}

class SequenceElemState {
  SequenceElemState(this.childId, this.remaining);
  final int childId;
  int remaining;
}
