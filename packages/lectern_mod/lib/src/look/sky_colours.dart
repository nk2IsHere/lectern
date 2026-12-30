import 'package:prismarine_frame/prismarine_frame.dart' show FrameRole;

/// The sky of a scene in a look. The colours are linear light before the
/// camera's exposure.
final class SkyColours {
  const SkyColours({
    required this.zenith,
    required this.horizon,
    required this.blend,
    required this.share,
    this.warm = const [0, 0, 0],
    this.warmShare = 0,
    this.warmPower = 1,
    this.warmHeight = 0.2,
    this.haze = 0,
    this.hazeFrom = 0,
    this.halo = const [0, 0, 0],
    this.haloStrength = 0,
    this.haloSize = 1,
    this.disc = const [1, 1, 1],
    this.stars = 1,
    this.clouds = false,
    this.cloudSun = const [1, 1, 1],
    this.cloudShade = const [1, 1, 1],
    this.scene = '',
    this.sceneLight = 0,
  });

  /// The block with the rows of the frame's sky, which Lectern gives.
  static final role = FrameRole('LookSky');

  /// The colours above and at the horizon, the power of the way between them
  /// and the share of the shipped dome that they replace.
  final List<double> zenith, horizon;
  final double blend, share;

  /// The colour around the sun at the horizon with its share, the power of its
  /// width and its height.
  final List<double> warm;
  final double warmShare, warmPower, warmHeight;

  /// The share by which things far away take the colour of the sky and the
  /// distance at which that begins.
  final double haze, hazeFrom;

  /// The light around the disc.
  final List<double> halo;
  final double haloStrength, haloSize;

  /// The factors of the disc and of the stars. A disc of zeros is none.
  final List<double> disc;
  final double stars;

  /// Whether the look draws the clouds, with their colours in the sun and in
  /// the shade.
  final bool clouds;
  final List<double> cloudSun, cloudShade;

  /// The scene that the sky is for. The light that it has on its own dome dims
  /// or brightens this one.
  final String scene;

  /// The brightness of that light for which this sky was made, or 0 for the one
  /// at the scene's opening.
  final double sceneLight;
}
