// A light that a script made for a fight.
import 'package:lectern_mod/game.dart' show Agent, Property;

/// The keys of a light in each season.
typedef _LightKeys = ({
  Property on,
  Property colour,
  Property strength,
  Property reach,
});
const _LightKeys _first = (
  on: Property('Light Turned On'),
  colour: Property('Light Color'),
  strength: Property('Light Intensity'),
  reach: Property('Light Max Distance'),
);
const _LightKeys _second = (
  on: Property('EnvLight - Enabled'),
  colour: Property('EnvLight - Color'),
  strength: Property('EnvLight - Intensity'),
  reach: Property('EnvLight - Radius'),
);
const _whole = Property('Light Min Distance');

/// The light [agent].
final class Lamp {
  Lamp(this.agent);
  final Agent agent;
  bool _on = false;

  /// The keys of its season, once it shines.
  _LightKeys? _own;

  /// Shines with the colour [c] and the [strength] up to the distance [reach],
  /// whole up to [whole]. It is off without a strength.
  void shine(
    List<double> c,
    double strength,
    double reach, {
    double whole = 0,
  }) {
    final a = agent, on = strength > 0;
    if (!on && !_on) return;
    _on = on;
    final own = _own ??= a.value(_second.strength) != null ? _second : _first;
    a.setFlag(own.on, on);
    if (!on) return a.setNumber(own.strength, 0);
    a
      ..setColour(own.colour, c[0], c[1], c[2])
      ..setNumber(own.strength, strength)
      ..setNumber(own.reach, reach);
    if (identical(own, _first)) a.setNumber(_whole, whole);
  }
}
