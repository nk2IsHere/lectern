// A controller's state in its object or in a row of the chore engine's store.
part of 'controller.dart';

/// The state of a [Controller]: in its fields, in the `Clock` row of a bound
/// resource binding's controller or in the `RootClock` row of a bound root
/// chore's controller. A binding's row holds its time, length, own
/// contribution, additive mix and its looping, active and paused flags. A
/// root's row holds every field that its advance reads and writes.
mixin _Rows {
  double _fTime = 0, _fLength = 0, _fOwn = 1, _fAdditive = 1;
  double _fScale = 1;
  double _fFadeFrom = 1, _fFadeTo = 1, _fFadeLength = 0, _fFadeTime = 0;
  double _fFadeStart = 0;

  /// The flags of [rootLooping] and the others.
  int _fFlags = 0;

  /// The store and the `Clock` entity of a bound resource binding's
  /// controller. The entity is -1 while this object holds the state.
  ChorePoses? clocks;
  int clock = -1;

  /// The store and the `RootClock` entity of a bound root chore's
  /// controller. The entity is -1 while this object holds the state.
  ChorePoses? rootStore;
  int rootRow = -1;

  @pragma('vm:prefer-inline')
  bool _flag(int bit) {
    if (clock >= 0 && bit & _clockBits != 0) {
      return clocks!.tables.clock.flags(clock) & bit != 0;
    }
    if (rootRow >= 0) {
      return rootStore!.tables.rootClock.flags(rootRow) & bit != 0;
    }
    return _fFlags & bit != 0;
  }

  @pragma('vm:prefer-inline')
  void _setFlag(int bit, bool v) {
    if (clock >= 0 && bit & _clockBits != 0) {
      final t = clocks!.tables.clock, f = t.flags(clock);
      t.setFlags(clock, v ? f | bit : f & ~bit);
    } else if (rootRow >= 0) {
      final t = rootStore!.tables.rootClock, f = t.flags(rootRow);
      t.setFlags(rootRow, v ? f | bit : f & ~bit);
    } else {
      _fFlags = v ? _fFlags | bit : _fFlags & ~bit;
    }
  }

  @pragma('vm:prefer-inline')
  double get time => clock >= 0
      ? clocks!.tables.clock.time(clock)
      : rootRow >= 0
      ? rootStore!.tables.rootClock.time(rootRow)
      : _fTime;
  @pragma('vm:prefer-inline')
  set time(double v) {
    if (clock >= 0) {
      clocks!.tables.clock.setTime(clock, v);
    } else if (rootRow >= 0) {
      rootStore!.tables.rootClock.setTime(rootRow, v);
    } else {
      _fTime = v;
    }
  }

  @pragma('vm:prefer-inline')
  double get length => clock >= 0
      ? clocks!.tables.clock.length(clock)
      : rootRow >= 0
      ? rootStore!.tables.rootClock.length(rootRow)
      : _fLength;
  @pragma('vm:prefer-inline')
  set length(double v) {
    if (clock >= 0) {
      clocks!.tables.clock.setLength(clock, v);
    } else if (rootRow >= 0) {
      rootStore!.tables.rootClock.setLength(rootRow, v);
    } else {
      _fLength = v;
    }
  }

  /// This controller's own weight. [Controller.contribution] multiplies in
  /// the parents'.
  @pragma('vm:prefer-inline')
  double get ownContribution => clock >= 0
      ? clocks!.tables.clock.own(clock)
      : rootRow >= 0
      ? rootStore!.tables.rootClock.own(rootRow)
      : _fOwn;
  @pragma('vm:prefer-inline')
  set ownContribution(double v) {
    if (clock >= 0) {
      clocks!.tables.clock.setOwn(clock, v);
    } else if (rootRow >= 0) {
      rootStore!.tables.rootClock.setOwn(rootRow, v);
    } else {
      _fOwn = v;
    }
  }

  /// 1 − `additive(t)`.
  @pragma('vm:prefer-inline')
  double get additiveMix =>
      clock >= 0 ? clocks!.tables.clock.additive(clock) : _fAdditive;
  @pragma('vm:prefer-inline')
  set additiveMix(double v) {
    if (clock >= 0) {
      clocks!.tables.clock.setAdditive(clock, v);
    } else {
      _fAdditive = v;
    }
  }

  double get timeScale =>
      rootRow >= 0 ? rootStore!.tables.rootClock.scale(rootRow) : _fScale;
  set timeScale(double v) {
    if (rootRow >= 0) {
      rootStore!.tables.rootClock.setScale(rootRow, v);
    } else {
      _fScale = v;
    }
  }

  bool get looping => _flag(rootLooping);
  set looping(bool v) => _setFlag(rootLooping, v);
  bool get paused => _flag(rootPaused);
  set paused(bool v) => _setFlag(rootPaused, v);
  bool get endPause => _flag(rootEndPause);
  set endPause(bool v) => _setFlag(rootEndPause, v);
  bool get manualTime => _flag(rootManualTime);
  set manualTime(bool v) => _setFlag(rootManualTime, v);
  bool get _active => _flag(rootActive);
  set _active(bool v) => _setFlag(rootActive, v);
  bool get _fresh => _flag(rootFresh);
  set _fresh(bool v) => _setFlag(rootFresh, v);
  bool get _ended => _flag(rootEnded);
  set _ended(bool v) => _setFlag(rootEnded, v);
  bool get _finished => _flag(rootFinished);
  set _finished(bool v) => _setFlag(rootFinished, v);
  bool get _fadeOut => _flag(rootFadeOut);
  set _fadeOut(bool v) => _setFlag(rootFadeOut, v);
  bool get _fadeEased => _flag(rootFadeEased);
  set _fadeEased(bool v) => _setFlag(rootFadeEased, v);
  bool get _pauseAtFadeEnd => _flag(rootPauseAtFadeEnd);
  set _pauseAtFadeEnd(bool v) => _setFlag(rootPauseAtFadeEnd, v);

  double _fade(int k, double own) =>
      rootRow >= 0 ? rootStore!.tables.rootClock.fade(rootRow, k) : own;

  double get _fadeFrom => _fade(fadeFrom, _fFadeFrom);
  set _fadeFrom(double v) =>
      rootRow >= 0 ? _setFade(fadeFrom, v) : _fFadeFrom = v;
  double get _fadeTo => _fade(fadeTo, _fFadeTo);
  set _fadeTo(double v) => rootRow >= 0 ? _setFade(fadeTo, v) : _fFadeTo = v;
  double get _fadeLength => _fade(fadeLength, _fFadeLength);
  set _fadeLength(double v) =>
      rootRow >= 0 ? _setFade(fadeLength, v) : _fFadeLength = v;
  double get _fadeTime => _fade(fadeTime, _fFadeTime);
  set _fadeTime(double v) =>
      rootRow >= 0 ? _setFade(fadeTime, v) : _fFadeTime = v;
  double get _fadeStart => _fade(fadeStart, _fFadeStart);
  set _fadeStart(double v) =>
      rootRow >= 0 ? _setFade(fadeStart, v) : _fFadeStart = v;

  void _setFade(int k, double v) =>
      rootStore!.tables.rootClock.setFade(rootRow, k, v);

  /// Moves the time, length, looping, active and paused flags, own
  /// contribution and additive mix into entity [id] of [store], where they
  /// are read and written from now on.
  void bindClock(ChorePoses store, int id) {
    final t = store.tables.clock;
    t
      ..setTime(id, _fTime)
      ..setLength(id, _fLength)
      ..setOwn(id, _fOwn)
      ..setAdditive(id, _fAdditive);
    final f = t.flags(id) & ~_clockBits;
    t.setFlags(id, f | (_fFlags & _clockBits));
    clocks = store;
    clock = id;
  }

  /// Takes the values of a bound controller back into this object.
  void unbindClock() {
    if (clock < 0) return;
    final t = clocks!.tables.clock;
    _fTime = t.time(clock);
    _fLength = t.length(clock);
    _fOwn = t.own(clock);
    _fAdditive = t.additive(clock);
    _fFlags = (_fFlags & ~_clockBits) | (t.flags(clock) & _clockBits);
    clocks = null;
    clock = -1;
  }

  /// Moves every field that a root's advance reads and writes into entity
  /// [id] of [store], where they are read and written from now on.
  void bindRoot(ChorePoses store, int id) {
    final t = store.tables.rootClock;
    t
      ..setTime(id, _fTime)
      ..setLength(id, _fLength)
      ..setScale(id, _fScale)
      ..setOwn(id, _fOwn)
      ..setFade(id, fadeFrom, _fFadeFrom)
      ..setFade(id, fadeTo, _fFadeTo)
      ..setFade(id, fadeLength, _fFadeLength)
      ..setFade(id, fadeTime, _fFadeTime)
      ..setFade(id, fadeStart, _fFadeStart)
      ..setFlags(id, _fFlags);
    rootStore = store;
    rootRow = id;
  }

  /// Takes the values of a bound root's controller back into this object.
  void unbindRoot() {
    if (rootRow < 0) return;
    final t = rootStore!.tables.rootClock, id = rootRow;
    _fTime = t.time(id);
    _fLength = t.length(id);
    _fScale = t.scale(id);
    _fOwn = t.own(id);
    _fFadeFrom = t.fade(id, fadeFrom);
    _fFadeTo = t.fade(id, fadeTo);
    _fFadeLength = t.fade(id, fadeLength);
    _fFadeTime = t.fade(id, fadeTime);
    _fFadeStart = t.fade(id, fadeStart);
    _fFlags = t.flags(id);
    rootStore = null;
    rootRow = -1;
  }
}

/// The flags of a binding's controller that its `Clock` row holds.
const _clockBits = rootLooping | rootActive | rootPaused;
