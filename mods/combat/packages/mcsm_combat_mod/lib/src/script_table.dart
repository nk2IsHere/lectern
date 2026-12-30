// The mod's functions for the scripts of the game and for its own.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart';

import 'combat_state.dart';
import 'options.dart';

/// The global of the game's Lua with the functions of [scriptFunctions].
const combatTable = 'FreeCombat';

// alloc-setup: once per Lua state
/// The functions of [m] by their names in [combatTable].
Map<String, ScriptFunction> scriptFunctions(CombatState m) => {
  'Begin': (v) {
    final a = v.agent(0);
    return [
      a != null &&
          m.begin(
            a,
            FightOptions.of(v[1]),
            rail: v.text(2) ?? '',
            starts: v[3] != false,
          ),
    ];
  },
  'End': (v) {
    m.end();
    return const [];
  },
  'Active': (v) => [m.fight != null],
  // Adds an enemy to the fight or takes it out. True for an enemy whose steps
  // are the mod's, and true again if its poses are too.
  'Foe': (v) {
    final a = v.agent(0), f = m.fight;
    var joined = false;
    if (a != null && f != null && !identical(a, f.player)) {
      f.enemies.leave(m.session, a);
      final own = v.text(4) ?? '';
      final kind = own.isNotEmpty ? own : m.kindOf(a);
      if (v[1] == true && kind != null) {
        joined = f.enemies.join(
          m.session,
          a,
          kind,
          canStop: v[2] != false,
          added: v[3] == true,
        );
        if (joined) m.idles.look();
      }
    }
    final own = a == null ? null : f?.enemies.of(a);
    return [joined, joined && own != null && own.body.isOwn];
  },
  // The meshes of the armour of a kind, those of the enemy that it hides and
  // its texture. Nothing for a kind without one.
  'Suit': (v) {
    final k = m.fight?.values.foes[v.text(0) ?? '']?.armour;
    return k == null || k.isEmpty ? const [] : [k.shows, k.texture];
  },
  // The agents after the first one are its armour.
  'Wears': (v) {
    final f = m.fight?.enemies.of(v.agent(0));
    if (f == null) return const [];
    final parts = [for (var i = 1; i < v.length; i++) ?v.agent(i)];
    for (final a in parts.skip(1)) {
      a.lightLike(m.fight!.player);
    }
    f.armour?.wear(m.session, parts, f.agent);
    return const [];
  },
  // The files of the bow and the arrow of an enemy that the mod shoots with, or
  // nothing. With two agents they are its bow and its arrow.
  'Bow': (v) {
    final a = m.fight?.enemies.of(v.agent(0))?.archer;
    if (a == null) return const [];
    final bow = v.agent(1), arrow = v.agent(2);
    if (bow == null || arrow == null) return [a.values.bow, a.values.arrow];
    a.take(m.session, bow, arrow);
    return const [];
  },
  // The file of the hat of an enemy, or nothing. With another agent it is its
  // hat.
  'Hat': (v) {
    final f = m.fight?.enemies.of(v.agent(0)), h = f?.hat;
    if (h == null) return const [];
    final thing = v.agent(1);
    if (thing == null) return [h.values.mesh];
    h.take(m.session, thing, f!.agent);
    return const [];
  },
  // The things that the player holds and the arrows, for the scripts to make.
  // The lists have their names, their meshes and the textures on them.
  'Things': (v) {
    final all = m.fight?.things ?? const <(String, String)>[];
    final own = m.fight?.textures ?? const <String>[];
    return [
      [for (final (name, _) in all) name],
      [for (final (_, mesh) in all) mesh],
      [for (var i = all.length; i > own.length; i--) '', ...own],
    ];
  },
  'Thing': (v) {
    final a = v.agent(1), f = m.fight;
    if (a == null || f == null) return const [];
    final name = v.text(0) ?? '', s = m.session;
    final taken =
        f.blasts.take(s, name, a) ||
        f.blocks.take(name, a) ||
        f.friends.shows.take(s, name, a);
    if (taken) return const [];
    a.lightLike(f.attack.swordOf(s) ?? f.player);
    f.hands.take(s, name, a);
    return const [];
  },
  // Whether the arrows of an enemy are the mod's. It lets one fly then.
  'Shoots': (v) {
    final f = m.fight, by = f?.enemies.of(v.agent(0));
    final own = by != null && f!.hands.arrows.all.isNotEmpty;
    if (own) f.enemies.shoots(by);
    return [own];
  },
  // Whether an enemy of the story comes later, with a wave.
  'Waits': (v) {
    final a = v.agent(0);
    return [a != null && (m.fight?.enemies.waves.waitsFor(a.name) ?? false)];
  },
  // The points of health of an enemy, 0 for those of the game.
  'Health': (v) => [m.fight?.enemies.of(v.agent(0))?.values.health ?? 0.0],
  // The story counts a death by a function of its own, which runs as all enemies
  // are dead.
  'Told': (v) {
    m.fight?.enemies.tellsLater();
    return const [];
  },
  // Whether the story has to wait with the death of an enemy.
  'Holds': (v) {
    final f = m.fight?.enemies.of(v.agent(0));
    return [f != null && m.fight!.enemies.holds(m.session, f)];
  },
  // The attack of an enemy plays by a controller. Its legs go on with their
  // steps.
  'Attacks': (v) {
    final f = m.fight?.enemies.of(v.agent(0));
    if (f == null) return const [];
    final c = m.controllerOf(v.chore(1));
    f.attackBegan(c, m.fight!.eyes);
    if (c != null) m.fight!.playOnUpperOf(m.session, c, f);
    return const [];
  },
  // The clip of a hit plays by a controller for some seconds, on the upper body
  // alone with the last argument.
  'Flinch': (v) {
    final fight = m.fight, f = fight?.enemies.of(v.agent(0));
    final c = m.controllerOf(v.chore(1));
    if (fight == null || f == null || c == null) return const [];
    c.ownSoundVolume = fight.values.impact.hurt;
    final stop = fight.values.sword.stop;
    f.flinch(c, math.max(stop, math.min(0.8, fight.openings.left(f))));
    if (v[2] == true) {
      fight.playOnUpperOf(m.session, c, f);
    } else if (f.values.flat) {
      fight.parts.play(m.session, c, f.agent, legs: true);
    }
    return const [];
  },
  // The factor of the harm of an enemy's blow to the player.
  'Harm': (v) {
    final f = m.fight, by = f?.enemies.of(v.agent(0));
    final part = by?.fuse?.part ?? 1.0;
    return [(f?.harm ?? 1.0) * (by?.values.harm ?? 1.0) * part];
  },
  'Swing': (v) {
    m.fight?.press();
    return const [];
  },
  // Whether the dialog of the second argument begins a fight that needs a
  // checkpoint in the scene of the agent.
  'Saves': (v) {
    final a = v.agent(0), node = v.text(1) ?? '';
    return [a != null && node.isNotEmpty && m.placeOf(a)?.place.node == node];
  },
  // The points that a whole swing takes, or those of the game's weapon.
  'Points': (v) {
    final own = m.fight?.values.sword.points ?? 0;
    return [own > 0 ? own : v.number(0) ?? 1.0];
  },
  // The enemies that have to die, 0 where the game counts them, the dialog that
  // runs then and how many of its runs pass unseen before.
  'Goal': (v) {
    final f = m.fight, k = f?.values.place.goal;
    return [
      (f?.stage.goal ?? 0).toDouble(),
      k?.runs ?? '',
      (k?.passes ?? 0).toDouble(),
    ];
  },
  // The dialog that runs as the player loses the fight.
  'Lost': (v) => [m.fight?.name ?? ''],
  'CanBeHurt': (v) => [m.fight?.canBeHurt ?? true],
  // Notes a hit on the player. False in the time without harm.
  'Struck': (v) => [m.fight?.struck(v.agent(0)) ?? true],
  // Lets a chore that plays reach the player's upper body alone.
  'Upper': (v) {
    final c = m.controllerOf(v.chore(0));
    if (c != null) m.fight?.playOnUpper(m.session, c);
    return const [];
  },
  // The functions of the scripts that the mod starts.
  'OnHit': _hook((f) => m.onHit = f),
  'OnAttack': _hook((f) => m.onAttack = f),
  'OnReach': _hook((f) => m.onReach = f),
  'OnMore': _hook((f) => m.onMore = f),
  'OnClear': _hook((f) => m.onClear = f),
  'OnOpen': _hook((f) => m.onOpen = f),
  'OnBurst': _hook((f) => m.onBurst = f),
};

// alloc-setup: once per Lua state
ScriptFunction _hook(void Function(ScriptCallback? f) set) => (v) {
  set(v.function(0));
  return const [];
};
