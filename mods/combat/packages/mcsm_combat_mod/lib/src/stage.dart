// The scene of a fight while it runs. The clock of the game waits until enough
// enemies are dead, and those who have no part in the fight are away.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'place.dart';
import 'shown.dart';

final _blur = symbolOfLua('Depth Of Field Enabled');

/// A property of the camera's agent, 1 while a free fight runs. The look of the
/// scene can ask for it.
final _free = symbolOfLua('Free Combat');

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
  Controller? _chore, _clock;

  /// The agents that are away, and whether the game shows each of them.
  final _away = <GameAgent>[], _shown = <bool>[];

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
    if (_empty > _alone) dead = goal;
  }

  // alloc-cold: once per fight
  /// Shows the scene for the camera [view], without the agents [own] of the
  /// fight in the chore of the place.
  void begin(GameSession s, GameAgent view, List<String> own) {
    final k = values.stage;
    if (k.chore.isNotEmpty) {
      const nobody = '__skip';
      _chore =
          s.playChore(
              k.chore,
              priority: 9800,
              remap: {for (final n in own) n: nobody},
            )
            ?..timeScale = 0
            ..time = k.at;
    }
    final set = s.runtime.agentTransientSet(view.name, entry: view.data)
      ..setLocal(_free, 'float', 1.0);
    if (sharp) set.setLocal(_blur, 'bool', false);
    for (final a in view.scene.agents) {
      if (!values.hides.any(a.nameLower.startsWith)) continue;
      if (own.contains(a.name)) continue;
      _away.add(a);
      _shown.add(false);
    }
    _hide(s);
  }

  void _hide(GameSession s) {
    for (var i = 0; i < _away.length; i++) {
      final a = _away[i];
      if (!a.alive || !isShown(s, a)) continue;
      _shown[i] = true;
      show(s, a, false);
    }
  }

  /// Goes on by [dt] seconds. The clock of the game stands shortly before its
  /// end until the goal is reached. True in the frame in which the next scene
  /// may begin.
  bool update(GameSession s, double dt) {
    _hide(s);
    if (goal <= 0) return false;
    if (inNeed == 0) _freed += dt;
    if (_over < 0 && _isReached) _over = 0;
    final was = _over;
    if (_over >= 0) _over += dt;
    final k = values.goal.holds;
    if (k.isNotEmpty) _time(s, k);
    return was <= _rest && _over > _rest;
  }

  void _time(GameSession s, String chore) {
    final c = _clock ??= _find(s, chore);
    if (c == null) return;
    if (_over > _rest) {
      if (c.time < c.length) c.time = c.length;
      c.timeScale = 1;
    } else if (c.time > c.length - 0.2) {
      c.timeScale = 0;
    }
  }

  // alloc-cold: some frames of a fight
  Controller? _find(GameSession s, String chore) {
    for (final i in s.runtime.engine.playing) {
      final name = s.choreOf[i.controller]?.toLowerCase() ?? '';
      if (name.startsWith(chore) && !i.controller.finished) return i.controller;
    }
    return null;
  }

  // alloc-cold: once per fight
  void end(GameSession s, GameAgent view) {
    _chore?.kill();
    _clock?.timeScale = 1;
    _chore = _clock = null;
    final own = s.runtime.agentTransientSet(view.name, entry: view.data)
      ..remove(_free);
    if (sharp) own.remove(_blur);
    for (var i = 0; i < _away.length; i++) {
      if (_shown[i]) show(s, _away[i], true);
    }
    _away.clear();
    _shown.clear();
  }

  void snapWrite(SnapWriter w) => w
    ..ref(_chore)
    ..ref(_clock)
    ..uint(dead)
    ..f64(_over)
    ..f64(_empty)
    ..f64(_freed)
    ..int_(inNeed)
    ..list(_away, w.ref)
    ..list(_shown, w.boolean);

  void snapRead(SnapReader r) {
    _chore = r.ref<Controller?>();
    _clock = r.ref<Controller?>();
    dead = r.uint();
    _over = r.f64();
    _empty = r.f64();
    _freed = r.f64();
    inNeed = r.int_();
    r.listInto(_away, r.ref<GameAgent>);
    r.listInto(_shown, r.boolean);
  }
}
