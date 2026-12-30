// The combat mod's state in a session, with the calls of its Lua.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent, Chore, ScriptCallback;
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'attack.dart';
import 'bomb.dart' show BombValues;
import 'bridge.dart';
import 'combat_part.dart';
import 'fight.dart';
import 'foe.dart';
import 'hud.dart';
import 'idles.dart';
import 'options.dart';
import 'place.dart';
import 'values.dart';
import 'waves.dart' show Waves;

/// The mod's id, the name of its folder.
const combatMod = 'combat';

final _health = symbolOfLua('Health - Current');

final class CombatState extends GameExtensionState implements FightTells {
  // alloc-cold: once per session
  CombatState(this.session, PlayerMod mod) {
    FightFile? read(String name) => switch (mod.ownFile(name)) {
      final f? => (name: name, text: f.readAsStringSync()),
      null => null,
    };
    final slice = session.slice.root;
    final names = SliceOverlays.of(slice).stackNames;
    final rules = [
      ?read('fights/rules.yml'),
      // Those of the season, in the season's own folder.
      for (final n in names) ?read('$n/fights/rules.yml'),
    ];
    for (final n in names) {
      final f = read('fights/$n.yml');
      if (f != null) places.addAll(FightValues.read(rules, f, _notes));
    }
    session.combat = this;
    running.add(this);
  }

  late CombatPart part;

  /// Lectern's side of [part].
  late final _host = GameProgramState(
    session,
    GameProgram(
      combatMod,
      version: 1,
      join: directGame(() => part = CombatPart(this)),
    ),
  );

  /// Carries out the orders of the part so far.
  void flush() => _host.orders.apply();

  /// The mod's side of [a].
  Agent handle(GameAgent a) =>
      bridge(this, part.agentOf(_host.rows.idOf(a), a.name), a);

  /// The agent with the number [id].
  Agent known(int id) => handle(_host.rows.agents[id]);

  /// The controller of the chore [c].
  Controller? controllerOf(Chore? c) {
    if (c == null) return null;
    final (row, use) = part.rowOf(c);
    return _host.rows.at(row, use);
  }

  /// The mistakes in the files of values, for the log. The session can take a
  /// line from the first state of Lua on.
  final _notes = <String>[];

  final GameSession session;

  /// The places with a fight of the mod in this episode.
  final places = <FightValues>[];

  /// The fight that runs, or null.
  Fight? fight;

  /// The functions of the mod's Lua that give a hit, an attack and the blow of
  /// an enemy to the game.
  ScriptCallback? onHit, onAttack, onReach;

  /// Those that bring another enemy, that go on with the story and that show an
  /// enemy that stands open.
  ScriptCallback? onMore, onClear, onOpen, onBurst;

  // alloc-cold: once per fight
  /// Begins the fight of [player] with the player's [options], for which the game
  /// has the chore [rail] and with [starts] a start on it. False in a place that
  /// the mod does not know.
  bool begin(
    Agent player,
    FightOptions options, {
    String rail = '',
    bool starts = true,
  }) {
    if (fight != null) return true;
    final values = placeOf(player, rail);
    if (values == null) return false;
    final view = session.named(values.cameraAgent);
    if (view == null) return false;
    _options = options;
    _name = switch (session
        .propsOf(player.live)
        .get(values.names.lost)
        ?.value) {
      final String n when n.isNotEmpty => n,
      _ => values.place.lost,
    };
    final atStart = _toStart(player, values.place, starts);
    final f = fight = _new(values, player, view)..starts = atStart;
    idles.look();
    f.begin(session, _firstLook(player));
    return true;
  }

  // alloc-cold: once per fight
  /// Puts [player] to the start of the [place]. False for a fight that goes on
  /// after a scene in its middle, where that scene left the player. The game
  /// [starts] it with a time of its line, else it goes on.
  bool _toStart(Agent player, PlaceValues place, bool starts) {
    if (!place.hasStart) return true;
    final [x, y, z, look] = place.start;
    final (at, turn) = player.world;
    if (!starts && place.goesOn) {
      if (place.limits.near(at.x, at.z) case (final nx, final nz)) {
        player.placeWorld(nx, at.y, nz, turn.x, turn.y, turn.z, turn.w);
        return false;
      }
    }
    final half = look * math.pi / 360;
    player.placeWorld(x, y, z, 0, libm.sin(half), 0, libm.cos(half));
    return true;
  }

  // alloc-cold: once per fight
  /// The values of the place in which [player] is. A scene with several fights
  /// has them by the chore [rail] of the game.
  FightValues? placeOf(Agent player, [String rail = '']) {
    final file = player.scene.nameLower, dot = file.lastIndexOf('.');
    final scene = dot < 0 ? file : file.substring(0, dot);
    final own = rail.toLowerCase();
    bool fits(FightValues p) {
      final chore = p.place.stage.chore.toLowerCase();
      return p.scene == scene && (own.isEmpty || chore.isEmpty || chore == own);
    }

    return places.where(fits).lastOrNull;
  }

