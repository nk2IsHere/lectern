// What a hit of the player does beside its harm: its sounds, a short stop and a
// push of the camera.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'attack.dart' show FoeHit;
import 'dice.dart';
import 'fight.dart';
import 'foe.dart';
import 'parry.dart' show ParryValues;
import 'values.dart';
import 'values_hold.dart' show ShieldValues;

/// Some sounds of which one plays by chance, with its volume.
final class SoundPick {
  SoundPick(ValueMap v) : any = v.texts('any'), volume = v.number('volume', 1) {
    v.check();
  }

  /// The events, by their whole names or by those in the folder of the values.
  final List<String> any;
  final double volume;

  // alloc-cold: once per session
  /// The picks at [key] of [v], all of which play at once.
  static List<SoundPick> list(ValueMap v, String key) => [
    for (final p in v.list(key)) SoundPick(p),
  ];
}

/// The values of the hits.
final class ImpactValues {
  ImpactValues(ValueMap v)
    : folder = v.text('folder'),
      swing = v.number('swing', 1),
      met = v.number('met', 1),
      hurt = v.number('hurt', 1),
      weak = v.number('weak', 0.6),
      apart = v.number('apart', 0.025),
      stop = v.number('stop', 0),
      stopHard = v.number('stop_hard', 0),
      push = v.number('push', 0),
      pushHard = v.number('push_hard', 0) {
    List<SoundPick> picks(String key) => SoundPick.list(v, key);
    swish = picks('swish');
    hit = picks('hit');
    critical = picks('critical');
    last = picks('last');
    final b = v.part('blade');
    blade = {for (final k in b.keys) k: SoundPick.list(b, k)};
    v.check();
  }

  /// The beginning of the names of the sounds that are no whole ones.
  final String folder;

  /// The volumes of the sounds in the chore of a swing, of the same after the
  /// blade met an enemy and of those in the chore of an enemy that is hit.
  final double swing, met, hurt;

  /// The volume of the hit of a weak swing, and the least seconds between the
  /// sounds of two hits.
  final double weak, apart;

  /// The seconds for which the swing and the enemy hold still, and the way of
  /// the camera to them. The others are those of a critical hit and of the last
  /// one of an enemy.
  final double stop, stopHard, push, pushHard;

  /// The sounds of a swing, those of each hit in place of the game's own and the
  /// additional ones of a critical hit and of the last one of an enemy.
  late final List<SoundPick> swish, hit, critical, last;

  /// The additional sounds of a hit by a word in the name of the sword.
  late final Map<String, List<SoundPick>> blade;
}

/// The hits of a fight as one sees and hears them.
final class Impact {
  Impact(this.fight, int seed) : _dice = Dice(seed ^ 0x5bd1e995);
  final Fight fight;
  final Dice _dice;
  ImpactValues get values => fight.values.impact;

  /// The seconds for which the swing still holds still.
  double held = 0;

  /// The seconds since the last push of the camera, and its way.
  double _since = 9, _way = 0;

  /// The sounds that come a moment later: the seconds until then, the events and
  /// the volumes.
  final _wait = <double>[], _volumes = <double>[];
  final _events = <String>[];

  /// The seconds until the next hit can sound.
  double _busy = 0;

  /// The hits that sounded in the swing so far.
  int _count = 0;
  static const _most = 3;

  /// The way of the camera along its view in this frame.
  double get push => _since < _in
      ? _way * _since / _in
      : _way * math.max<double>(0.0, 1 - (_since - _in) / _out);
  static const _in = 0.03, _out = 0.13;

  /// A swing begins with the share [part] of its loudness, as a sweep if it is
  /// [wide].
  void swings(double part, {bool wide = false}) {
    _count = 0;
    _play(values.swish, part, 0);
    if (wide) _play(fight.values.sword.sweep.sound, part, 0);
  }

