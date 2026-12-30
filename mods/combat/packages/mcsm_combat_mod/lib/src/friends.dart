// The friends of a fight together: who of the crowd fights them, how many of the
// dead are theirs, and who of them speaks.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'friend.dart';
import 'friend_values.dart';
import 'gait.dart' show rootOf;
import 'show.dart';

/// The friends of [fight].
final class Friends {
  Friends(this.fight, this.values, int seed) {
    if (!values.on) return;
    for (final (i, v) in values.all.indexed) {
      final way = v.way, only = v.fights;
      if (only.isNotEmpty && !only.contains(fight.name)) continue;
      if (way != null) all.add(Friend(fight, this, v, way, seed + 31 * i));
    }
    fight.enemies.targets.addAll(all);
  }

  /// Their showy acts.
  late final shows = Shows(this);
  final Fight fight;
  final FriendsValues values;
  final all = <Friend>[];

  /// The enemies that died by them.
  int kills = 0;

  /// The seconds since the last line, and the lines that were said.
  double _quiet = 9;
  final _said = <int>{};

  /// The seconds until somebody of the crowd turns to another one.
  double _next = 1;

  /// Whether one of them may do harm, so that the most of the dead are the
  /// player's.
  bool get mayKill => kills + 1 <= values.share * (fight.stage.dead + 1);

  /// Whether a hit with the [harm] in whole swings may take [o]. One that dies of
  /// it is one of theirs.
  bool takes(Foe o, double harm) {
    if (o.health > harm) return true;
    if (!mayKill) return false;
    kills++;
    return true;
  }

  /// Whether somebody needed help at the beginning.
  late final bool _begins = all.any((f) => f.size > 0);

  /// The seconds of the fight, and whether it takes so long that those in need
  /// help themselves.
  double _time = 0;
  bool get isLong => values.helpsFrom > 0 && _time >= values.helpsFrom;

  /// The enemies who live.
  int alive = 0;

  /// How many still need help.
  int get inNeed {
    var n = 0;
    for (var i = 0; i < all.length; i++) {
      if (all[i].state == FriendState.needs) n++;
    }
    return n;
  }

  /// Whether another one than [who] fights [o].
  bool isTaken(Friend who, Foe o) {
    for (var i = 0; i < all.length; i++) {
      if (!identical(all[i], who) && identical(all[i].goal, o)) return true;
    }
    return false;
  }