  /// The kind of the enemy [a] in the game, or null.
  String? kindOf(Agent a) =>
      switch (session.propsOf(a.live).get(fight!.values.names.kind)?.value) {
        final String kind => kind,
        _ => null,
      };

  /// The idles under the bodies of the fight, from the first fight on.
  late final idles = Idles(session, (agent) {
    final f = fight;
    return f != null && (agent == f.player.name || f.enemies.has(agent));
  });

  /// The player's options and the name of the fight that runs.
  FightOptions _options = const FightOptions();
  String _name = '';

  Fight _new(FightValues values, Agent player, Agent view) => Fight(
    part,
    values,
    player,
    view,
    this,
    seed: session.time(),
    options: _options,
    name: _name,
  );

  /// The way that [player] faces as a fight begins.
  double _firstLook(Agent player) {
    final f = player.world.$2.rotate(const Vec(0, 0, 1));
    return libm.atan2(f.x, f.z);
  }

  // alloc-cold: once per fight
  void end() {
    final f = fight;
    if (f == null) return;
    f.end(session);
    fight = null;
    session.render.ownCamera = false;
    idles.free(f.player.name);
  }

  // alloc-cold: once per hit
  @override
  void hit(FoeHit hit) {
    final f = onHit, now = fight;
    if (f == null || now == null) return;
    f.call([
      hit.foe.agent,
      hit.harm,
      hit.swing + 1.0,
      hit.stops,
      // Whether the mod has sounds in the place of the game's.
      now.values.impact.hit.isNotEmpty,
    ]);
    final left = session.propsOf(hit.foe.agent.live).get(_health)?.value;
    now.impact.hit(session, hit, last: left is num && left <= 0);
  }

  // alloc-cold: once per attack
  @override
  void attacks(Foe foe) {
    // It is as loud as the enemy is near.
    final k = foe.values;
    sound(k.sound, math.max(0.25, 1 - foe.fromPlayer / 24));
    if (k.chore.isEmpty) return _tell(onAttack, foe);
    final c = session.playChore(k.chore, priority: 300, remap: _roles(foe));
    foe.attackBegan(c, fight!.eyes);
    if (c != null) fight?.playOnUpperOf(session, c, foe);
  }

  // alloc-cold: once per attack and feint
  /// Who plays which part in the chore of an attack of [foe]. An archer has the
  /// name of the game's one there, and its arrow is the fight's.
  Map<String, String> _roles(Foe foe) {
    final name = foe.agent.name, a = foe.archer;
    if (a == null) return {'default': name};
    return {
      'default': name,
      foe.values.role: name,
      a.values.plays: a.bow ?? '__skip',
      'obj_arrowA': '__skip',
    };
  }

  // alloc-cold: once per feint
  @override
  void feints(Foe foe) {
    final k = foe.values.pretend;
    final c = session.playChore(k.chore, priority: 290, remap: _roles(foe))
      ?..ownSoundVolume = 0;
    foe.pretence.plays(c);
    if (c != null) fight?.playOnUpperOf(session, c, foe);
  }

  // alloc-cold: once per sound
  @override
  void sound(String event, double volume) {
    if (event.isNotEmpty) _sounds.add((event, volume));
  }

  // alloc-cold: once per blow
  @override
  void reached(Foe foe) => _tell(onReach, foe);

  /// What the player did in the fights so far that comes with a hint.
  final _known = <String>{};

  @override
  bool isNew(String what) => _known.add(what);

  // alloc-cold: once per parry and dodge
  @override
  void opened(Foe foe) {
    final name = foe.values.stumble;
    if (name.isEmpty) return _tell(onOpen, foe);
    final c = session.playChore(
      name,
      priority: 300,
      remap: {'default': foe.agent.name},
    );
    if (c == null) return;
    // As long as it is open. The parry has the sounds.
    c
      ..timeScale = math.min(1, c.length / foe.opened)
      ..ownSoundVolume = 0;
    fight?.parts.play(session, c, foe.agent, legs: true);
  }

  // alloc-cold: once per enemy
  @override
  void comes(String kind, double x, double y, double z, {double health = 0}) {
    final f = onMore, like = fight?.values.foes[kind]?.like ?? '';
    if (f == null) return;
    // A kind of the mod's own is made of one of the game's.
    final own = kind.startsWith(Waves.own);
    f.call([
      if (own) kind.substring(1) else if (like.isEmpty) kind else like,
      x,
      y,
      z,
      health,
      if (own) Waves.own else if (like.isEmpty) '' else kind,
    ]);
  }

  // alloc-cold: once per armour
  @override
  void breaks(Foe foe) {
    final f = fight, a = foe.armour;
    if (f == null || a == null || !a.isWhole) return;
    a.breaks(session, foe.agent);
    f.impact.says(a.values.breaks, 1);
    f.blasts.shatter(session, a.values, foe.x, foe.y, foe.z);
  }

  // alloc-cold: once per fuse
  @override
  void lights(Foe foe) {
    final c = session.playChore(
      foe.values.bomb.flash,
      priority: 200,
      remap: {'default': foe.agent.name},
    );
    foe.fuse!.plays(c?..ownSoundVolume = 0);
  }

