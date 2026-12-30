// The body of an enemy with many legs that crawls. No clip moves it: each foot
// stands at its place on the ground until its group steps, and the legs bend to
// their feet. Thus nothing slides when it goes to a side, turns or is thrown.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show letGo;
import 'bridge.dart';
import 'foe.dart';
import 'foe_body.dart';
import 'gait.dart' show easeShare, rootOf, sizeOf, wrapAngle;
import 'impact.dart' show SoundPick;
import 'leap.dart' show LeapPhase;
import 'legs.dart';
import 'target.dart' show FoeView;
import 'turn.dart';
import 'values.dart';

/// The values of a body that crawls.
final class CrawlValues {
  CrawlValues(ValueMap v)
    : clip = v.text('clip'),
      stride = v.number('stride', 0.44),
      quick = v.number('quick', 0.085),
      slow = v.number('slow', 0.16),
      lift = v.number('lift', 0.13),
      narrow = v.number('narrow', 0.85),
      turns = v.angle('turns', 45),
      crouch = v.number('crouch', 0.24),
      back = v.number('back', 0.2),
      step = SoundPick.list(v, 'step'),
      jump = SoundPick.list(v, 'jump'),
      lands = SoundPick.list(v, 'lands'),
      falls = SoundPick.list(v, 'falls'),
      dies = SoundPick.list(v, 'dies'),
      comes = SoundPick.list(v, 'comes') {
    v.check();
  }

  /// The clip in whose first frame it stands, or empty for a body that walks by
  /// clips.
  final String clip;

  /// The way that a foot goes on at once, and the seconds of the quickest and the
  /// slowest step.
  final double stride, quick, slow;

  /// The height of a step, and the share of the stand's width in a run.
  final double lift, narrow;

  /// How far the body turns away from the look to the way that it goes.
  final double turns;

  /// How far the body goes down and back before a leap.
  final double crouch, back;

  /// The sounds of a step of four feet, of a leap and its end, and of a body that
  /// falls on its back, after a parry and in its death, and the one as it begins
  /// to fall into the fight.
  final List<SoundPick> step, jump, lands, falls, dies, comes;

  bool get isEmpty => clip.isEmpty;
}

/// How the body lies.
enum _Pose { stands, crouches, flies, climbs, lies, dazed }

/// The body of one enemy that crawls.
final class CrawlingBody extends FoeBody {
  CrawlingBody(this._foe) : values = _foe.values.crawl;
  final Foe _foe;
  final CrawlValues values;

  /// The legs of its skeleton, null for another one.
  Legs? get legs => _legs;
  Legs? _legs;
  JointPose? _layer;
  List<Controller> _runs = const [];

  @override
  bool get isOn => _layer != null;
  @override
  double get yaw => _yaw;
  @override
  double get faces => _faces;
  @override
  bool get isOwn => true;

  @override
  double get offX => _shift * libm.sin(_yaw) * _size;
  @override
  double get offY => (_rise + _hop) * _size;
  @override
  double get offZ => _shift * libm.cos(_yaw) * _size;
  double get _size => _foe.values.size;

  /// The way of the body and that of the look.
  double _yaw = 0, _faces = 0;

  /// The height over the stand, the way ahead of the feet, and the turns of the
  /// body, nose down and to its left side up, with their speeds.
  double _rise = 0, _shift = 0, _pitch = 0, _roll = 0;
  double _rises = 0, _shifts = 0, _pitches = 0, _rolls = 0;

  /// The speed over the ground, a little later than it is, that of the turn, and
  /// the place in the last frame.
  double _vx = 0, _vz = 0, _spin = 0;
  double _wasX = 0, _wasY = 0, _wasZ = 0;
  bool _known = false;

  /// The turn over its back, 0 to 1, the hop with it, whether it turns to its feet
  /// again, and the time of its breath.
  double _over = 0, _hop = 0, _time = 0;
  bool _rights = false;

  /// The turns of the head and of the tail.
  double _headYaw = 0, _headPitch = 0, _tailYaw = 0, _tailPitch = 0;

  final _root = Turn(), _by = Turn();

  /// Above the idle and the clips of a hit, below those that a scene plays.
  static const _at = 9850;

