// The values of the sky for one mood, the section `sky` of its file.

/// The values of the sky and of the far distance. A new object changes
/// nothing.
class SkyValues {
  /// The share of the painted sky that the colours above and at the horizon
  /// replace, and the height over the horizon in which they blend.
  double share = 0, blend = 0.25;
  List<double> zenith = const [0, 0, 0], horizon = const [0, 0, 0];

  /// The strength of the glow around the sun's disc, its colour and its
  /// size, where 1 reaches about 15 degrees.
  double halo = 0, haloSize = 1;
  List<double> haloColour = const [1, 1, 1];

  /// The share of the horizon's colour that a thing takes per 100 metres
  /// behind [hazeFrom].
  double haze = 0, hazeFrom = 40;

  /// Whether the sky's pass has work.
  bool get draws => share > 0 || halo > 0 || haze > 0;

  /// Sets the value [name] of the section to a number. Returns false for a
  /// name that the section does not have as one.
  bool set(String name, double value) {
    switch (name) {
      case 'share':
        share = value.clamp(0, 1);
      case 'blend':
        blend = value.clamp(0.01, 2);
      case 'halo':
        halo = value;
      case 'halo_size':
        haloSize = value.clamp(0.1, 10);
      case 'haze':
        haze = value.clamp(0, 1);
      case 'haze_from':
        hazeFrom = value < 0 ? 0 : value;
      default:
        return false;
    }
    return true;
  }

  /// Sets the value [name] of the section to a colour. Returns false for a
  /// name that the section does not have as one.
  bool setColour(String name, List<double> value) {
    switch (name) {
      case 'zenith':
        zenith = value;
      case 'horizon':
        horizon = value;
      case 'halo_colour':
        haloColour = value;
      default:
        return false;
    }
    return true;
  }
}
