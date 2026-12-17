import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'poses.g.dart';

/// The flags of a controller in a `RootClock` row. A `Clock` row holds
/// [rootLooping], [rootActive] and [rootPaused] at the same bits, with
/// `clockUpdated` at 2.
const rootLooping = 1, rootActive = 4, rootPaused = 8, rootEndPause = 16;
const rootManualTime = 32, rootFresh = 64, rootEnded = 128;
const rootFinished = 256, rootFadeOut = 512, rootFadeEased = 1024;
const rootPauseAtFadeEnd = 2048;

/// The elements of `RootClock.fade`.
const fadeFrom = 0, fadeTo = 1, fadeLength = 2, fadeTime = 3, fadeStart = 4;

/// The elements of `RootClock.next`.
const nextTime = 0, nextOwn = 1, nextFadeTime = 2;

/// The events of a step that run callbacks, which the step leaves to Dart:
/// the update after the end, a kill of a controller without length and a
/// fade's end.
const rootEventEnded = 1, rootEventKill = 2, rootEventFadeDone = 4;

/// One `PlaybackController::UpdateAll` step of each root chore's controller
/// with `RootRun`'s time, as `Controller.advance` takes it, into the row's
/// next fields. A step that would run callbacks sets the row's events and
/// leaves the rest to Dart, which runs `Controller.advance` from the row's
/// state.
final class RootStep extends ChunkSystem {
  // alloc-cold: once per store and isolate
  RootStep(this.t)
    : super(
        'root step',
        Query(t.rootClock.store, all: [t.rootClock]),
        writes: [t.rootClock],
      );

  final PosesTables t;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final c = t.rootClock..view(chunk);
    final dt = t.rootRun.dt, float = t.rootRun.float != 0;
    for (var r = from; r < to; r++) {
      stepRoot(c, r, dt, float);
    }
  }
}

final _f32b = Float32List(1);

@pragma('vm:prefer-inline')
double _f32(double v) {
  _f32b[0] = v;
  return _f32b[0];
}

/// Steps row [r] of the viewed chunk of [c] by [dt], in float with [float],
/// with `Controller.advance`'s arithmetic.
void stepRoot(RootClockTable c, int r, double dt, bool float) {
  final flags = c.flagsAt(r);
  var time = c.timeAt(r), own = c.ownAt(r);
  var fadeT = c.fadeAt(r, fadeTime);
  var next = flags, events = 0;
  if (flags & rootFresh != 0) {
    next = flags & ~rootFresh;
  } else if (flags & rootEnded != 0) {
    events = rootEventEnded;
  } else if (flags & rootActive != 0 &&
      flags & rootPaused == 0 &&
      flags & rootManualTime == 0) {
    final length = c.lengthAt(r);
    if (length < 1e-4) {
      events = rootEventKill;
    } else {
      final scale = c.scaleAt(r), scene = c.sceneAt(r);
      time = float
          ? _f32(_f32(_f32(_f32(dt) * scale) * scene) + time)
          : time + dt * scale * scene;
      final fadeL = c.fadeAt(r, fadeLength);
      if (fadeL > 0) {
        fadeT += dt;
        final from = c.fadeAt(r, fadeFrom), to = c.fadeAt(r, fadeTo);
        final bool done;
        if (flags & rootFadeEased != 0) {
          final start = c.fadeAt(r, fadeStart);
          final u = ((time - start) / fadeL).clamp(0.0, 1.0);
          final k = 1.5 * u * u - u * u * u + 0.5 * u;
          own = (from + (to - from) * k).clamp(0.0, 1.0);
          done = time - start >= fadeL;
        } else {
          final step = float
              ? _f32(_f32(_f32(to - from) / _f32(fadeL)) * _f32(dt))
              : (to - from) / fadeL * dt;
          final v = float ? _f32(own + step) : own + step;
          own = v.clamp(0.0, 1.0);
          done = step >= 0 ? own >= to : own <= to;
        }
        if (done) events = rootEventFadeDone;
      }
      if (events == 0 && !(time <= length && time >= 0)) {
        if (flags & rootLooping != 0 && length > 0) {
          if (!float) {
            time %= length;
          } else if (scale > 0) {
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
          next |= rootEnded;
        } else if (flags & rootEndPause != 0) {
          time = length;
          next |= rootPaused | rootEnded;
        } else {
          time = length;
          next |= rootEnded;
        }
      }
    }
  }
  c
    ..setNextAt(r, nextTime, time)
    ..setNextAt(r, nextOwn, own)
    ..setNextAt(r, nextFadeTime, fadeT)
    ..setNextFlagsAt(r, next)
    ..setEventsAt(r, events);
}
