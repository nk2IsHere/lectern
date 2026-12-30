// The player's body in a fight. It puts the steps of the [Gait] on the
// character as clips of the legs and of the trunk, with the turn between them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart';
import 'values_fight.dart';

/// The bone groups of the steps and of the trunk with the arms and the head.
const legGroups = {'AG_Root': 1.0, 'AG_BodyLower': 1.0};
const trunkGroups = {'AG_BodyUpper': 1.0};
const _bodyGroups = {...legGroups, ...trunkGroups};

// alloc-cold: once per layer and fight
/// Takes the layer of [c] off over [seconds]. The fight has moved its time, which
/// the session goes on with among the clips that it [runs].
void letGo(Controller c, double seconds, List<Controller> runs) {
  if (seconds <= 0 || c.ownContribution <= 0) return c.kill();
  c
    ..manualTime = false
    ..looping = true
    ..fadeOut(seconds);
  runs.add(c);
}

/// The clips of a [Gait] on an agent. They count above the game's own walk and
/// below its chores.
final class BodyLayers {
  BodyLayers(
    this.gait, {
    this.swings = const [],
    this.stances = const [],
    this.jumps = false,
    this.covers = const [],
  }) {
    for (final c in gait.values.clips) {
      if (c.arms.isEmpty || _armNames.contains(c.arms)) continue;
      _armNames.add(c.arms);
    }
  }

  final Gait gait;
  final _armNames = <String>[];

  /// The swings that the body can make, whose clips the legs play while they
  /// stand, and its other stands. A later one covers the ones before it.
  final List<SwingClip> swings;
  final List<Stance> stances;

  /// Whether its legs show jumps, and how far they are drawn up and bent.
  final bool jumps;
  double tuck = 0, bend = 0;

  /// The clips that can cover the pose for a moment, that of the legs alone or
  /// of the whole body, whose trunk keeps to the look.
  final List<BodyCover> covers;
  final _covers = <Controller>[];

  /// The hips in the clips of [_covers].
  final _coverHips = <HipTurn>[];

  /// The clip that covers the pose now, its share of it, its time and the lean
  /// of the trunk ahead.
  int _cover = 0;
  double _covered = 0, _coverTime = 0, _lean = 0;

  /// The turn of the agent away from [yaw] while a clip covers the pose.
  double turned = 0;

  /// The way of the hips in that clip, to the left and ahead of the agent. The
  /// agent goes back by it, so that the body itself goes evenly.
  double get slideX =>
      _covered == 0 ? 0 : _coverHips[_cover].x(_coverTime) * _covered;
  double get slideZ =>
      _covered == 0 ? 0 : _coverHips[_cover].z(_coverTime) * _covered;

  /// The controllers of the clips of the legs in the order of the gait, those
  /// of the arms, and the turns of the trunk and of the neck.
  final _legs = <Controller>[], _arms = <Controller>[];
  JointTurn? _twist, _neck, _level, _arm, _tuck, _bend, _sway;

  /// The joints of the legs. The game's tools gave no name to the first two of
  /// a side.
  static const _thighL = 'f959eaf2bc1412eb', _kneeL = 'a86a43e612efc4ab';
  static const _thighR = 'c1d0fb156de6cf43', _kneeR = '90e35201c31d1903';
  static const _ankleL = '344b04ea5cadacbf', _ankleR = '0cc2150d8d5f7117';

  /// The clips of the swings on the legs.
  final _swingLegs = <Controller>[];

  /// The turn of the hips in the clips of the steps, in the stand and in the
  /// swings.
  final _stepHips = <double>[], _swingHips = <HipTurn>[];
  double _standHips = 0;

  /// The swing that plays, its share of the pose and its time.
  int _swing = -1;
  double _swingShare = 0, _swingTime = 0;

  /// The turn of the chest against the look in this frame.
  double chest = 0;

  /// How far the trunk leans over the hips, and the way in the world to which it
  /// does, as after a blast.
  double sway = 0, swayTo = 0;

