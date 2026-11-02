// Sequence nodes: one element per visit, the choice kept in the dialog
// state.
part of '../node_instances.dart';

/// A Sequence element's instance (`ElemInstance`, ctor 0x9711c0): its
/// child id and remaining plays.
class _Elem {
  _Elem(this.id, this.remaining);
  final int id;
  int remaining;
}

/// Sequence (`DlgNodeInstanceSequence`; update 0x9716e0 is the
/// Conditional's: visibility prologue, then the organizer 0x9f1700, whose
/// `GetTarget` is 0x973900). Each visit plays at most one element: the
/// organizer counts (modes 1, 3), takes the target element's chain and runs
/// it nested (flags 0, like a Conditional's), and the node is done when that
/// run ends; no target → done at once. The element choice and its bookkeeping
/// persist per node id in the dialog state ([SequenceState]): an instance
/// loads it when created (Init 0x9738b0 → 0x973520) and saves it after each
/// change.
class _Sequence extends NodeInstance {
  _Sequence(super.inst, super.dlg, SequenceNode super.node) {
    _init();
  }
  _Sequence._snap(super.inst, super.dlg, SequenceNode super.node);
  SequenceNode get _n => node as SequenceNode;
  Organizer? _nested;

  // The working copy (+0x88..+0xac).
  int _cycles = 0, _index = 0, _uses = 0;
  bool _finished = false;
  int? _finalShuffle;
  final _elems = <_Elem>[];

  /// A look-ahead copy ([sequencePeekTarget]): nothing is saved, and a
  /// shuffle that would draw leaves [_undecided] set instead.
  bool _dry = false, _undecided = false;

  /// 0x9738b0 → 0x973520: a fresh state is rebuilt and saved, a saved one
  /// loaded; then a mode-2 `GetTarget` (no play) settles the current element,
  /// and the state is saved.
  void _init() {
    if (!m.state.sequences.containsKey(node.id)) {
      _reset();
    } else {
      _load();
    }
    _getTarget(2);
    _save();
  }

  /// vfunc 16 (0x973a90).
  void _save() {
    if (_dry) return;
    final s = SequenceState()
      ..completeCycles = _cycles
      ..index = _index
      ..finished = _finished
      ..finalShuffle = _finalShuffle
      ..usesInCycle = _uses;
    s.elems.addAll([
      for (final e in _elems) SequenceElemState(e.id, e.remaining),
    ]);
    m.state.sequences[node.id] = s;
  }

  /// vfunc 15 (0x973d40): the saved fields and elements; a stale element
  /// list (0x971e10) or one that no longer matches the node's elements
  /// (0x971ee0) is rebuilt.
  void _load() {
    final s = m.state.sequences[node.id]!;
    _cycles = s.completeCycles;
    _index = s.index;
    _finished = s.finished;
    _finalShuffle = s.finalShuffle;
    _uses = s.usesInCycle;
    _elems
      ..clear()
      ..addAll([for (final e in s.elems) _Elem(e.childId, e.remaining)]);
    if (_stale() || !_matches()) _reset();
  }

  /// 0x971e10: an element left the node, or a −1 (indefinitely) on a
  /// non-indefinite element that isn't the final one of a
  /// repeat-final sequence.
  bool _stale() {
    for (var i = 0; i < _elems.length; i++) {
      final c = _element(_elems[i]);
      if (c == null) return true;
      if (c.repeat == 1) continue;
      if (_elems[i].remaining != -1) continue;
      if (i != _elems.length - 1 || _n.lifetimeMode != 3) return true;
    }
    return false;
  }

  /// 0x971ee0: the same count, every id still one of the node's elements.
  bool _matches() {
    if (_n.elements.length != _elems.length) return false;
    return _elems.every((e) => _n.elements.any((c) => c.id == e.id));
  }

  /// The element child (0x971060, a cast of the instance's child).
  FlowChild? _element(_Elem e) {
    for (final c in _n.elements) {
      if (c.id == e.id) return c;
    }
    return null;
  }

  /// Snapshot (0x970f10, write-only), clear (0x972090), rebuild (0x9723e0),
  /// uses = 0, save.
  void _reset() {
    _elems.clear();
    _rebuild();
    _uses = 0;
    _save();
  }

