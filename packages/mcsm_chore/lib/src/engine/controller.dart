import 'package:mcsm_snap/mcsm_snap.dart';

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

  /// A controller a snapshot's restore makes: its parent's children list is
  /// restored as it was (this one isn't added to it here).
  Controller.snapNew(this.parent)
    : length = 0,
      priority = 100,
      looping = false,
      endPause = false,
      manualTime = false;

  /// A snapshot of the controller's state (everything but [parent]).
  void snapWrite(SnapWriter w) {
    w
      ..f64(time)
      ..f64(length)
      ..f64(timeScale)
      ..int_(priority)
      ..boolean(looping)
      ..boolean(endPause)
      ..boolean(manualTime)
      ..boolean(paused)
      ..f64(ownContribution)
      ..f64(ownSoundVolume)
      ..f64(additiveMix)
      ..list(children, w.ref)
      ..values(onEnded)
      ..values(onStopped)
      ..values(onActivated)
      ..values(onRemoved)
      ..values(onFinished)
      ..values(onFadeDone)
      ..value(sceneTimeScale)
      ..boolean(_active)
      ..boolean(_fresh)
      ..boolean(_ended)
      ..boolean(_finished)
      ..f64(_fadeFrom)
      ..f64(_fadeTo)
      ..f64(_fadeLength)
      ..f64(_fadeTime)
      ..f64(_fadeStart)
      ..boolean(_fadeOut)
      ..boolean(_fadeEased)
      ..boolean(_pauseAtFadeEnd);
  }

  void snapRead(SnapReader r) {
    time = r.f64();
    length = r.f64();
    timeScale = r.f64();
    priority = r.int_();
    looping = r.boolean();
    endPause = r.boolean();
    manualTime = r.boolean();
    paused = r.boolean();
    ownContribution = r.f64();
    ownSoundVolume = r.f64();
    additiveMix = r.f64();
    r.listInto(children, r.ref<Controller>);
    r.listInto(onEnded, r.ref<void Function()>);
    r.listInto(onStopped, r.ref<void Function()>);
    r.listInto(onActivated, r.ref<void Function()>);
    r.listInto(onRemoved, r.ref<void Function()>);
    r.listInto(onFinished, r.ref<void Function()>);
    r.listInto(onFadeDone, r.ref<void Function()>);
    sceneTimeScale = r.ref<double Function()?>();
    _active = r.boolean();
    _fresh = r.boolean();
    _ended = r.boolean();
    _finished = r.boolean();
    _fadeFrom = r.f64();
    _fadeTo = r.f64();
    _fadeLength = r.f64();
    _fadeTime = r.f64();
    _fadeStart = r.f64();
    _fadeOut = r.boolean();
    _fadeEased = r.boolean();
    _pauseAtFadeEnd = r.boolean();
  }

  double time = 0, length, timeScale = 1;
  int priority;
  bool looping, endPause, manualTime, paused = false;

  /// This controller's own weight; [contribution] multiplies in the parents'.
  double ownContribution = 1;

  /// `ControllerSetSoundVolume`'s own value (+0x50, 0x5fc8e0); default 1.
  double ownSoundVolume = 1;

  /// The effective sound volume (+0x24): own × the parent's. The exe keeps
  /// it pushed down the tree on every set (0x5fc8e0 → 0x5fc5c0) and on
  /// parenting (0x5fe162: own × parent +0x24), so it always equals this
  /// product. Chore sound/voice channels scale by their resource
  /// controller's value (0x9d7110).
  double get soundVolume => ownSoundVolume * (parent?.soundVolume ?? 1);

  /// 1 − `additive(t)` (0x5fc500).
  double additiveMix = 1;

  final Controller? parent;
  final children = <Controller>[];

  /// The end callbacks (+0x8c): the update after the end (or a fade-out's
  /// completion), and synchronously on [kill].
  final onEnded = <void Function()>[];

  /// Deactivation (+0x94): the controller stops contributing.
  final onStopped = <void Function()>[];

  /// Activation (+0x94 again, now active): `Play`, `Pause` or `FadeIn` of
  /// an inactive controller runs 0x5fd750(1), which calls its own +0x94
  /// list with the active flag set; the children it activates with it
  /// (0x5fc6a0) run none. A chore's ChoreAgentInst callback 0x7deb10 there
  /// re-applies the chore agents' attachments when a `ControllerStop`'d
  /// chore is resumed [ORACLE 2026-10-30, Wine oracle, Ep101 Town Fair:
  /// `skM1_idle_otisHoldsAxe` stopped, `obj_axeStoneA` detached by Lua,
  /// `ControllerPlay` puts it back on Otis's wrist_R by the next frame;
  /// `ControllerPause` + `ControllerPlay` of the playing chore doesn't].
  final onActivated = <void Function()>[];

  /// The owner's removal, from [stop] (the natural end, [kill], a
  /// fade-out's end), never from [stopNow]: the chore engine takes a root
  /// chore out of its playing list here and lets its held transient keys
  /// go, as the exe's +0x90 list does (where AddAnimation hooks 0x95f5f0).
  /// A [stopNow]'d controller stays registered until it is killed (its keys
  /// stay in E, mirroring R while it gives nothing) and [play] resumes it.
  final onRemoved = <void Function()>[];

  /// The kill/finish callbacks (+0x90).
  final onFinished = <void Function()>[];

  /// A fade completed (+0x98).
  final onFadeDone = <void Function()>[];

  /// This controller's bound scene's time scale (`ControllerSetScene`,
  /// `Chore::Play`'s first agent; root +0x7c) — read through the root.
  double Function()? sceneTimeScale;

  Controller get root {
    var c = this;
    while (c.parent != null) {
      c = c.parent!;
    }
    return c;
  }

  /// S (0x5fcf30): the root's bound scene's time scale, 1 when unbound.
  double get sceneScale => root.sceneTimeScale?.call() ?? 1;

  bool _active = false, _fresh = false, _ended = false, _finished = false;
  double _fadeFrom = 1, _fadeTo = 1, _fadeLength = 0, _fadeTime = 0;
  double _fadeStart = 0;
  bool _fadeOut = false, _fadeEased = false, _pauseAtFadeEnd = false;

  bool get active => _active;

  /// `ControllerIsPlaying`: active or fresh (0x01000000 | 0x4).
  bool get playing => _active || _fresh;

  /// Finished (0x1000): the end path, [kill], or an immediate [fadeOut].
  bool get finished => _finished;

  /// A [fadeTo] is still under way.
  bool get fading => _fadeLength > 0;

  /// Clamped at the length and waiting for the next update to stop.
  bool get ended => _ended;

  /// Own × the parent's (0x5fdb4e); 0 once stopped.
  /// (No `?.`/`??` on the parent's: a nullable double is boxed, and this is
  /// read for every resource of every chore each frame; perf4.)
  double get contribution {
    if (!_active) return 0;
    final p = parent;
    return ownContribution * (p == null ? 1.0 : p.contribution);
  }

  /// Play (0x5fc2d0): active, fresh, unpaused. An inactive controller is
  /// activated with its children (0x5fd750(1) → 0x5fc6a0 down the +0x84
  /// list), so a `ControllerStop`'d chore resumes whole.
  void play() {
    _activateOwn();
    _fresh = true;
    paused = false;
  }

  /// `ControllerPause` (0x74b630): active, paused and fresh (0x24).
  void pause() {
    _activateOwn();
    paused = true;
    _fresh = true;
  }

  /// 0x5fd750(1) on this controller: activated with its children, then its
  /// own [onActivated] list.
  void _activateOwn() {
    if (_active) return;
    _activate();
    _fire(onActivated);
  }

  void _activate() {
    if (_active) return;
    _active = true;
    for (final c in children) {
      c._activate();
    }
  }

  /// Fades [ownContribution] linearly to [c] over [seconds] of updates;
  /// [pauseAtEnd] pauses when it completes (0x800000, `ControllerFadeTo`).
  void fadeTo(double c, double seconds, {bool pauseAtEnd = false}) {
    _fadeOut = false;
    _fadeEased = false;
    if (seconds <= 0 || c == ownContribution) {
      ownContribution = c;
      _fadeLength = 0;
      if (pauseAtEnd) paused = true;
      return;
    }
    _fadeFrom = ownContribution;
    _fadeTo = c;
    _fadeLength = seconds;
    _fadeTime = 0;
    _fadeStart = time;
    _pauseAtFadeEnd = pauseAtEnd;
  }

  /// `ControllerFadeOut` (0x5fd110): to 0 over [seconds] (linear, or the
  /// eased curve of controller time); completion ends the controller. With
  /// nothing to fade it finishes now (finish callbacks only).
  void fadeOut(double seconds, {bool eased = false}) {
    if (ownContribution <= 0 || seconds <= 0) {
      paused = false;
      _fresh = false;
      stop();
      _finish();
      return;
    }
    fadeTo(0, seconds);
    _fadeOut = true;
    _fadeEased = eased;
  }

  /// Fade-in (0x5fd080): unpauses and re-arms the play frame; a positive
  /// [seconds] restarts the weight at 0 and fades it to 1 (0x5fd0b0).
  void fadeIn(double seconds) {
    paused = false;
    _fresh = true;
    if (seconds > 0) ownContribution = 0;
    fadeTo(1, seconds);
  }

  /// One `PlaybackController::UpdateAll` pass (0x5fdc00) for this
  /// controller.
  void advance(double dt) {
    // Play/Pause/FadeIn's update flag: this pass only clears it (0x5fdc61).
    if (_fresh) {
      _fresh = false;
      return;
    }
    if (_ended) {
      // Reached end (0x8): the end callbacks, then deactivate and finish
      // unless paused; finished either way (0x5fdc74..0x5fdca0).
      _ended = false;
      _fire(onEnded);
      if (!paused) {
        stop();
        _fire(onFinished);
      }
      _finished = true;
      return;
    }
    _update(dt);
  }

  /// `Update` (0x5fd790): only an active, unpaused, self-timed controller.
  void _update(double dt) {
    if (!_active || paused || manualTime) return;
    if (length < 1e-4) {
      kill();
      return;
    }
    time += dt * timeScale * sceneScale;
    if (_fadeLength > 0) _stepFade(dt);
    if (time <= length && time >= 0) return;
    if (looping && length > 0) {
      time %= length;
    } else if (time < 0) {
      time = 0;
      _ended = true;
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

  /// The fade step (0x5fd520).
  void _stepFade(double dt) {
    _fadeTime += dt;
    final double k;
    if (_fadeEased) {
      final u = ((time - _fadeStart) / _fadeLength).clamp(0.0, 1.0);
      k = 1.5 * u * u - u * u * u + 0.5 * u;
    } else {
      k = (_fadeTime / _fadeLength).clamp(0.0, 1.0);
    }
    ownContribution = (_fadeFrom + (_fadeTo - _fadeFrom) * k).clamp(0.0, 1.0);
    final done = _fadeEased
        ? time - _fadeStart >= _fadeLength
        : _fadeTime >= _fadeLength;
    if (!done) return;
    ownContribution = _fadeTo;
    _fadeLength = 0;
    _fire(onFadeDone);
    if (_fadeOut) {
      _fadeOut = false;
      _ended = true;
    } else if (_pauseAtFadeEnd) {
      paused = true;
    }
    _pauseAtFadeEnd = false;
  }

  /// `Kill` (0x5fd710): the end callbacks now, deactivate, finish.
  void kill() {
    _fresh = false;
    _fire(onEnded);
    stop();
    _finish();
  }

  /// `ControllerStop` (0x74b740 → 0x5fc310): unpaused, not fresh,
  /// deactivated (0x5fd750(0), the +0x94 list); no end or finish callbacks
  /// and no removal: the +0x90 list doesn't run, so the chore keeps its
  /// place in the AnimationManager and its held transient keys stay in E
  /// (mirroring R, its contribution is 0) until a [kill]; `ControllerPlay`
  /// resumes it from its time. [ORACLE 2026-10-30, Wine oracle.]
  void stopNow() {
    paused = false;
    _fresh = false;
    _deactivate();
  }

  /// [stopNow] with the owner's removal (what the port's [stopNow] did
  /// before 2026-10-30; the hidden agents' base layers, which the port
  /// plays anew at the show).
  void stopNowAndRemove() {
    paused = false;
    _fresh = false;
    stop();
  }

  void _finish() {
    _fire(onFinished);
    _finished = true;
  }

  static void _fire(List<void Function()> fs) {
    for (final f in [...fs]) {
      f();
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

  /// Deactivates, zeroes the contribution and stops the children
  /// (0x5fd2d0), with the owner's removal ([onRemoved], also for a
  /// controller [stopNow] had deactivated before). The removal runs before
  /// the deactivation callbacks, as the port has always ordered them (the
  /// exe runs +0x94 first; nothing seen depends on it, the event log's
  /// order within the frame does).
  void stop() {
    final was = _active;
    _clearActive();
    _fire(onRemoved);
    if (was) _fire(onStopped);
  }

  void _deactivate() {
    if (!_active) return;
    _clearActive();
    _fire(onStopped);
  }

  void _clearActive() {
    if (!_active) return;
    _active = false;
    _ended = false;
    for (final c in children) {
      c._deactivate();
    }
  }
}
