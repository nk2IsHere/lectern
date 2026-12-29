// The combat mod's state in a session, with the calls of its Lua.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'values.dart';

/// The mod's id, the name of its folder.
const combatMod = 'combat';

/// The global of the game's Lua with the calls for the mod's scripts.
const combatTable = 'FreeCombat';

final _kind = symbolOfLua('Combat Character - Enabled Function');

final class CombatState extends GameExtensionState {
  // alloc-cold: once per session
  CombatState(this.session, PlayerMod mod) {
    final notes = <String>[];
    String text(File? f) => f?.readAsStringSync() ?? '';
    final slice = session.slice.root;
    final names = SliceOverlays.of(slice).stackNames;
    for (final n in names) {
      final f = mod.ownFile('fights/$n.yml');
      if (f == null) continue;
      places.addAll(
        FightValues.read(text(mod.ownFile('fights/rules.yml')), text(f), notes),
      );
    }
    for (final n in notes) {
      session.log('ScriptError: Free Combat: fights: $n');
    }
  }

  final GameSession session;

  /// The places with a fight of the mod in this episode.
  final places = <FightValues>[];

  /// The fight that runs, or null.
  Fight? fight;

  /// The function of the mod's Lua that gives a hit to the game.
  LuaFunction? _hit;

  // alloc-cold: once per fight
  /// Begins the fight of [player] with the setting [difficulty]. False in a
  /// place that the mod does not know.
  bool begin(GameAgent player, String difficulty) {
    if (fight != null) return true;
    final file = player.scene.nameLower, dot = file.lastIndexOf('.');
    final scene = dot < 0 ? file : file.substring(0, dot);
    FightValues? values;
    for (final p in places) {
      if (p.scene == scene) values = p;
    }
    if (values == null) return false;
    final view = session.scenes.findAgent(values.cameraAgent);
    if (view == null) return false;
    _setting = difficulty.toLowerCase();
    fight = _new(values, player, view)..begin(session, _firstLook(player));
    return true;
  }

  /// The setting of the fight that runs.
  String _setting = 'normal';

  Fight _new(FightValues values, GameAgent player, GameAgent view) => Fight(
    values,
    player,
    view,
    _onHit,
    seed: session.time(),
    difficulty: _setting,
  );

  /// The way that [player] faces as a fight begins.
  double _firstLook(GameAgent player) {
    final f = player.world.$2.rotate(const Vec(0, 0, 1));
    return libm.atan2(f.x, f.z);
  }

  // alloc-cold: once per fight
  void end() {
    fight?.end(session);
    fight = null;
  }

  // alloc-cold: once per hit
  void _onHit(Foe foe, double harm, int swing) {
    final f = _hit;
    if (f == null) return;
    final lua = session.lua;
    lua.sm.start(f, [lua.agentTable(foe.agent), harm, swing + 1.0]);
  }

  @override
  // alloc-setup: binds once per Lua state
  void bindLua(LuaContext ctx) {
    // A new Lua state starts without a fight.
    end();
    _hit = null;
    final t = LuaTable();
    void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));
    fn('Begin', (L) {
      final a = ctx.toAgent(L.arg(1));
      L.push(a != null && begin(a, L.toStr(2) ?? 'normal'));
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
    // steps are the mod's.
    fn('Foe', (L) {
      final a = ctx.toAgent(L.arg(1)), f = fight;
      var joined = false;
      if (a != null && f != null && !identical(a, f.player)) {
        f.leave(a);
        final kind = ctx.session.propsOf(a).get(_kind)?.value;
        if (L.arg(2) == true && kind is String) {
          joined = f.join(ctx.session, a, kind);
        }
      }
      L.push(joined);
      return 1;
    });
    fn('MayAttack', (L) {
      final f = fight?.foeOf(ctx.toAgent(L.arg(1)));
      L.push(f == null || f.wantsAttack);
      return 1;
    });
    fn('Attacks', (L) {
      final f = fight?.foeOf(ctx.toAgent(L.arg(1)));
      f?.attackBegan(ctx.toController(L.arg(2)));
      return 0;
    });
    fn('Harm', (L) {
      L.push(fight?.setting.harm ?? 1.0);
      return 1;
    });
    fn('Swing', (L) {
      fight?.sword.press();
      return 0;
    });
    fn('CanBeHurt', (L) {
      L.push(fight?.canBeHurt ?? true);
      return 1;
    });
    // Notes a hit on the player. False in the time without harm.
    fn('Struck', (L) {
      L.push(fight?.struck(ctx.toAgent(L.arg(1))) ?? true);
      return 1;
    });
    // Lets a chore that plays reach the player's upper body alone.
    fn('Upper', (L) {
      final c = ctx.toController(L.arg(1));
      if (c != null) fight?.playOnUpper(ctx.session, c);
      return 0;
    });
    fn('OnHit', (L) {
      _hit = switch (L.arg(1)) {
        final LuaFunction f => f,
        _ => null,
      };
      return 0;
    });
    ctx.vm.globals.set(combatTable, t);
  }

  @override
  void deliverInput(GameSession s) {
    final f = fight;
    if (f == null) return;
    if (!f.player.alive || !f.view.alive) {
      fight = null;
      return;
    }
    f.step(s);
  }

  @override
  List<Object> get snapObjects => [this];

  void snapWrite(SnapWriter w) {
    final f = fight;
    w
      ..ref(_hit)
      ..boolean(f != null);
    if (f == null) return;
    w
      ..str(_setting)
      ..uint(places.indexOf(f.values))
      ..ref(f.player)
      ..ref(f.view);
    f.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    fight = null;
    _hit = r.ref<LuaFunction?>();
    if (!r.boolean()) return;
    _setting = r.str();
    final v = places[r.uint()];
    fight = _new(v, r.ref<GameAgent>(), r.ref<GameAgent>())..snapRead(r);
  }
}
