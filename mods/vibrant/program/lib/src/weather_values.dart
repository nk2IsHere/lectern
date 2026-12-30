// The values of the particles in the air of one scene, the section `weather`
// of the mod's look/scenes.yml.

/// The values of the weather. A new object has none.
class WeatherValues {
  /// The share of the most particles of a kind that the air holds, up to 1.
  double embers = 0, dust = 0, rain = 0;

  /// The light of the particles in linear light before the camera's exposure.
  /// Embers glow with theirs.
  List<double> embersColour = const [3, 0.9, 0.15];
  List<double> dustColour = const [0.1, 0.1, 0.1];
  List<double> rainColour = const [0.3, 0.35, 0.45];

  /// The mean side of an ember and of a flake and the length of a streak of
  /// rain in metres.
  double embersSize = 0.06, dustSize = 0.05, rainLength = 0.7;

  /// The metres per second by which embers rise and dust falls. Dust with a
  /// negative one rises.
  double embersRise = 1.1, dustFall = 0.25;

  /// The speed of the wind in metres per second and the degrees around the
  /// world's upward axis towards which it blows, 0 along z and 90 along x.
  double windSpeed = 0, windDirection = 0;

  /// How much the wind swells and calms. At 1 it goes from none to twice its
  /// speed.
  double gusts = 0;

  /// Whether the air holds any particle.
  bool get any => embers > 0 || dust > 0 || rain > 0;

  /// Sets the value [name] of the section. Returns false for a name that the
  /// section does not have.
  bool set(String name, double value) {
    switch (name) {
      case 'embers':
        embers = value.clamp(0, 1);
      case 'embers_size':
        embersSize = value.clamp(0.01, 0.5);
      case 'embers_rise':
        embersRise = value.clamp(-5, 5);
      case 'dust_fall':
        dustFall = value.clamp(-5, 5);
      case 'dust':
        dust = value.clamp(0, 1);
      case 'dust_size':
        dustSize = value.clamp(0.01, 0.5);
      case 'rain':
        rain = value.clamp(0, 1);
      case 'rain_length':
        rainLength = value.clamp(0.1, 3);
      case 'wind_speed':
        windSpeed = value.clamp(0, 30);
      case 'wind_direction':
        windDirection = value % 360;
      case 'gusts':
        gusts = value.clamp(0, 1);
      default:
        return false;
    }
    return true;
  }

  /// Sets the value [name] of the section to a colour. Returns false for a name
  /// that the section does not have as one.
  bool setColour(String name, List<double> value) {
    switch (name) {
      case 'embers_colour':
        embersColour = value;
      case 'dust_colour':
        dustColour = value;
      case 'rain_colour':
        rainColour = value;
      default:
        return false;
    }
    return true;
  }
}
