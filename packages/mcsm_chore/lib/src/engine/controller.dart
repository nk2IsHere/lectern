import 'dart:typed_data';

import 'package:prismarine_snap/prismarine_snap.dart';

import '../pose/clock_system.dart' show clockLooping;
import '../pose/pose_store.dart';

/// One float32 rounding without an allocation (the S2 time step).
final _f32b = Float32List(1);
double _f32(double v) {
  _f32b[0] = v;
  return _f32b[0];
}

/// A playback controller (see formats/telltale/engine-api/scenes.md,
/// "Controllers"). Chores own a root controller; each resource gets a child
/// whose time the chore sets ([manualTime]).
class Controller {
  Controller({
    double length = 0,
    this.priority = 100,
    bool looping = false,
    this.endPause = false,
    this.manualTime = false,
    this.parent,
  }) : _length = length,
       _looping = looping {
    parent?.children.add(this);
  }

  /// A controller a snapshot's restore makes: its parent's children list is
  /// restored as it was (this one isn't added to it here).
  Controller.snapNew(this.parent)
    : _length = 0,
      priority = 100,
      _looping = false,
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
      ..value(sceneClock)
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
    sceneClock = r.ref<SceneClock?>();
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

  double _time = 0, _length, _own = 1, _additive = 1;
  bool _looping;

  /// The store and the `Clock` entity of a bound resource binding's
  /// controller, which hold its time, length, looping, own contribution and
  /// additive mix. The entity is -1 while this object holds them.
  ChorePoses? clocks;
  int clock = -1;

  @pragma('vm:prefer-inline')
  double get time => clock < 0 ? _time : clocks!.tables.clock.time(clock);
  @pragma('vm:prefer-inline')
  set time(double v) {
    if (clock < 0) {
      _time = v;
    } else {
      clocks!.tables.clock.setTime(clock, v);
    }
  }

  @pragma('vm:prefer-inline')
  double get length => clock < 0 ? _length : clocks!.tables.clock.length(clock);
  @pragma('vm:prefer-inline')
  set length(double v) {
    if (clock < 0) {
      _length = v;
    } else {
      clocks!.tables.clock.setLength(clock, v);
    }
  }

  @pragma('vm:prefer-inline')
  bool get looping => clock < 0
      ? _looping
      : clocks!.tables.clock.flags(clock) & clockLooping != 0;
  @pragma('vm:prefer-inline')
  set looping(bool v) {
    if (clock < 0) {
      _looping = v;
      return;
    }
    final t = clocks!.tables.clock, f = t.flags(clock);
    t.setFlags(clock, v ? f | clockLooping : f & ~clockLooping);
  }

  /// This controller's own weight; [contribution] multiplies in the parents'.
  @pragma('vm:prefer-inline')
  double get ownContribution =>
      clock < 0 ? _own : clocks!.tables.clock.own(clock);
  @pragma('vm:prefer-inline')
  set ownContribution(double v) {
    if (clock < 0) {
      _own = v;
    } else {
      clocks!.tables.clock.setOwn(clock, v);
    }
  }

  /// 1 − `additive(t)`.
  @pragma('vm:prefer-inline')
  double get additiveMix =>
      clock < 0 ? _additive : clocks!.tables.clock.additive(clock);
  @pragma('vm:prefer-inline')
  set additiveMix(double v) {
    if (clock < 0) {
      _additive = v;
    } else {
      clocks!.tables.clock.setAdditive(clock, v);
    }
  }

  /// Moves the time, length, looping, own contribution and additive mix into
  /// entity [id] of [store], where they are read and written from now on.
  void bindClock(ChorePoses store, int id) {
    final t = store.tables.clock;
    t
      ..setTime(id, _time)
      ..setLength(id, _length)
      ..setOwn(id, _own)
      ..setAdditive(id, _additive);
    final f = t.flags(id);
    t.setFlags(id, _looping ? f | clockLooping : f & ~clockLooping);
    clocks = store;
    clock = id;
  }

  /// Takes the values of a bound controller back into this object.
  void unbindClock() {
    if (clock < 0) return;
    _time = time;
    _length = length;
    _looping = looping;
    _own = ownContribution;
    _additive = additiveMix;
    clocks = null;
    clock = -1;
  }

