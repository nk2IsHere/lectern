// Input mappers: activation, the pending list and its merge at dispatch
// (REPORT-api-engine §D; InputMapper::SetActive 0x570450, merge 0x57475e).
// Events and handlers arrive with the player (4d-2).

/// Active and pending input maps by resource name (`<name>.imap`).
class InputMappers {
  /// Head → tail: the dispatch order (oldest activation first).
  final active = <String>[];

  /// Activated since the last dispatch; merged at its tail.
  final pending = <String>[];

  bool isActive(String map) => active.contains(map) || pending.contains(map);

  /// `SetActive`: no change is a no-op; on → pending (tail); off → out of
  /// both lists.
  void setActive(String map, bool on) {
    if (isActive(map) == on) return;
    active.remove(map);
    pending.remove(map);
    if (on) pending.add(map);
  }

  /// `InputMapperDeactivateAll`: the active list only.
  void deactivateAll() => active.clear();

  /// The start of a dispatch: pending maps join the active tail, FIFO.
  void mergePending() {
    active.addAll(pending);
    pending.clear();
  }
}
