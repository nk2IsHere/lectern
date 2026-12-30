// The combat mod's state in a session, with the calls of its Lua.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart';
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
import 'shown.dart';
import 'values.dart';
import 'waves.dart' show Waves;

/// The mod's id, the name of its folder.
const combatMod = 'combat';

/// The global of the game's Lua with the calls for the mod's scripts.
const combatTable = 'FreeCombat';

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

  /// The mod's side of [a].
  Agent handle(GameAgent a) =>
      bridge(this, part.agentOf(_host.rows.idOf(a), a.name), a);

  /// The agent with the number [id].
  Agent known(int id) => handle(_host.rows.agents[id]);

  /// The mistakes in the files of values, for the log. The session can take a
  /// line from the first state of Lua on.
  final _notes = <String>[];

  final GameSession session;

  /// The places with a fight of the mod in this episode.
  final places = <FightValues>[];

  /// The fight that runs, or null.
  Fight? fight;

  /// The blocks of the scenes in which a fight ran.
  final spaces = SceneSpaces();

  /// The functions of the mod's Lua that give a hit, an attack and the blow of
  /// an enemy to the game.
  LuaFunction? _hit, _attack, _reach;

  /// Those that bring another enemy, that go on with the story and that show an
  /// enemy that stands open.
  LuaFunction? _more, _clear, _open, _burst;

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
    final values = _placeOf(player, rail);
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
    _idles.look();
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
  FightValues? _placeOf(Agent player, [String rail = '']) {
    final file = player.scene.nameLower, dot = file.lastIndexOf('.');
    final scene = dot < 0 ? file : file.substring(0, dot);
    final own = rail.toLowerCase();
    bool fits(FightValues p) {
      final chore = p.place.stage.chore.toLowerCase();
      return p.scene == scene && (own.isEmpty || chore.isEmpty || chore == own);
    }

    return places.where(fits).lastOrNull;
  }

  /// The idles under the bodies of the fight, from the first fight on.
  late final _idles = Idles(session, (agent) {
    final f = fight;
    return f != null && (agent == f.player.name || f.enemies.has(agent));
  });

  /// The player's options and the name of the fight that runs.
  FightOptions _options = const FightOptions();
  String _name = '';

  Fight _new(FightValues values, Agent player, Agent view) => Fight(
    values,
    player,
    view,
    this,
    seed: session.time(),
    spaces: spaces,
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
    _idles.free(f.player.name);
  }

  // alloc-cold: once per hit
  @override
  void hit(FoeHit hit) {
    final f = _hit, now = fight;
    if (f == null || now == null) return;
    final lua = session.lua;
    lua.sm.start(f, [
      lua.agentTable(hit.foe.agent.live),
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
    if (k.chore.isEmpty) return _tell(_attack, foe);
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
  void reached(Foe foe) => _tell(_reach, foe);

  /// What the player did in the fights so far that comes with a hint.
  final _known = <String>{};

  @override
  bool isNew(String what) => _known.add(what);

  // alloc-cold: once per parry and dodge
  @override
  void opened(Foe foe) {
    final name = foe.values.stumble;
    if (name.isEmpty) return _tell(_open, foe);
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
    final f = _more, like = fight?.values.foes[kind]?.like ?? '';
    if (f == null) return;
    // A kind of the mod's own is made of one of the game's.
    final own = kind.startsWith(Waves.own);
    session.lua.sm.start(f, [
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
    _tell(_burst, foe);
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
    final f = _hit, lua = session.lua;
    if (f == null) return;
    lua.sm.start(f, [
      lua.agentTable(foe.agent.live),
      harm,
      1.0,
      true,
      true,
      true,
    ]);
  }

  // alloc-cold: once per hit of a friend
  @override
  bool strikes(Foe foe, double harm, {required bool stops}) {
    final f = _hit, lua = session.lua;
    if (f == null) return false;
    lua.sm.start(f, [lua.agentTable(foe.agent.live), harm, 1.0, stops, true]);
    final left = session.propsOf(foe.agent.live).get(_health)?.value;
    return left is num && left <= 0;
  }

  // alloc-cold: once per fight
  @override
  void cleared() {
    final f = _clear;
    if (f != null) session.lua.sm.start(f, const []);
  }

  void _tell(LuaFunction? f, Foe foe) {
    if (f == null) return;
    session.lua.sm.start(f, [session.lua.agentTable(foe.agent.live)]);
  }

  @override
  // alloc-setup: binds once per Lua state
  void bindLua(LuaContext ctx) {
    // A new Lua state starts without a fight.
    end();
    for (final n in _notes) {
      session.log('ScriptError: Free Combat: fights: $n');
    }
    _notes.clear();
    _hit = _attack = _reach = _more = _clear = _open = _burst = null;
    _host.bindLua(ctx);
    final t = LuaTable();
    void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));
    fn('Begin', (L) {
      final a = agentIn(ctx, L.arg(1));
      L.push(
        a != null &&
            begin(
              a,
              FightOptions.of(L.arg(2)),
              rail: L.toStr(3) ?? '',
              starts: L.arg(4) != false,
            ),
      );
      return 1;
    });
    fn('End', (L) {
      end();
      return 0;
    });
    fn('Active', (L) {
      L.push(fight != null);
      return 1;
    });
    // Adds an enemy to the fight or takes it out. True for an enemy whose
    // steps are the mod's, and true again if its poses are too.
    fn('Foe', (L) {
      final a = agentIn(ctx, L.arg(1)), f = fight;
      var joined = false;
      if (a != null && f != null && !identical(a, f.player)) {
        f.enemies.leave(ctx.session, a);
        final own = L.toStr(5) ?? '';
        final kind = own.isNotEmpty
            ? own
            : ctx.session.propsOf(a.live).get(f.values.names.kind)?.value;
        if (L.arg(2) == true && kind is String) {
          joined = f.enemies.join(
            ctx.session,
            a,
            kind,
            canStop: L.arg(3) != false,
            added: L.arg(4) == true,
          );
          if (joined) _idles.look();
        }
      }
      final own = a == null ? null : f?.enemies.of(a);
      L
        ..push(joined)
        ..push(joined && own != null && own.body.isOwn);
      return 2;
    });
    // The meshes of the armour of a kind, those of the enemy that it hides and
    // its texture. Nothing for a kind without one.
    fn('Suit', (L) {
      final k = fight?.values.foes[L.toStr(1) ?? '']?.armour;
      if (k == null || k.isEmpty) return 0;
      final shows = LuaTable();
      for (final (i, n) in k.shows.indexed) {
        shows.setInt(i + 1, n);
      }
      L
        ..push(shows)
        ..push(k.texture);
      return 2;
    });
    // The agents after the first one are its armour.
    fn('Wears', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1))), s = ctx.session;
      final parts = [
        for (var i = 2; i <= L.getTop(); i++) ?agentIn(ctx, L.arg(i)),
      ];
      if (f == null) return 0;
      for (final a in parts.skip(1)) {
        lightAs(s, fight!.player, a);
      }
      f.armour?.wear(s, parts, f.agent);
      return 0;
    });
    // The files of the bow and the arrow of an enemy that the mod shoots with,
    // or nothing. With two agents they are its bow and its arrow.
    fn('Bow', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1))), a = f?.archer;
      if (a == null) return 0;
      final bow = agentIn(ctx, L.arg(2)), arrow = agentIn(ctx, L.arg(3));
      if (bow != null && arrow != null) {
        a.take(ctx.session, bow, arrow);
        return 0;
      }
      L
        ..push(a.values.bow)
        ..push(a.values.arrow);
      return 2;
    });
    // The file of the hat of an enemy, or nothing. With another agent it is its
    // hat.
    fn('Hat', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1))), h = f?.hat;
      if (h == null) return 0;
      final thing = agentIn(ctx, L.arg(2));
      if (thing != null) {
        h.take(ctx.session, thing, f!.agent);
        return 0;
      }
      L.push(h.values.mesh);
      return 1;
    });
    // The things that the player holds and the arrows, for the scripts to make.
    // The lists have their names, their meshes and the textures on them.
    fn('Things', (L) {
      final names = LuaTable(), meshes = LuaTable(), textures = LuaTable();
      final all = fight?.things ?? const <(String, String)>[];
      final own = fight?.textures ?? const <String>[];
      for (final (i, (name, mesh)) in all.indexed) {
        final at = i - (all.length - own.length);
        names.setInt(i + 1, name);
        meshes.setInt(i + 1, mesh);
        textures.setInt(i + 1, at < 0 ? '' : own[at]);
      }
      L
        ..push(names)
        ..push(meshes)
        ..push(textures);
      return 3;
    });
    fn('Thing', (L) {
      final a = agentIn(ctx, L.arg(2)), f = fight;
      if (a != null && f != null) {
        final name = L.toStr(1) ?? '', s = ctx.session;
        final taken =
            f.blasts.take(s, name, a) ||
            f.blocks.take(s, name, a) ||
            f.friends.shows.take(s, name, a);
        if (!taken) {
          lightAs(s, f.attack.swordOf(s) ?? f.player, a);
          f.hands.take(s, name, a);
        }
      }
      return 0;
    });
    // Whether the arrows of an enemy are the mod's. It lets one fly then.
    fn('Shoots', (L) {
      final f = fight, by = f?.enemies.of(agentIn(ctx, L.arg(1)));
      final own = by != null && f!.hands.arrows.all.isNotEmpty;
      if (own) f.enemies.shoots(by);
      L.push(own);
      return 1;
    });
    // Whether an enemy of the story comes later, with a wave.
    fn('Waits', (L) {
      final a = agentIn(ctx, L.arg(1));
      L.push(a != null && (fight?.enemies.waves.waitsFor(a.name) ?? false));
      return 1;
    });
    // The points of health of an enemy, 0 for those of the game.
    fn('Health', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1)));
      L.push(f?.values.health ?? 0.0);
      return 1;
    });
    // The story counts a death by a function of its own, which runs as all
    // enemies are dead.
    fn('Told', (L) {
      fight?.enemies.tellsLater();
      return 0;
    });
    // Whether the story has to wait with the death of an enemy.
    fn('Holds', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1)));
      L.push(f != null && fight!.enemies.holds(ctx.session, f));
      return 1;
    });
    // The attack of an enemy plays by a controller. Its legs go on with their
    // steps.
    fn('Attacks', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1)));
      if (f == null) return 0;
      final c = ctx.toController(L.arg(2));
      f.attackBegan(c, fight!.eyes);
      if (c != null) fight!.playOnUpperOf(ctx.session, c, f);
      return 0;
    });
    // The clip of a hit plays by a controller for some seconds, on the upper
    // body alone with the last argument.
    fn('Flinch', (L) {
      final f = fight?.enemies.of(agentIn(ctx, L.arg(1)));
      final c = ctx.toController(L.arg(2));
      if (f == null || c == null) return 0;
      c.ownSoundVolume = fight!.values.impact.hurt;
      final stop = fight!.values.sword.stop;
      f.flinch(c, math.max(stop, math.min(0.8, fight!.openings.left(f))));
      if (L.arg(3) == true) {
        fight!.playOnUpperOf(ctx.session, c, f);
      } else if (f.values.flat) {
        fight!.parts.play(ctx.session, c, f.agent, legs: true);
      }
      return 0;
    });
    // The factor of the harm of an enemy's blow to the player.
    fn('Harm', (L) {
      final f = fight, by = f?.enemies.of(agentIn(ctx, L.arg(1)));
      final part = by?.fuse?.part ?? 1.0;
      L.push((f?.harm ?? 1.0) * (by?.values.harm ?? 1.0) * part);
      return 1;
    });
    fn('Swing', (L) {
      fight?.press();
      return 0;
    });
    // Whether the dialog of the second argument begins a fight that needs a
    // checkpoint in the scene of the agent.
    fn('Saves', (L) {
      final a = agentIn(ctx, L.arg(1)), node = L.toStr(2) ?? '';
      L.push(a != null && node.isNotEmpty && _placeOf(a)?.place.node == node);
      return 1;
    });
    // The points that a whole swing takes, or those of the game's weapon.
    fn('Points', (L) {
      final own = fight?.values.sword.points ?? 0;
      L.push(own > 0 ? own : L.toNumber(1) ?? 1.0);
      return 1;
    });
    // The enemies that have to die, 0 where the game counts them, the dialog
    // that runs then and how many of its runs pass unseen before.
    fn('Goal', (L) {
      final f = fight, k = f?.values.place.goal;
      L
        ..push((f?.stage.goal ?? 0).toDouble())
        ..push(k?.runs ?? '')
        ..push((k?.passes ?? 0).toDouble());
      return 3;
    });
    // The dialog that runs as the player loses the fight.
    fn('Lost', (L) {
      L.push(fight?.name ?? '');
      return 1;
    });
    fn('CanBeHurt', (L) {
      L.push(fight?.canBeHurt ?? true);
      return 1;
    });
    // Notes a hit on the player. False in the time without harm.
    fn('Struck', (L) {
      L.push(fight?.struck(agentIn(ctx, L.arg(1))) ?? true);
      return 1;
    });
    // Lets a chore that plays reach the player's upper body alone.
    fn('Upper', (L) {
      final c = ctx.toController(L.arg(1));
      if (c != null) fight?.playOnUpper(ctx.session, c);
      return 0;
    });
    LuaFunction? function(Object? v) => v is LuaFunction ? v : null;
    void hook(String name, void Function(LuaFunction?) set) => fn(name, (L) {
      set(function(L.arg(1)));
      return 0;
    });
    hook('OnHit', (f) => _hit = f);
    hook('OnAttack', (f) => _attack = f);
    hook('OnReach', (f) => _reach = f);
    hook('OnMore', (f) => _more = f);
    hook('OnClear', (f) => _clear = f);
    hook('OnOpen', (f) => _open = f);
    hook('OnBurst', (f) => _burst = f);
    ctx.vm.globals.set(combatTable, t);
  }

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
    if (_isBack) _idles.look();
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
  void dispose() => _host.dispose();

  @override
  List<Object> get snapObjects => [this];

  void snapWrite(SnapWriter w) {
    final f = fight;
    snapping = this;
    _host.snapWrite(w);
    w
      ..ref(_hit)
      ..ref(_attack)
      ..ref(_reach)
      ..ref(_more)
      ..ref(_clear)
      ..ref(_open)
      ..ref(_burst)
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
    _host.snapRead(r);
    _hit = r.ref<LuaFunction?>();
    _attack = r.ref<LuaFunction?>();
    _reach = r.ref<LuaFunction?>();
    _more = r.ref<LuaFunction?>();
    _clear = r.ref<LuaFunction?>();
    _open = r.ref<LuaFunction?>();
    _burst = r.ref<LuaFunction?>();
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