  /// A turn of the chest to the left beside that of the clips, as with a raised
  /// shield.
  double open = 0;

  /// The turn of the hips that the clips of the legs have in this frame.
  double _clipHips = 0;

  /// The way in which the agent stands, so that its hips have the way of the
  /// gait. The clips of a body with a side ahead turn the hips themselves.
  double get yaw =>
      gait.lead == 0 ? gait.hips : wrapAngle(gait.hips - _clipHips);

  /// The turn by which the head looks ahead from a turned stand.
  double _headTurn = 0;

  /// The turn of the chest down with the look, positive for a look down.
  double pitch = 0;
  JointTurn? _nod;

  /// The priorities, above the walk animator's clip at -549.
  static const _legsAt = -560, _stancesAt = -544, _swingsAt = -534;
  static const _armsAt = -528, _stanceArmsAt = -510;
  static const _turnsAt = -500, _levelAt = -499, _swayAt = -498;

  /// That of the clips over all, above the chores of a swing and of a hit.
  static const _coversAt = 9860;

  /// That of the clips over the legs alone.
  static const _coverLegsAt = -520;

  bool get isOn => _twist != null;

  // alloc-cold: once per fight
  /// Puts the clips on [agent] of [scene]. Returns the names of the clips that
  /// the game lacks. The session goes on with the clips that it [runs].
  List<String> start(
    ChoreEngine engine,
    String agent,
    String scene,
    List<Controller> runs,
  ) {
    _runs = runs;
    final missing = <String>[];
    Controller add(String clip, int priority, Map<String, double> groups) {
      final file = '$clip.anm', found = engine.clipFor(agent, file);
      if (found == null && clip.isNotEmpty) missing.add(clip);
      final c = Controller(
        length: found?.length ?? 1,
        priority: priority,
        manualTime: true,
      );
      c
        ..ownContribution = 0
        ..play();
      engine.addLayer(BodyClip(agent, file, c, groups, scene: scene));
      return c;
    }

    final clips = gait.values.clips;
    for (final (i, c) in clips.indexed) {
      _legs.add(add(c.clip, _legsAt + i, legGroups));
    }
    for (final (i, name) in _armNames.indexed) {
      _arms.add(add(name, _armsAt + i, trunkGroups));
    }
    for (final (i, s) in swings.indexed) {
      _swingLegs.add(add(s.clip, _swingsAt + i, legGroups));
    }
    for (final (i, s) in stances.indexed) {
      s
        .._legs = add(s.clip, _stancesAt + i, legGroups)
        .._trunk = add(s.clip, _stanceArmsAt + i, trunkGroups);
    }
    for (final (i, c) in covers.indexed) {
      _covers.add(
        c.legs
            ? add(c.clip, _coverLegsAt + i, legGroups)
            : add(c.clip, _coversAt + i, _bodyGroups),
      );
    }
    _measure(engine, agent);
    JointTurn turn(
      List<String> joints,
      List<double> shares, [
      int priority = _turnsAt,
    ]) {
      final t = JointTurn(
        agent,
        Controller(length: 1, priority: priority, manualTime: true)..play(),
        joints: joints,
        shares: shares,
        scene: scene,
      );
      engine.addLayer(t);
      return t;
    }

    // The trunk leans in its own way, thus it turns below its bends.
    _twist = turn(
      const ['spine0', 'spine1', 'spine2'],
      const [0.45, 0.35, 0.2],
    );
    _neck = turn(const ['neck', 'neck2', 'head'], const [0.4, 0.3, 0.3]);
    _level = turn(const ['spine0'], const [1], _levelAt);
    _arm = turn(const ['shoulder_R'], const [1]);
    if (jumps) {
      // Thighs forward and knees back, one leg more than the other in the air.
      _tuck = turn(
        const [_thighL, _kneeL, _thighR, _kneeR],
        const [-0.85, 1.15, -0.4, 0.95],
      );
      _bend = turn(
        const [_thighL, _kneeL, _ankleL, _thighR, _kneeR, _ankleR],
        const [-1, 2, -1, -1, 2, -1],
        _levelAt,
      );
      for (final t in [_tuck!, _bend!]) {
        t
          ..axisX = 1
          ..axisY = 0;
      }
      _nod = turn(const ['spine3', 'spine4'], const [0.5, 0.5], _levelAt);
      _sway = turn(const ['spine0', 'spine1'], const [0.6, 0.4], _swayAt);
    }
    return missing;
  }