  // alloc-cold: once per fight
  @override
  void start(GameSession s) {
    final a = _foe.agent, file = a.data.skeleton;
    final sk = file == null ? null : s.slice.skeleton(file);
    final legs = _legs = Legs.of(sk, s.runtime.engine, a.name, values);
    if (legs == null) return;
    final c = Controller(length: 1, priority: _at, manualTime: true)..play();
    _runs = s.animations;
    _layer = JointPose(a.name, c, joints: legs.joints, scene: a.scene.name);
    s.runtime.engine.addLayer(_layer!);
  }

  // alloc-cold: once per restore
  @override
  void restored(GameSession s) {
    final a = _foe.agent, file = a.data.skeleton;
    final sk = file == null ? null : s.slice.skeleton(file);
    _legs = Legs.of(sk, s.runtime.engine, a.name, values);
    _legs?.takeState(_state);
    _runs = s.animations;
  }

  @override
  void stop(double seconds) {
    if (_layer case final l?) letGo(l.controller, seconds, _runs);
    _layer = null;
  }

  @override
  void stand(double yaw) {
    _yaw = _faces = yaw;
    _known = false;
  }

  /// The pose of the last frame, by which it knows what begins.
  _Pose _was = _Pose.stands;

  /// Finds the sound of this frame.
  void _hear(_Pose now) {
    final legs = _legs!, k = values, begins = now != _was;
    if (_foe.dying >= 0) {
      if (begins && now == _Pose.lies) _says(k.dies, 1);
    } else if (begins && now == _Pose.lies) {
      _says(k.falls, 1);
    } else if (_foe.feet.landed > 2) {
      _says(k.lands, 1);
    } else if (begins && now == _Pose.flies && _foe.feet.rises > 2) {
      _says(k.jump, 1);
    } else if (legs.stepped) {
      _says(k.step, 0.6 + 0.4 * libm.sin(_time * 7));
    }
    legs.stepped = false;
  }

  void _says(List<SoundPick> all, double part) {
    if (all.isEmpty || says != null) return;
    says = all;
    loud = part;
  }

  _Pose get _now {
    final o = _foe;
    if (_over > 0) return _Pose.lies;
    if (o.isOpen) return _Pose.dazed;
    if (o.climb?.isOn ?? false) return _Pose.climbs;
    return switch (o.leap?.phase) {
      LeapPhase.crouches => _Pose.crouches,
      _ when o.feet.inAir => _Pose.flies,
      _ => _Pose.stands,
    };
  }

  @override
  void update(double dt, double look, double wants, FoeView v) {
    final o = _foe, legs = _legs;
    if (legs == null) return;
    final x = o.x, y = o.feet.shown, z = o.z;
    final jump = _known
        ? sizeOf(x - _wasX) + sizeOf(y - _wasY) + sizeOf(z - _wasZ)
        : 9.0;
    if (jump > 1.2) {
      // The scripts put it somewhere else.
      _wasX = x;
      _wasY = y;
      _wasZ = z;
      _vx = _vz = _spin = 0;
      _yaw = look;
    }
    // A dead one stops trembling.
    _time += o.dying < 0 ? dt : dt * math.max<double>(0.0, 1 - 2 * o.dying);
    final gx = (x - _wasX) / dt, gz = (z - _wasZ) / dt;
    final share = easeShare(dt, 0.04), ox = _vx, oz = _vz;
    _vx += (gx - _vx) * share;
    _vz += (gz - _vz) * share;
    _wasX = x;
    _wasY = y;
    _wasZ = z;
    _faces = look;
    _turn(dt, look);
    _flip(dt);
    final now = _now;
    _sway(dt, now, (_vx - ox) / dt, (_vz - oz) / dt);
    _look(dt, now, v);
    if (jump > 1.2) {
      _known = true;
      pose();
      legs.stands(v.ground, o.y);
    }
    _hear(now);
    _was = now;
    legs.climbs = now == _Pose.climbs && !o.climb!.isOver;
    final free = now == _Pose.flies || now == _Pose.lies || legs.climbs;
    legs
      ..speedX = _vx
      ..speedZ = _vz
      ..spin = _spin
      ..update(dt, v.ground, o.y, o.feet.rises, _time, free, _over > 0);
  }