  double timeScale = 1;
  int priority;
  bool endPause, manualTime, paused = false;

  /// `ControllerSetSoundVolume`'s own value; default 1.
  double ownSoundVolume = 1;

  /// The effective sound volume: own × the parent's. The exe pushes it down
  /// the tree on every set and on parenting, so it always equals this
  /// product (see formats/telltale/engine-api/scenes.md, "Sound volume").
  /// Chore sound/voice channels scale by their resource controller's value.
  double get soundVolume => ownSoundVolume * (parent?.soundVolume ?? 1);

  final Controller? parent;
  final children = <Controller>[];

  /// The end callbacks: the update after the end (or a fade-out's
  /// completion), and synchronously on [kill].
  final onEnded = <void Function()>[];

  /// Deactivation: the controller stops contributing.
  final onStopped = <void Function()>[];

  /// Activation (the same list, now active): `Play`, `Pause` or `FadeIn` of
  /// an inactive controller calls it; the children activated with it run
  /// none. A chore re-applies its agents' attachments here when a
  /// `ControllerStop`'d chore is resumed
  /// [ORACLE ep101 TownFair skM1_idle_otisHoldsAxe resume].
  final onActivated = <void Function()>[];

  /// The owner's removal, from [stop] (the natural end, [kill], a
  /// fade-out's end), never from [stopNow]: the chore engine takes a root
  /// chore out of its playing list here and lets its held transient keys
  /// go, as the exe's kill/finish list does.
  /// A [stopNow]'d controller stays registered until it is killed (its keys
  /// stay in E, mirroring R while it gives nothing) and [play] resumes it.
  final onRemoved = <void Function()>[];

  /// The kill/finish callbacks.
  final onFinished = <void Function()>[];

  /// A fade completed.
  final onFadeDone = <void Function()>[];

  /// This controller's bound scene (`ControllerSetScene`, `Chore::Play`'s
  /// first agent), whose time scale it reads through the root: an object,
  /// not a closure (a closure's double result was boxed per controller a
  /// frame; perf).
  SceneClock? sceneClock;

  Controller get root {
    var c = this;
    while (c.parent != null) {
      c = c.parent!;
    }
    return c;
  }

  /// S: the root's bound scene's time scale, 1 when unbound.
  double get sceneScale => root.sceneClock?.timeScale ?? 1;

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

  /// Marks it as at its end (0x8) now, so its next update ends it
  /// (Minecraft2.exe's `ChoreGoToPauseAndKill`).
  void markEnded() => _ended = true;

  /// Own × the parent's; 0 once stopped.
  /// (No `?.`/`??` on the parent's: a nullable double is boxed, and this is
  /// read for every resource of every chore each frame; perf.)
  double get contribution {
    if (!_active) return 0;
    final p = parent;
    return ownContribution * (p == null ? 1.0 : p.contribution);
  }

  /// Play: active, fresh, unpaused. An inactive controller is activated
  /// with its children, so a `ControllerStop`'d chore resumes whole.
  void play() {
    _activateOwn();
    _fresh = true;
    paused = false;
  }

  /// `ControllerPause`: active, paused and fresh (0x24).
  void pause() {
    _activateOwn();
    paused = true;
    _fresh = true;
  }

  /// The activation: this controller and its children, then its own
  /// [onActivated] list.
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

  /// `ControllerFadeOut`: to 0 over [seconds] (linear, or the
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

  /// Fade-in: unpauses and re-arms the play frame; a positive [seconds]
  /// restarts the weight at 0 and fades it to 1, [eased] on the eased curve
  /// of controller time from the time now (as [fadeOut]'s).
  void fadeIn(double seconds, {bool eased = false}) {
    paused = false;
    _fresh = true;
    if (seconds > 0) ownContribution = 0;
    fadeTo(1, seconds);
    _fadeEased = eased;
  }

  /// One `PlaybackController::UpdateAll` pass for this
  /// controller.
  /// [floatTime]: Minecraft2.exe's step, in float throughout (see
  /// [_update]).
  void advance(double dt, [bool floatTime = false]) {
    // Play/Pause/FadeIn's update flag: this pass only clears it.
    if (_fresh) {
      _fresh = false;
      return;
    }
    if (_ended) {
      // Reached end (0x8): the end callbacks, then deactivate and finish
      // unless paused; finished either way.
      _ended = false;
      _fire(onEnded);
      if (!paused) {
        stop();
        _fire(onFinished);
      }
      _finished = true;
      return;
    }
    _update(dt, floatTime);
  }