  // alloc-cold: once per fight and restore
  /// Reads how the hips turn in the clips.
  void _measure(ChoreEngine engine, String agent) {
    HipTurn of(String clip) => HipTurn(engine, agent, clip);
    _stepHips
      ..clear()
      ..addAll([for (final c in gait.values.clips) of(c.clip).at(0)]);
    _swingHips
      ..clear()
      ..addAll([for (final s in swings) of(s.clip)]);
    _coverHips
      ..clear()
      ..addAll([for (final c in covers) of(c.clip)]);
    final stand = gait.values.standClip;
    _standHips = stand.isEmpty ? 0 : of(stand).at(0);
    gait.lead = gait.values.sideAhead ? _standHips : 0;
    for (final s in stances) {
      s._hips = of(s.clip).at(0);
    }
  }

  /// Reads the clips again after a restore.
  void restored(ChoreEngine engine, String agent, List<Controller> runs) {
    _runs = runs;
    _measure(engine, agent);
  }

  List<Controller> _runs = [];

  /// The body swings by [clip] at [time] with the share [part] of the pose, or
  /// it does not with null. The trunk turns as the hips of the clip do, as far
  /// as the legs do not play it.
  void swing(SwingClip? clip, double time, double part) {
    _swing = clip == null ? -1 : swings.indexOf(clip);
    if (_swing < 0) return;
    _swingTime = time;
    _swingShare = part * clip!.shareAt(time, _swingHips[_swing].length);
  }

  /// Lets the clip [i] of [covers] cover the pose at the time [time] with the
  /// share [part]. The trunk leans ahead by [lean] more.
  void cover(int i, double time, double part, double lean) {
    if (i >= _covers.length) return;
    if (i != _cover) _covers[_cover].ownContribution = 0;
    _cover = i;
    _covered = part;
    _coverTime = time;
    _lean = lean * part;
    _covers[i]
      ..time = time
      ..ownContribution = part;
  }

  /// The length of the clip [i] of [covers].
  double coverLength(int i) => i < _covers.length ? _covers[i].length : 1;

  // alloc-cold: once per fight
  /// Takes the clips off. They fade out over [seconds].
  void stop([double seconds = 0]) {
    for (final c in [
      ..._legs,
      ..._arms,
      ..._swingLegs,
      ..._covers,
      for (final s in stances) ...[?s._legs, ?s._trunk],
      for (final t in [_twist, _neck, _level, _arm, _tuck, _bend, _nod, _sway])
        ?t?.controller,
    ]) {
      letGo(c, seconds, _runs);
    }
    _legs.clear();
    _arms.clear();
    _swingLegs.clear();
    _covers.clear();
    for (final s in stances) {
      s._legs = s._trunk = null;
    }
    _twist = _neck = _level = _arm = _tuck = _bend = _nod = _sway = null;
  }

  final _sums = Float64List(16);