  /// Turns to the look, and in part to the way that it goes.
  void _turn(double dt, double look) {
    final v = rootOf(_vx * _vx + _vz * _vz), o = _foe;
    var to = look;
    if (o.climb case final c? when c.isOn) {
      to = c.yaw;
    } else if (v > 0.6 && o.striking < 0 && !o.isOpen && !o.push.on) {
      final off = wrapAngle(libm.atan2(_vx, _vz) - look);
      // Backwards it keeps its look.
      final part = clampDouble((2.6 - sizeOf(off)) / 0.8, 0, 1);
      to += clampDouble(off * 0.7, -values.turns, values.turns) * part;
    }
    final most = 8 * dt, was = _yaw;
    final step = clampDouble(
      wrapAngle(to - _yaw) * easeShare(dt, 0.1),
      -most,
      most,
    );
    _yaw = wrapAngle(_yaw + step);
    _spin += (wrapAngle(_yaw - was) / dt - _spin) * easeShare(dt, 0.04);
  }

  /// The seconds in which it turns over.
  static const _flips = 0.34;

  /// Turns it on its back in its death and after a parry, from which it gets up
  /// again.
  void _flip(double dt) {
    final o = _foe;
    if (o.dying >= 0 || o.isOpen && o.isThrown && o.opened > _flips) {
      _rights = false;
      _over = math.min(1.0, _over + dt / _flips);
    } else if (_over > 0) {
      _rights = true;
      _over = math.max(0.0, _over - dt / _flips);
      if (_over > 0) return;
      _rights = false;
      _yaw = wrapAngle(_yaw + math.pi);
      _headYaw = _tailYaw = 0;
    }
  }

  /// The force of a spring of the quickness [w] that goes to [to].
  static double _force(double at, double speed, double to, double w) =>
      (to - at) * w * w - 1.3 * w * speed;

  /// The springs of the body.
  void _sway(double dt, _Pose now, double ax, double az) {
    final o = _foe, sn = libm.sin(_yaw), cs = libm.cos(_yaw);
    final ahead = ax * sn + az * cs, aside = ax * cs - az * sn;
    final v = rootOf(_vx * _vx + _vz * _vz), run = math.min(1.0, v / 3);
    var rise = 0.012 * libm.sin(_time * 2.4) * (1 - run) - 0.045 * run;
    var shift = 0.0, w = 20.0;
    var pitch = clampDouble(-ahead * 0.006, -0.16, 0.16);
    var roll = clampDouble(aside * 0.006, -0.14, 0.14);
    switch (now) {
      case _Pose.stands:
        break;
      case _Pose.crouches:
        // Low and back, the nose a little up, and trembling at the end.
        final k = o.leap!, part = math.min(1.0, k.time / k.values.crouch);
        rise = -values.crouch;
        shift = -values.back;
        pitch = -0.1;
        roll = 0.05 * part * part * libm.sin(_time * 55);
        w = 16;
      case _Pose.climbs:
        // Along the wall, the belly to it.
        final up = !o.climb!.isOver;
        rise = up ? 0.28 : 0.05;
        pitch = up ? -1.4 : -0.3;
        roll = 0;
        w = 17;
      case _Pose.flies:
        rise = 0;
        pitch = clampDouble(-o.feet.rises * 0.07, -0.55, 0.5);
        roll = 0;
        w = 26;
      case _Pose.dazed:
        rise = -0.3;
        pitch = 0.06;
        roll = 0.07 * libm.sin(_time * 9);
        w = 22;
      case _Pose.lies:
        rise = -0.27;
        pitch = 0;
        roll = 0.05 * libm.sin(_time * 14);
        w = 22;
    }
    if (o.feet.landed > 2) {
      _rises -= math.min<double>(3.2, o.feet.landed * 0.35);
    }
    _rises += _force(_rise, _rises, rise, w) * dt;
    _rise = clampDouble(_rise + _rises * dt, -0.34, 0.35);
    _shifts += _force(_shift, _shifts, shift, w) * dt;
    _shift += _shifts * dt;
    _pitches += _force(_pitch, _pitches, pitch, w) * dt;
    _pitch += _pitches * dt;
    _rolls += _force(_roll, _rolls, roll, w) * dt;
    _roll += _rolls * dt;
  }

