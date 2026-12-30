// The scene of a fight while it runs. The clock of the game waits until enough
// enemies are dead.
import 'package:lectern_mod/game.dart' show Agent, Chore, Game, Property;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'place.dart';

const _blur = Property('Depth Of Field Enabled');

/// A property of the camera's agent, 1 while a free fight runs. The look of the
/// scene can ask for it.
const _free = Property('Free Combat');

/// The scene of a fight in the place of [values].
final class Stage {
  Stage(this.values, this.goal, {this.sharp = false});
  final PlaceValues values;

  /// The enemies that have to die, or 0 where the game counts them.
  final int goal;

  /// Whether the camera of the game goes without its blur, which is made for a
  /// shot from far away.
  final bool sharp;

  /// The chore of the place, and the one that is the clock of the game.
  Chore? _chore, _clock;

  /// The enemies that died so far.
  int dead = 0;

  /// The friends who still need help, or -1 in a fight without friends, and the
  /// seconds since all of them are free.
  int inNeed = -1;
  double _freed = 0;
  double get freedFor => _freed;

  bool get _isReached =>
      inNeed < 0 ? dead >= goal : inNeed == 0 && _freed >= values.goal.after;

  /// The seconds since the last of them that the goal asks for died, or -1.
  double _over = -1;
  bool get isOver => _over >= 0;

  /// The part of the goal that is left, 1 to 0, and 0 without a goal.
  double get left {
    return goal <= 0 || dead >= goal ? 0 : 1 - dead / goal;
  }

  /// The seconds between the last death and the next scene, and those without
  /// any enemy after which the fight is over in any case.
  static const _rest = 1.2, _alone = 4.0;
  double _empty = 0;

  /// Goes on by [dt] seconds of the fight, in which somebody lives or has still
  /// to come with [some]. A scene can take an enemy away, and the goal would then
  /// be out of reach.
  void counts(double dt, {required bool some}) {
    _empty = some || goal <= 0 ? 0 : _empty + dt;
    if (_empty > _alone && dead < goal) dead = goal;
  }

  // alloc-cold: once per fight
  /// Shows the scene for the camera [view], without the agents [own] of the
  /// fight in the chore of the place.
  void begin(Game game, Agent view, List<String> own) {
    final k = values.stage;
    if (k.chore.isNotEmpty) {
      const nobody = '__skip';
      _chore =
          game.play(
              k.chore,
              priority: 9800,
              roles: {for (final n in own) n: nobody},
            )
            ?..speed = 0
            ..time = k.at;
    }
    view.setNumber(_free, 1);
    if (sharp) view.setFlag(_blur, false);
  }

  /// Goes on by [dt] seconds. The clock of the game stands shortly before its
  /// end until the goal is reached. True in the frame in which the next scene
  /// may begin.
  bool update(Game game, double dt) {
    if (goal <= 0) return false;
    if (inNeed == 0) _freed += dt;
    if (_over < 0 && _isReached) _over = 0;
    final was = _over;
    if (_over >= 0) _over += dt;
    final k = values.goal.holds;
    if (k.isNotEmpty) _time(game, k);
    return was <= _rest && _over > _rest;
  }

  void _time(Game game, String chore) {
    final c = _clock ??= game.playing(chore);
    if (c == null) return;
    if (_over > _rest) {
      if (c.time < c.length) c.time = c.length;
      c.speed = 1;
    } else if (c.time > c.length - 0.2) {
      c.speed = 0;
    }
  }

  // alloc-cold: once per fight
  void end(Agent view) {
    _chore?.end();
    _clock?.speed = 1;
    _chore = _clock = null;
    view.clear(_free);
    if (sharp) view.clear(_blur);
  }

  void snapWrite(SnapWriter w) => w
    ..ref(_chore)
    ..ref(_clock)
    ..uint(dead)
    ..f64(_over)
    ..f64(_empty)
    ..f64(_freed)
    ..int_(inNeed);

  void snapRead(SnapReader r) {
    _chore = r.ref<Chore?>();
    _clock = r.ref<Chore?>();
    dead = r.uint();
    _over = r.f64();
    _empty = r.f64();
    _freed = r.f64();
    inNeed = r.int_();
  }
}
