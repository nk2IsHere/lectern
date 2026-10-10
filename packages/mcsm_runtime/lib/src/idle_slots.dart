import 'chore_handle.dart';

/// Idle slots (DlgNodeIdle): one looping chore per slot at priority −500 +
/// slot (`Project.lua` base −500), with immediate transitions.
class IdleSlots {
  IdleSlots(this._play);
  final ChoreHandle Function(String file, int priority, bool loop) _play;
  final _slots = <int, ChoreHandle>{};

  ChoreHandle? slot(int n) => _slots[n];

  /// Plays [chore] in slot [n], stopping what was there; null clears the slot
  /// (the post-choice 'Killer').
  ChoreHandle? set(int n, String? chore) {
    _slots.remove(n)?.kill();
    if (chore == null) return null;
    return _slots[n] = _play(chore, -500 + n, true);
  }
}
