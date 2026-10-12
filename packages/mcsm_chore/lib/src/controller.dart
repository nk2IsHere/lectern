/// A playback controller (research/2026-10-10/sp3/REPORT-chores.md §1, §2,
/// §4, §8). Chores own a root controller; each resource gets a child whose
/// time the chore sets ([manualTime]).
class Controller {
  Controller({
    this.length = 0,
    this.priority = 100,
    this.looping = false,
    this.endPause = false,
    this.manualTime = false,
    this.parent,
  }) {
    parent?.children.add(this);
  }

  double time = 0, length, timeScale = 1;
  int priority;
  bool looping, endPause, manualTime, paused = false;

  /// This controller's own weight; [contribution] multiplies in the parents'.
  double ownContribution = 1;

  /// 1 − `additive(t)` (0x5fc500).
  double additiveMix = 1;

  final Controller? parent;
  final children = <Controller>[];

  /// Fired on the update after the end, before [onStopped].
  final onEnded = <void Function()>[];
  final onStopped = <void Function()>[];

  bool _active = false, _fresh = false, _ended = false;
  double _fadeFrom = 1, _fadeTo = 1, _fadeLength = 0, _fadeTime = 0;

  bool get active => _active;

  /// A [fadeTo] is still under way.
  bool get fading => _fadeLength > 0;

  /// Clamped at the length and waiting for the next update to stop.
  bool get ended => _ended;

  /// Own × the parent's (0x5fdb4e); 0 once stopped.
  double get contribution =>
      _active ? ownContribution * (parent?.contribution ?? 1) : 0;

  void play() {
    _active = true;
    _fresh = true;
    _ended = false;
  }

  /// Fades [ownContribution] linearly to [c] over [seconds] of updates.
  void fadeTo(double c, double seconds) {
    if (seconds <= 0) {
      ownContribution = c;
      _fadeLength = 0;
      return;
    }
    _fadeFrom = ownContribution;
    _fadeTo = c;
    _fadeLength = seconds;
    _fadeTime = 0;
  }

  /// Fade-in (0x5fd080): unpauses and re-arms the play frame, then fades to 1.
  void fadeIn(double seconds) {
    paused = false;
    _fresh = true;
    fadeTo(1, seconds);
  }

  void advance(double dt) {
    if (!_active) return;
    if (_ended) {
      // Reached end (0x8): fire the end callbacks, then stop unless paused
      // (end-pause keeps holding, 0x5fdc74..0x5fdca0).
      _ended = false;
      for (final f in [...onEnded]) {
        f();
      }
      if (!paused) stop();
      return;
    }
    // Play clears the update flag first (0x5fdc61): the first frame shows t = 0.
    if (_fresh) {
      _fresh = false;
      return;
    }
    // Advance returns for manual or paused controllers before the fade step
    // (0x5fd7aa, fade at 0x5fd878).
    if (paused || manualTime) return;
    if (_fadeLength > 0) {
      _fadeTime += dt;
      final k = (_fadeTime / _fadeLength).clamp(0.0, 1.0);
      ownContribution = _fadeFrom + (_fadeTo - _fadeFrom) * k;
      if (k >= 1) _fadeLength = 0;
    }
    time += dt * timeScale;
    if (time <= length) return;
    if (looping && length > 0) {
      time %= length;
    } else if (endPause) {
      // 0x5fd92f: paused + reached end (0x28).
      time = length;
      paused = true;
      _ended = true;
    } else {
      time = length;
      _ended = true;
    }
  }

  /// SetTime (0x5fc7b0): a zero length adopts [t]; past the length clamps
  /// unless looping; still past it, or below 0, wraps (C `fmod`, then + length
  /// when negative); a positive length then clamps to [0, length]; a
  /// non-finite or |t| ≥ 1e30 result is 0. So a negative length (the -100000
  /// sentinel) always gives 0.
  void setTime(double t) {
    if (length == 0) length = t;
    final l = length;
    if (t > l && !looping) t = l;
    if (t > l || t < 0) {
      final r = t.remainder(l);
      t = r < 0 ? l + r : r;
    }
    if (l > 0) {
      if (t <= 0) t = 0;
      if (l - t < 0) t = l;
    }
    time = t.isFinite && t.abs() < 1e30 ? t : 0;
  }

  /// Deactivates, zeroes the contribution and stops the children (0x5fd2d0).
  void stop() {
    if (!_active) return;
    _active = false;
    _ended = false;
    for (final c in children) {
      c.stop();
    }
    for (final f in [...onStopped]) {
      f();
    }
  }
}