  /// Turns the head to the one whom it fights, and lets the tail come after.
  void _look(double dt, _Pose now, FoeView v) {
    final o = _foe, calm = now != _Pose.lies;
    final dx = v.x - o.x, dz = v.z - o.z, d = rootOf(dx * dx + dz * dz);
    final to = calm ? wrapAngle(libm.atan2(dx, dz) - _yaw) : 0.0;
    final up = calm && now != _Pose.flies
        ? libm.atan2(v.y + 1.2 - o.feet.shown - 0.45, math.max(d, 0.8))
        : 0.0;
    final share = easeShare(dt, 0.07);
    _headYaw += (clampDouble(to, -0.75, 0.75) - _headYaw) * share;
    final tilt = clampDouble(-up - _pitch, -0.45, 0.3);
    _headPitch += (tilt - _headPitch) * share;
    final late = easeShare(dt, 0.1);
    _tailYaw += (clampDouble(-_spin * 0.07, -0.4, 0.4) - _tailYaw) * late;
    final sinks = now == _Pose.crouches ? 0.2 : -_rises * 0.12;
    _tailPitch += (clampDouble(sinks, -0.35, 0.35) - _tailPitch) * late;
  }

  @override
  void struck(double dx, double dz, double part) {
    final sn = libm.sin(_yaw), cs = libm.cos(_yaw);
    final ahead = dx * sn + dz * cs, aside = dx * cs - dz * sn;
    // The side from which the hit comes goes up.
    _pitches += ahead * 7 * part;
    _rolls -= aside * 7 * part;
    _rises -= 1.6 * part;
  }

  @override
  void pose() {
    final legs = _legs, layer = _layer, o = _foe;
    if (legs == null || layer == null) return;
    // Over its nose backwards, and up again over its side.
    final e = _over * _over * (3 - 2 * _over);
    _root
      ..set(libm.sin(_pitch / 2), 0, 0, libm.cos(_pitch / 2))
      ..setProduct(
        _root,
        _by..set(0, 0, libm.sin(_roll / 2), libm.cos(_roll / 2)),
      );
    _hop = 0;
    if (_over > 0) {
      final half = math.pi * e / 2;
      if (_rights) {
        // From the back over one side, after which it looks the other way.
        _by.set(1, 0, 0, 0);
        _root.setProduct(_root, _by);
        _by.set(0, 0, libm.cos(half), libm.sin(half));
        _hop = 0.2 * libm.sin(math.pi * e);
      } else {
        _by.set(-libm.sin(half), 0, 0, libm.cos(half));
        _hop = 0.4 * libm.sin(math.pi * e);
      }
      _root.setProduct(_root, _by);
    }
    legs.solve(
      layer.rotations,
      o.x + offX,
      o.feet.shown + o.push.height + offY,
      o.z + offZ,
      o.feet.ground,
      _yaw,
      _size,
      _root,
      _headYaw,
      _headPitch,
      _tailYaw,
      _tailPitch,
    );
  }

  // alloc-cold: a snapshot
  @override
  void snapWrite(SnapWriter w) {
    w
      ..ref(_layer)
      ..boolean(_known)
      ..boolean(_rights)
      ..uint(_was.index)
      ..doubles([_yaw, _faces, _rise, _shift, _pitch, _roll, _over, _time])
      ..doubles([_rises, _shifts, _pitches, _rolls, _vx, _vz, _spin, _hop])
      ..doubles([_wasX, _wasY, _wasZ])
      ..doubles([_headYaw, _headPitch, _tailYaw, _tailPitch])
      ..doubles(_legs?.state ?? _state);
  }

  @override
  void snapRead(SnapReader r) {
    _layer = r.ref<JointPose?>();
    _known = r.boolean();
    _rights = r.boolean();
    _was = _Pose.values[r.uint()];
    final a = r.doubles(), b = r.doubles(), c = r.doubles(), d = r.doubles();
    _yaw = a[0];
    _faces = a[1];
    _rise = a[2];
    _shift = a[3];
    _pitch = a[4];
    _roll = a[5];
    _over = a[6];
    _time = a[7];
    _rises = b[0];
    _shifts = b[1];
    _pitches = b[2];
    _rolls = b[3];
    _vx = b[4];
    _vz = b[5];
    _spin = b[6];
    _hop = b[7];
    _wasX = c[0];
    _wasY = c[1];
    _wasZ = c[2];
    _headYaw = d[0];
    _headPitch = d[1];
    _tailYaw = d[2];
    _tailPitch = d[3];
    _state = r.doubles();
  }

  /// The state of the legs from a snapshot, until the skeleton is there.
  List<double> _state = const [];
}