  /// `Update`: only an active, unpaused, self-timed controller.
  ///
  /// With [floatTime] the time steps as Minecraft2.exe's does, every step
  /// rounded to float (`mulss` dt by the time scale and the scene scale,
  /// `addss` the time), and a loop wraps by subtracting its length while
  /// past it (formats/s2/chores.md "The controller's time").
  void _update(double dt, bool floatTime) {
    if (!_active || paused || manualTime) return;
    if (length < 1e-4) {
      kill();
      return;
    }
    time = floatTime
        ? _f32(_f32(_f32(_f32(dt) * timeScale) * sceneScale) + time)
        : time + dt * timeScale * sceneScale;
    if (_fadeLength > 0) _stepFade(dt, floatTime);
    if (time <= length && time >= 0) return;
    if (looping && length > 0) {
      if (!floatTime) {
        time %= length;
      } else if (timeScale > 0) {
        while (time > length) {
          time = _f32(time - length);
        }
      } else {
        while (time < 0) {
          time = _f32(time + length);
        }
      }
    } else if (time < 0) {
      time = 0;
      _ended = true;
    } else if (endPause) {
      // Paused + reached end (0x28).
      time = length;
      paused = true;
      _ended = true;
    } else {
      time = length;
      _ended = true;
    }
  }

  /// The fade step: a linear fade (mode 0) moves the contribution by
  /// (target − start) / length × dt each update and is done when it reaches
  /// the target (clamped to [0, 1]); in float with [floatTime]
  /// (formats/telltale/sound-runtime.md "Music"). An eased fade
  /// follows the curve of the controller's time.
  void _stepFade(double dt, bool floatTime) {
    _fadeTime += dt;
    final bool done;
    if (_fadeEased) {
      final u = ((time - _fadeStart) / _fadeLength).clamp(0.0, 1.0);
      final k = 1.5 * u * u - u * u * u + 0.5 * u;
      ownContribution = (_fadeFrom + (_fadeTo - _fadeFrom) * k).clamp(0.0, 1.0);
      done = time - _fadeStart >= _fadeLength;
    } else {
      final step = floatTime
          ? _f32(_f32(_f32(_fadeTo - _fadeFrom) / _f32(_fadeLength)) * _f32(dt))
          : (_fadeTo - _fadeFrom) / _fadeLength * dt;
      final c = floatTime
          ? _f32(ownContribution + step)
          : ownContribution + step;
      ownContribution = c.clamp(0.0, 1.0);
      done = step >= 0
          ? ownContribution >= _fadeTo
          : ownContribution <= _fadeTo;
    }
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

  /// `Kill`: the end callbacks now, deactivate, finish.
  void kill() {
    _fresh = false;
    _fire(onEnded);
    stop();
    _finish();
  }

  /// `ControllerStop`: unpaused, not fresh, deactivated; no end or finish
  /// callbacks and no removal, so the chore keeps its place in the
  /// AnimationManager and its held transient keys stay in E (mirroring R,
  /// its contribution is 0) until a [kill]; `ControllerPlay` resumes it
  /// from its time (see formats/telltale/engine-api/properties.md,
  /// "ControllerStop keeps the keys").
  void stopNow() {
    paused = false;
    _fresh = false;
    _deactivate();
  }

  /// [stopNow] with the owner's removal (the hidden agents' base layers,
  /// which are played anew at the show).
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

  /// SetTime: a zero length adopts [t]; past the length clamps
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

  /// Deactivates, zeroes the contribution and stops the children, with the
  /// owner's removal ([onRemoved], also for a controller [stopNow] had
  /// deactivated before). The removal runs before the deactivation
  /// callbacks, the reverse of the exe; nothing seen depends on it, but the
  /// event log's order within the frame does.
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

/// A scene's time scale as controllers read it (the game's scene extends
/// it): a field of this class, read without a call (an interface getter's
/// double came boxed, one per controller a frame; perf).
class SceneClock {
  double timeScale = 1;
}