  /// Gives the clips the times and weights of the gait.
  void apply() {
    final g = gait, clips = g.values.clips;
    _stack(_legs, g.weights, g.moving);
    // alloc: a constant, which has its box once
    _sums.fillRange(0, _sums.length, 0);
    for (var i = 0; i < clips.length; i++) {
      _legs[i].time = g.times[i];
      final a = _armNames.indexOf(clips[i].arms);
      if (a < 0) continue;
      _sums[a] += g.weights[i];
      // The arms go with the legs of their own clip.
      if (clips[i].clip == clips[i].arms) _arms[a].time = g.times[i];
    }
    _stack(_arms, _sums, g.moving);
    final t = g.twist, s = _covered, c = s > 0 ? covers[_cover] : null;
    // A clip of the whole body has its own bends, and its trunk faces ahead.
    final own = c == null || c.legs ? 1.0 : 1 - s;
    var all = (t + _turns() - turned) * own;
    if (c != null && !c.legs) {
      all -= wrapAngle(yaw + turned - g.trunk) * s;
    }
    _twist!.angle = clampDouble(all, -_mostTurn, _mostTurn);
    _neck!.angle = (g.neck + _headTurn) * own;
    // Around the way of the trunk, seen from the hips.
    _level!
      ..axisX = -libm.sin(t)
      ..axisY = 0
      ..axisZ = -libm.cos(t)
      ..angle = g.level * own;
    _arm!.angle = math.min(0.0, g.neck) * g.values.arm * own;
    if (_sway case final o?) {
      final to = swayTo - yaw - turned - _clipHips;
      o
        ..axisX = libm.cos(to)
        ..axisY = 0
        ..axisZ = -libm.sin(to)
        ..angle = sway * (1 - s);
    }
    _tuck?.angle = tuck * (1 - s);
    _bend?.angle = bend * _mostBend * (1 - s);
  }

  /// The turn of the thighs in the deepest bend.
  static const _mostBend = 0.6;

  /// The way by which the bent legs bring the hips down.
  double get sinks => _legLength * (1 - libm.cos(bend * _mostBend));
  static const _legLength = 0.63;

  /// The most that the trunk turns against the legs.
  static const _mostTurn = 1.45;

  /// Lets the legs play the stances and the swing as far as they stand. Returns
  /// the rest of their turn for the trunk.
  double _turns() {
    final g = gait, stands = 1 - g.moving;
    var steps = 0.0;
    for (var i = 0; i < _stepHips.length; i++) {
      steps += _stepHips[i] * g.weights[i];
    }
    _headTurn = 0;
    // The hips as the legs turn them, and the chest as the clips have it.
    _clipHips = _standHips + (steps - _standHips) * g.moving;
    var hips = _clipHips, want = hips;
    for (var i = 0; i < stances.length; i++) {
      final s = stances[i], w = s.share;
      s._legs!
        ..ownContribution = w * stands
        ..time = s.time % s._legs!.length;
      s._trunk!
        ..ownContribution = w
        ..time = s.time % s._trunk!.length;
      hips += (s._hips - hips) * w * stands;
      want += (s._hips + s.turn - want) * w;
      _headTurn -= s.turn * w;
    }
    for (var i = 0; i < _swingLegs.length; i++) {
      if (i != _swing) _swingLegs[i].ownContribution = 0;
    }
    if (_swing >= 0) {
      final to = _swingHips[_swing].at(_swingTime);
      _swingLegs[_swing]
        ..ownContribution = _swingShare * stands
        ..time = _swingTime;
      hips += (to - hips) * _swingShare * stands;
      want += (to - want) * _swingShare;
    }
    if (_covered > 0 && covers[_cover].legs) {
      hips += (_coverHips[_cover].at(_coverTime) - hips) * _covered;
    }
    want += open;
    _headTurn -= open;
    chest = want - g.neck;
    _nod
      ?..axisX = libm.cos(chest)
      ..axisY = 0
      ..axisZ = libm.sin(chest)
      ..angle = pitch * (1 - _covered) + _lean;
    return want - hips;
  }

  /// Gives each controller the weight with which it covers those below it, so
  /// that every clip counts with its share of [weights] times [all] over the
  /// stand.
  static void _stack(List<Controller> to, Float64List weights, double all) {
    var left = 1.0;
    for (var i = to.length - 1; i >= 0; i--) {
      final w = weights[i] * all;
      final share = left > 1e-6 ? math.min(1.0, w / left) : 0.0;
      to[i].ownContribution = share;
      left -= w;
    }
  }

