// The armour of an enemy. A blade bounces off it until a hit from above, a parry
// or a blast breaks it.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blast.dart' show BlastValues;
import 'bridge.dart';
import 'impact.dart' show SoundPick;
import 'shown.dart';
import 'values.dart';

/// The values of an armour.
final class ArmourValues {
  ArmourValues(ValueMap v)
    : shows = v.texts('shows'),
      hides = v.texts('hides'),
      texture = v.text('texture'),
      head = v.numbers('head', const [0, 0, 0]),
      push = v.number('push', 0.25),
      hint = v.text('hint'),
      holds = SoundPick.list(v, 'holds'),
      breaks = SoundPick.list(v, 'breaks'),
      pieces = BlastValues(v.part('pieces')),
      tint = v.numbers('tint', const [1, 1, 1]) {
    v.check();
  }

  /// The meshes of the player's own model that are the armour, the texture on
  /// them and the meshes of the enemy in whose place they are.
  final List<String> shows, hides;
  final String texture;

  /// The place of the joint of the head in the model. A mesh that the model of
  /// an episode does not have is a thing on this joint, such as a helmet.
  final List<double> head;

  /// The way by which a blade pushes one whose armour holds.
  final double push;

  /// The hint that comes with the first blade that bounces off, or empty.
  final String hint;

  /// The sounds of a blade that bounces off and those as the armour breaks.
  final List<SoundPick> holds, breaks;

  /// The pieces into which it breaks, `earth` with its values, and their colour.
  final BlastValues pieces;
  final List<double> tint;

  bool get isEmpty => shows.isEmpty;
}

/// The armour of one enemy.
final class Armour {
  Armour(this.values);
  final ArmourValues values;

  /// Whether it is whole.
  bool isWhole = true;

  /// The agents that show it. The first one is in the pose of the enemy.
  final _suit = <Agent>[];

  late final _hides = [
    for (final n in values.hides) symbolOfLua('Mesh $n - Visible'),
  ];

  // alloc-cold: once per enemy with an armour
  /// Puts the armour [parts] on the enemy [of].
  void wear(GameSession s, List<Agent> parts, Agent of) {
    final [x, y, z] = values.head;
    _suit
      ..clear()
      ..addAll(parts);
    isWhole = true;
    for (final (i, a) in parts.indexed) {
      show(s, a, true);
      if (i > 0) a.setLocal(-x, -y, -z, 0, 0, 0, 1);
    }
    _bare(s, of, false);
  }

  // alloc-cold: once per enemy with an armour
  /// The armour breaks, and the enemy is one without it.
  void breaks(GameSession s, Agent of) {
    isWhole = false;
    for (final a in _suit) {
      show(s, a, false);
    }
    _suit.clear();
    _bare(s, of, true);
  }

  /// Shows the body below the armour, or hides it without [on].
  void _bare(GameSession s, Agent of, bool on) {
    if (!of.alive) return;
    final p = s.runtime.agentTransientSet(of.name, entry: of.data);
    for (final key in _hides) {
      on ? p.remove(key) : p.setLocal(key, 'bool', false);
    }
  }

  void snapWrite(SnapWriter w) => w
    ..boolean(isWhole)
    ..list(_suit, w.ref);

  void snapRead(SnapReader r) {
    isWhole = r.boolean();
    r.listInto(_suit, r.ref<Agent>);
  }
}