  /// 0x9723e0: First-position elements in order, then the unspecified ones
  /// (Sequential: in order; Shuffle: drawn at random, the first draw never
  /// the last cycle's final shuffled element), then Last-position ones. A
  /// repeat-final sequence's last element repeats indefinitely. Index 0.
  void _rebuild() {
    final first = <_Elem>[], last = <_Elem>[], other = <_Elem>[];
    for (final c in _n.elements) {
      // ElemInstance ctor 0x9711c0 (0x9712c8–0x9712e3): eIndefinitely (1)
      // → −1; eOne..eSix (2..7) → value − 1 (dec eax), so eOne plays once;
      // others leave +0x60 at 0 (INFERRED).
      final r = c.repeat ?? 0;
      final e = _Elem(c.id, r == 1 ? -1 : (r >= 2 && r < 8 ? r - 1 : 0));
      switch (c.playPosition) {
        case 2:
          first.add(e);
        case 3:
          last.add(e);
        default:
          other.add(e);
      }
    }
    _elems.addAll(first);
    switch (_n.playbackMode) {
      case 1:
        _elems.addAll(other);
      case 2:
        if (_dry && other.length > 1) {
          _undecided = true;
          return;
        }
        if (other.isNotEmpty) {
          var avoid = other.length > 1 && _finalShuffle != null;
          while (other.isNotEmpty) {
            final r = m.random() % other.length;
            if (avoid && other[r].id == _finalShuffle) continue;
            avoid = false;
            _elems.add(other.removeAt(r));
          }
          _finalShuffle = _elems.last.id;
        }
    }
    _elems.addAll(last);
    if (_n.lifetimeMode == 3 && _elems.isNotEmpty) _elems.last.remaining = -1;
    _index = 0;
  }

  /// 0x971af0: none once finished or off the end.
  _Elem? _current() => _finished || _index < 0 || _index >= _elems.length
      ? null
      : _elems[_index];

  /// 0x971520: the element is visible and has plays left (or is
  /// indefinite).
  bool _playable(_Elem e) {
    final c = _element(e);
    if (c == null) return false;
    if (!m.isVisible(c.visibility, c.id)) return false;
    return e.remaining > 0 || e.remaining == -1;
  }

  /// 0x971c20.
  bool _curPlayable() {
    final e = _current();
    return e != null && _playable(e);
  }

  /// 0x9735a0: moves to the next playable element; at the end of the list
  /// a single sequence finishes, the others rebuild (at most twice per
  /// call).
  bool _pickNext() {
    if (_n.elements.isEmpty) return false;
    final cur = _current();
    if (cur == null) {
      _reset();
      final e = _current();
      if (e == null) return false;
      if (_playable(e)) return true;
    } else {
      _playable(cur); // evaluated, unused (0x973739)
    }
    _index++;
    var resets = 0;
    while (resets <= 1) {
      if (_index >= _elems.length) {
        if (_uses > 0) _cycles++;
        if (_n.lifetimeMode == 2) {
          _finished = true;
          _index = 0;
          return false;
        }
        _reset();
        resets++;
        continue;
      }
      if (_playable(_elems[_index])) return true;
      _index++;
    }
    return false;
  }

  /// 0x971cc0: one play of the current element; the element dies off
  /// (`NoteExecuted`) when its plays run out.
  bool _consume({required bool note}) {
    final e = _current();
    if (e == null) return false;
    final c = _element(e);
    if (c == null) return false;
    var stay = false;
    if (e.remaining > 0) {
      e.remaining--;
      stay = e.remaining > 0;
    } else if (e.remaining == -1) {
      stay = true;
    } else {
      return false;
    }
    if (!stay && note) m.noteExecuted(c.visibility, c.id);
    _uses++;
    return true;
  }

  /// `GetTarget` (0x973900): the current playable element (else the next
  /// one); in modes 1 and 3 it is played (consumed) and the next one
  /// settled.
  FlowChild? _getTarget(int mode) {
    if (_finished) return null;
    var ok = _curPlayable();
    if (!ok) {
      ok = _pickNext();
      _save();
    }
    FlowChild? target;
    if (ok) {
      final e = _current();
      target = e == null ? null : _element(e);
    }
    if (mode == 1 || mode == 3) {
      if (ok) {
        _consume(note: true);
        if (!_curPlayable()) _pickNext();
      }
      _save();
    }
    return target;
  }

  @override
  int step() {
    if (status == 1) {
      if (mode != 2) count();
      final t = _getTarget(mode);
      final first = t == null ? null : dlg.node(t.link.id);
      if (first == null) return 3;
      inst.ctx.finder?.onVisitChild?.call(dlg, t!);
      _nested = Organizer(inst.ctx, 0, dlg, first);
      return _nested!.step() ? 3 : 2;
    }
    return (_nested?.step() ?? true) ? 3 : 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}

/// The element a Sequence's `GetTarget` would settle on now, as a mode-2
/// evaluation's Init (0x9738b0: load or rebuild, then a mode-2 GetTarget)
/// finds it, from the saved state (or a fresh build), without saving
/// anything. Null when there is none, or when a fresh shuffle would have to
/// draw (registration's Evaluation B walk, [presentationProps]; no S1
/// shuffled sequence holds presentation keys).
FlowChild? sequencePeekTarget(
  DlgInstance inst,
  FlowDoc dlg,
  SequenceNode node,
) {
  final s = _Sequence._snap(inst, dlg, node).._dry = true;
  if (s.m.state.sequences.containsKey(node.id)) {
    s._load();
  } else {
    s._reset();
  }
  final t = s._undecided ? null : s._getTarget(2);
  return s._undecided ? null : t;
}
