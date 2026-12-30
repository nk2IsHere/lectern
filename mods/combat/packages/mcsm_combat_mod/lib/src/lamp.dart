// A light that a script made for a fight.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';

import 'bridge.dart';
import 'float_key.dart';

/// The keys of a light in each season.
final _keys = [
  for (final p in const ['Light', 'EnvLight -'])
    (
      on: symbolOfLua(p == 'Light' ? 'Light Turned On' : 'EnvLight - Enabled'),
      colour: symbolOfLua('$p Color'),
      strength: symbolOfLua('$p Intensity'),
      reach: symbolOfLua(
        p == 'Light' ? 'Light Max Distance' : 'EnvLight - Radius',
      ),
    ),
];
final _whole = symbolOfLua('Light Min Distance');
final _baked = symbolOfLua('Dynamic on LightMap');
final _lamp = symbolOfLua('Light Look Lamp');
final _groups = symbolOfLua('Light Groups');

/// The parts of the names of lights that light the sky or a page.
const _above = ['sky', 'moon', 'star', 'cloud', 'logo', 'ui_', 'lens'];

/// The light [agent].
final class Lamp {
  Lamp(this.agent);
  final Agent agent;
  bool _on = false;

  // alloc-cold: once per light and fight
  /// Lets it reach all that the lights in the scene of [player] reach. A group of
  /// the first season has its own lights.
  void joins(GameSession s, Agent player) {
    final all = <String, Object?>{};
    var type = '';
    for (final o in player.scene.handles) {
      final name = o.nameLower;
      if (!name.contains('light_') || _above.any(name.contains)) continue;
      final v = s.propsOf(o.live).get(_groups);
      if (v?.value case final List groups) {
        type = v!.type;
        for (final g in groups) {
          all['$g'] = g;
        }
      }
    }
    if (type.isEmpty) return;
    s.runtime.agentTransientSet(agent.name, entry: agent.data)
      ..setLocal(_groups, type, [...all.values])
      ..setLocal(_baked, 'bool', true)
      ..setLocal(_lamp, 'bool', true)
      ..setLocal(_keys.first.on, 'bool', false);
  }

  /// Shines with the colour [c] and the [strength] up to the distance [reach],
  /// whole up to [whole]. It is off without a strength.
  void shine(
    GameSession s,
    List<double> c,
    double strength,
    double reach, {
    double whole = 0,
  }) {
    final a = agent, on = strength > 0;
    if (!a.alive || !on && !_on) return;
    _on = on;
    final p = s.runtime.agentTransientSet(a.name, entry: a.data);
    final own = s.propsOf(a.live).has(_keys.last.strength)
        ? _keys.last
        : _keys.first;
    p.setLocal(own.on, 'bool', on);
    if (!on) return setFloat(s, a, own.strength, 0);
    // alloc: the frames in which it shines
    p.setLocal(own.colour, 'Color', [c[0], c[1], c[2], 1.0]);
    setFloat(s, a, own.strength, strength);
    setFloat(s, a, own.reach, reach);
    if (identical(own, _keys.first)) setFloat(s, a, _whole, whole);
  }
}
