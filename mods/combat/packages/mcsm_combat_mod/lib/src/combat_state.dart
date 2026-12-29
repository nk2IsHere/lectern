// The combat mod's state in a session, with the calls of its Lua.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'values.dart';

/// The mod's id, the name of its folder.
const combatMod = 'combat';

/// The global of the game's Lua with the calls for the mod's scripts.
const combatTable = 'FreeCombat';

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

  // alloc-cold: once per fight
  /// Begins the fight of [player]. False in a place that the mod does not know.
  bool begin(GameAgent player) {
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
    fight = Fight(values, player, view)..begin(session, _firstLook(player));
    return true;
  }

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

  @override
  // alloc-setup: binds once per Lua state
  void bindLua(LuaContext ctx) {
    // A new Lua state starts without a fight.
    end();
    final t = LuaTable();
    void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));
    fn('Begin', (L) {
      final a = ctx.toAgent(L.arg(1));
      L.push(a != null && begin(a));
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
    w.boolean(f != null);
    if (f == null) return;
    w
      ..uint(places.indexOf(f.values))
      ..ref(f.player)
      ..ref(f.view);
    f.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    fight = null;
    if (!r.boolean()) return;
    final values = places[r.uint()];
    fight = Fight(values, r.ref<GameAgent>(), r.ref<GameAgent>())..snapRead(r);
  }
}