  // alloc-cold: once per blast
  @override
  void bursts(Foe foe) {
    explodes(foe.values.bomb, foe.x, foe.y, foe.z);
    _tell(onBurst, foe);
  }

  // alloc-cold: once per blast
  @override
  void explodes(BombValues bomb, double x, double y, double z) {
    final at = session.named(bomb.at);
    at?.placeWorld(x, y + 0.8, z, 0, 0, 0, 1);
    if (bomb.effect.isNotEmpty) session.playChore(bomb.effect, priority: 0);
  }

  // alloc-cold: once per enemy and blast
  @override
  void blasted(Foe foe, double harm) {
    onHit?.call([foe.agent, harm, 1.0, true, true, true]);
  }

  // alloc-cold: once per hit of a friend
  @override
  bool strikes(Foe foe, double harm, {required bool stops}) {
    final f = onHit;
    if (f == null) return false;
    f.call([foe.agent, harm, 1.0, stops, true]);
    final left = session.propsOf(foe.agent.live).get(_health)?.value;
    return left is num && left <= 0;
  }

  // alloc-cold: once per fight
  @override
  void cleared() => onClear?.call();

  void _tell(ScriptCallback? f, Foe foe) => f?.call([foe.agent]);

  @override
  void bindLua(LuaContext ctx) => _host.bindLua(ctx);

  // alloc-cold: once per Lua state
  /// A new Lua state starts without a fight. After a restore the state of the
  /// scripts is the one of before.
  void scriptsStarted() {
    if (_isRestored) {
      _isRestored = false;
      return;
    }
    end();
    for (final n in _notes) {
      part.log('ScriptError: Free Combat: fights: $n');
    }
    _notes.clear();
    onHit = onAttack = onReach = onMore = onClear = onOpen = onBurst = null;
  }

  /// Set between a restore and the next call of the part.
  bool _isRestored = false;

  @override
  void tickStarted(GameSession s) {
    _host.tickStarted(s);
    fight?.controls.look(s);
  }

  @override
  void deliverInput(GameSession s) => _host.deliverInput(s);

  /// One frame of the fight.
  void steps() {
    final s = session, f = fight;
    // The game leaves out a frame as the chore of a hit on the player ends, for a
    // camera that such a chore can have.
    s.render.ownCamera = f != null;
    if (f == null) return;
    if (!f.player.alive || !f.view.alive) {
      fight = null;
      s.render.ownCamera = false;
      return;
    }
    // Those of a frame that nobody took, as in a fast-forward.
    _sounds.clear();
    if (_isBack) idles.look();
    _isBack = false;
    f.step(s);
  }

  /// Set after a restore, as a snapshot does not hold what an idle leaves out.
  bool _isBack = false;

  final _hud = FightHud();

  @override
  void afterTick(GameSession s) => _host.afterTick(s);

  void shows() => switch (fight) {
    // The menu of a paused game has the screen alone.
    final f? when f.player.alive && f.player.scene.timeScale > 0 => _hud.show(
      session,
      f,
      session.clock,
    ),
    _ => _hud.hide(session.clock),
  };

  @override
  double get loudness => fight?.thrown.loudness ?? 1;

  /// The sounds of this frame and their volumes.
  final _sounds = <(String, double)>[];

  @override
  void takeSounds(void Function(String event, double volume) play) {
    for (final (event, volume) in _sounds) {
      play(event, volume);
    }
    _sounds.clear();
  }

  @override
  Uint8List? takeFrame() => _hud.model.takeDelta();

  @override
  void dispose() {
    running.remove(this);
    _host.dispose();
  }

  @override
  List<Object> get snapObjects => [this];

  void snapWrite(SnapWriter w) {
    final f = fight;
    snapping = this;
    _host.snapWrite(w);
    w
      ..ref(onHit)
      ..ref(onAttack)
      ..ref(onReach)
      ..ref(onMore)
      ..ref(onClear)
      ..ref(onOpen)
      ..ref(onBurst)
      ..strs([..._known])
      ..boolean(f != null);
    if (f == null) return;
    w
      ..str(_name)
      ..uint(places.indexOf(f.values))
      ..ref(f.player)
      ..ref(f.view);
    _options.snapWrite(w);
    f.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    fight = null;
    snapping = this;
    _isRestored = true;
    _host.snapRead(r);
    _host.rows.agents.forEach(handle);
    onHit = r.ref<ScriptCallback?>();
    onAttack = r.ref<ScriptCallback?>();
    onReach = r.ref<ScriptCallback?>();
    onMore = r.ref<ScriptCallback?>();
    onClear = r.ref<ScriptCallback?>();
    onOpen = r.ref<ScriptCallback?>();
    onBurst = r.ref<ScriptCallback?>();
    _known
      ..clear()
      ..addAll(r.strs());
    if (!r.boolean()) return;
    _name = r.str();
    _isBack = true;
    final v = places[r.uint()];
    final player = r.ref<Agent>(), view = r.ref<Agent>();
    _options = FightOptions.snapMake(r);
    fight = _new(v, player, view)..snapRead(r);
  }
}