  /// How near the place [px], [pz] is to another one than [who].
  double crowds(Friend who, double px, double pz) {
    var bad = 0.0;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (identical(o, who) || o.agent == null) continue;
      final dx = o.x - px, dz = o.z - pz;
      bad += 2 * math.max<double>(0.0, 2 - rootOf(dx * dx + dz * dz));
    }
    return bad;
  }

  // alloc-cold: once per fight
  void begin(GameSession s) {
    for (final f in all) {
      f.begin(s);
    }
  }

  // alloc-cold: once per fight
  void end(GameSession s) {
    shows.end(s);
    for (final f in all) {
      f.end(s);
    }
  }

  // alloc-cold: once per restore
  void restored(GameSession s) {
    for (final f in all) {
      f.restored(s);
    }
  }

  /// The lines that they can say, and how many of them were read since the
  /// beginning or the restore of the fight.
  late final _lines = [
    for (final f in all)
      for (final ids in f.values.lines.values)
        for (final id in ids) (f, id),
  ];
  int _read = 0;

  /// Whether each line is there before somebody says it.
  bool get isRead => _read >= _lines.length;

  // alloc-cold: once per line
  /// Reads the next line ahead, its chore and the movements of its mouth. One comes
  /// in a step, thus all are there before the first call for help.
  void _reads(GameSession s) {
    final (f, id) = _lines[_read++];
    s.slice.chore(_choreOf(id));
    final a = f.agent, line = s.slice.lineById(id);
    if (a == null || line == null) return;
    s.runtime.engine.clipFor(a.name, '${line.clip}.anm');
  }

  static String _choreOf(int id) => 'say_$id.chore';

  /// Goes on by [dt] seconds, after the enemies.
  void update(GameSession s, double dt) {
    if (all.isEmpty) return;
    if (!isRead) _reads(s);
    _quiet += dt;
    _time += dt;
    // An enemy that the player hits turns to the player.
    final hit = fight.attack.lastHit;
    if (hit != null && hit.target != null && fight.attack.sinceHit < 0.1) {
      fight.enemies.turnTo(hit, null);
    }
    _next -= dt;
    if (_next <= 0) {
      _next = 0.6;
      _draw();
    }
    if (_quiet >= values.quiet) _warn(s);
    _push(s);
    fight.stage.inNeed = _begins ? inNeed : -1;
    if (_begins && !fight.did.contains('friends')) _seen();
    for (var i = 0; i < all.length; i++) {
      all[i].update(s, dt);
    }
    shows.update(s, dt);
  }

  /// The player has found one of them, and the hint about them goes.
  void _seen() {
    for (var i = 0; i < all.length; i++) {
      final f = all[i], dx = f.x - fight.x, dz = f.z - fight.z;
      if (dx * dx + dz * dz < 36) fight.did.add('friends');
    }
  }

  /// Whether the last push of the crowd began.
  bool _pushed = false;

  /// Lets the crowd come for a last push when all of them are free.
  void _push(GameSession s) {
    final goal = fight.values.place.goal;
    if (_pushed || !_begins || goal.push.isEmpty) return;
    if (fight.stage.inNeed != 0 || fight.stage.freedFor < 3) return;
    _pushed = true;
    fight.enemies.rushes(goal.push);
    shows.pushes();
    for (var i = 0; i < all.length; i++) {
      say(s, all[i], 'push', now: true);
    }
  }

  /// Lets the nearest friend call out as an enemy whom the player does not see is
  /// about to strike.
  void _warn(GameSession s) {
    final foes = fight.foes;
    for (var i = 0; i < foes.length; i++) {
      final o = foes[i], left = o.landsIn;
      if (!o.alive || o.target != null || left < 0.25) continue;
      if (o.away > 4 || fight.enemies.director.sees(o)) continue;
      Friend? who;
      var best = 9.0;
      for (var n = 0; n < all.length; n++) {
        final f = all[n], dx = f.x - fight.x, dz = f.z - fight.z;
        final d = rootOf(dx * dx + dz * dz);
        if (f.state != FriendState.fights || d >= best) continue;
        best = d;
        who = f;
      }
      if (who != null) say(s, who, 'warns');
      return;
    }
  }

  /// Sends one more of the crowd to a friend who fights along, or one back.
  void _draw() {
    final foes = fight.foes;
    var theirs = 0;
    alive = 0;
    for (var i = 0; i < foes.length; i++) {
      if (!foes[i].alive) continue;
      alive++;
      if (foes[i].target != null) theirs++;
    }
    for (var n = 0; n < all.length; n++) {
      final f = all[n];
      if (f.state != FriendState.fights || f.agent == null) continue;
      var own = 0;
      Foe? next;
      var best = 9.0;
      for (var i = 0; i < foes.length; i++) {
        final o = foes[i];
        if (!o.alive || !o.attacks) continue;
        final dx = o.x - f.x, dz = o.z - f.z, d = rootOf(dx * dx + dz * dz);
        if (identical(o.target, f)) {
          own++;
          if (d > 11) fight.enemies.turnTo(o, null);
          continue;
        }
        // Not one before the player.
        if (o.target != null || o.turn || o.striking >= 0) continue;
        if (o.fromPlayer < 2.6 || d >= best) continue;
        best = d;
        next = o;
      }
      if (next == null || own >= values.each) continue;
      if (theirs + 1 > values.draws * alive) continue;
      theirs++;
      fight.enemies.turnTo(next, f);
    }
  }

  /// [f] fell, and its enemies turn to the player.
  void leaves(Friend f) {
    final foes = fight.foes;
    for (var i = 0; i < foes.length; i++) {
      if (identical(foes[i].target, f)) fight.enemies.turnTo(foes[i], null);
    }
  }

  // alloc-cold: some times in a fight
  /// [who] says one of its lines for [what], unless somebody spoke shortly before.
  /// A line for the moment comes [now], a second after the last one. No line comes
  /// twice in a fight.
  void say(GameSession s, Friend who, String what, {bool now = false}) {
    final a = who.agent;
    if (a == null || _quiet < (now ? 1 : values.quiet)) return;
    for (final id in who.values.lines[what] ?? const <int>[]) {
      if (!_said.add(id)) continue;
      final c = s.playChore(
        _choreOf(id),
        priority: 9000,
        remap: {'speaker': a.name},
      );
      if (c == null) continue;
      _quiet = -c.length;
      return;
    }
  }

  void snapWrite(SnapWriter w) {
    w
      ..int_(kills)
      ..int_(alive)
      ..boolean(_pushed)
      ..doubles([_quiet, _next, _time])
      ..list([..._said], w.int_);
    for (final f in all) {
      f.snapWrite(w);
    }
    shows.snapWrite(w);
  }

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    kills = r.int_();
    alive = r.int_();
    _pushed = r.boolean();
    final d = r.doubles();
    _quiet = d[0];
    _next = d[1];
    _time = d[2];
    final said = <int>[];
    r.listInto(said, r.int_);
    _said
      ..clear()
      ..addAll(said);
    for (final f in all) {
      f.snapRead(r);
    }
    shows.snapRead(r);
  }
}