  void snapWrite(SnapWriter w) => w
    ..list(_legs, w.ref)
    ..list(_arms, w.ref)
    ..list(_swingLegs, w.ref)
    ..list(_covers, w.ref)
    ..list(stances, (s) {
      w
        ..ref(s._legs)
        ..ref(s._trunk)
        ..f64(s.share);
    })
    ..f64(pitch)
    ..int_(_cover)
    ..doubles([_covered, _coverTime, _lean, turned])
    ..ref(_twist)
    ..ref(_neck)
    ..ref(_level)
    ..ref(_arm)
    ..ref(_tuck)
    ..ref(_bend)
    ..ref(_nod)
    ..ref(_sway);

  void snapRead(SnapReader r) {
    r.listInto(_legs, r.ref<Controller>);
    r.listInto(_arms, r.ref<Controller>);
    r.listInto(_swingLegs, r.ref<Controller>);
    r.listInto(_covers, r.ref<Controller>);
    for (var i = 0, n = r.uint(); i < n; i++) {
      stances[i]
        .._legs = r.ref<Controller?>()
        .._trunk = r.ref<Controller?>()
        ..share = r.f64();
    }
    pitch = r.f64();
    _cover = r.int_();
    final c = r.doubles();
    _covered = c[0];
    _coverTime = c[1];
    _lean = c[2];
    turned = c[3];
    _twist = r.ref<JointTurn?>();
    _neck = r.ref<JointTurn?>();
    _level = r.ref<JointTurn?>();
    _arm = r.ref<JointTurn?>();
    _tuck = r.ref<JointTurn?>();
    _bend = r.ref<JointTurn?>();
    _nod = r.ref<JointTurn?>();
    _sway = r.ref<JointTurn?>();
  }
}

/// Another stand of the body, such as that of a tired one. While the legs step
/// the trunk alone has it.
final class Stance {
  Stance(this.clip, {this.turn = 0});
  final String clip;

  /// The turn of the chest beside that of the clip.
  final double turn;
  Controller? _legs, _trunk;
  double _hips = 0;

  /// Its share of the pose, 0 to 1, and the time in its clip.
  double share = 0, time = 0;
}

/// A clip that covers the pose of a body.
typedef BodyCover = ({String clip, bool legs});

/// The turn of the hips in a clip around the height and their way over the
/// ground, over its time.
final class HipTurn {
  // alloc-cold: once per clip and fight
  HipTurn(ChoreEngine engine, String agent, String clip) {
    final c = engine.clipFor(agent, '$clip.anm');
    if (c == null || c.joints.isEmpty) return;
    length = c.length;
    final hips = c.joints.first;
    for (var i = 0; i <= _parts; i++) {
      final now = c.sample(hips, length * i / _parts);
      if (now == null) return;
      final q = now.rotation, p = now.translation;
      _xs[i] = p.x;
      _zs[i] = p.z;
      final yaw = libm.atan2(
        2 * (q.x * q.z + q.w * q.y),
        1 - 2 * (q.x * q.x + q.y * q.y),
      );
      _yaws[i] = i == 0 ? yaw : _yaws[i - 1] + wrapAngle(yaw - _yaws[i - 1]);
    }
  }
  static const _parts = 48;
  final _yaws = Float64List(_parts + 1);
  final _xs = Float64List(_parts + 1), _zs = Float64List(_parts + 1);
  double length = 1;

  double at(double time) => _of(_yaws, time);

  /// The way of the hips to the left and ahead since the start of the clip.
  double x(double time) => _of(_xs, time) - _xs[0];
  double z(double time) => _of(_zs, time) - _zs[0];

  double _of(Float64List all, double time) {
    final t = clampDouble(time / length, 0, 1) * _parts;
    final i = math.min(_parts - 1, t.floor());
    return all[i] + (all[i + 1] - all[i]) * (t - i);
  }
}