  /// The game counted [hit], which was the [last] one of the enemy or not.
  // alloc-cold: once per hit
  void hit(GameSession s, FoeHit hit, {required bool last}) {
    final k = values, f = fight, hard = last || hit.critical;
    if (hit.arrow) {
      _play(hit.foe.values.struck, k.weak, 0);
      if (last) _play(k.last, 1, 0);
      return;
    }
    // One stop for the whole swing.
    if (_count == 0 || hit.critical) {
      held = hard ? k.stopHard : k.stop;
      _way = hard ? k.pushHard : k.push;
      _since = 0;
    }
    if (hit.weak) held = _way = 0;
    if (!last) hit.foe.held = held;
    f.attack.meets(s);
    if (++_count > _most) return;
    final part = hit.weak ? k.weak : 1.0, at = _busy;
    _busy += k.apart;
    _play(k.hit, part, at);
    final sword = f.attack.swordOf(s)?.name.toLowerCase() ?? '';
    for (final MapEntry(:key, :value) in k.blade.entries) {
      if (!sword.contains(key)) continue;
      _play(value, part, at);
      break;
    }
    _play(hit.foe.values.struck, part, at);
    if (hit.critical) _play(k.critical, 1, at);
    if (last) _play(k.last, 1, at);
  }

  // alloc-cold: once per block
  /// The shield [k] stopped the blow of [by] or an arrow.
  void block(Foe? by, ShieldValues k) {
    by?.held = k.hold;
    // The camera goes back a little with it.
    _way = -values.push;
    _since = 0;
    _play(k.sounds, by == null ? values.weak : 1, 0);
  }

  /// The way of the camera from a blast, and the seconds since it.
  double _awayX = 0, _awayZ = 0, _blown = 9;
  static const _awayIn = 0.05, _awayOut = 0.4;

  /// A blast at the side against [dx], [dz] pushes the camera over [way] along
  /// that direction. The push goes back at once.
  void away(double dx, double dz, double way) {
    _awayX = dx * way;
    _awayZ = dz * way;
    _blown = 0;
  }

  /// The share of the way from the blast in this frame.
  double get _gone {
    if (_blown < _awayIn) return _blown / _awayIn;
    final left = math.max(0.0, 1 - (_blown - _awayIn) / _awayOut);
    return left * left;
  }

  double get awayX => _awayX * _gone;
  double get awayZ => _awayZ * _gone;

  // alloc-cold: once per voice
  /// An enemy lets one hear [voices] with the loudness [part].
  void says(List<SoundPick> voices, double part) => _play(voices, part, 0);

  // alloc-cold: once per hit on an armour
  /// The blade bounced off the armour of [o] with the [sounds].
  void bounces(Foe o, List<SoundPick> sounds) {
    held = o.held = 0.05;
    _way = -values.push;
    _since = 0;
    _play(sounds, 1, 0);
  }

  // alloc-cold: once per parry
  /// The guard of the parry [k] met the blow of [by] or an arrow.
  void parry(Foe? by, ParryValues k) {
    held = k.stop;
    by?.held = k.stop;
    _way = values.pushHard;
    _since = 0;
    _play(k.sounds, 1, 0);
  }

  // alloc-cold: once per sound
  void plays(List<SoundPick> picks) => _play(picks, 1, 0);

  // alloc-cold: once per swing and hit
  void _play(List<SoundPick> picks, double part, double after) {
    for (final p in picks) {
      if (p.any.isEmpty) continue;
      final name = p.any[(_dice.roll() * p.any.length).floor()];
      final event = name.startsWith('event:') ? name : values.folder + name;
      if (after <= 0) {
        fight.tells.sound(event, p.volume * part);
        continue;
      }
      _wait.add(after);
      _events.add(event);
      _volumes.add(p.volume * part);
    }
  }

  void update(double dt) {
    held = math.max(0.0, held - dt);
    _since = math.min(9, _since + dt);
    _blown = math.min(9, _blown + dt);
    _busy = math.max(0.0, _busy - dt);
    for (var i = _wait.length - 1; i >= 0; i--) {
      if ((_wait[i] -= dt) > 1e-6) continue;
      fight.tells.sound(_events[i], _volumes[i]);
      _wait.removeAt(i);
      _events.removeAt(i);
      _volumes.removeAt(i);
    }
  }

  void snapWrite(SnapWriter w) {
    w
      ..doubles([held, _since, _way, _busy, _awayX, _awayZ, _blown])
      ..int_(_count)
      ..doubles(_wait)
      ..doubles(_volumes)
      ..strs(_events);
    _dice.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    final d = r.doubles();
    held = d[0];
    _since = d[1];
    _way = d[2];
    _busy = d[3];
    _awayX = d[4];
    _awayZ = d[5];
    _blown = d[6];
    _count = r.int_();
    _wait
      ..clear()
      ..addAll(r.doubles());
    _volumes
      ..clear()
      ..addAll(r.doubles());
    _events
      ..clear()
      ..addAll(r.strs());
    _dice.snapRead(r);
  }
}
