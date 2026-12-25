// The haze of the distance and the fog in one full-screen draw over the scene.
// A scene of display values turns into linear light in the same draw.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'fog_values.dart';
import 'vibrant_fog.dart';
import 'vibrant_sky.dart';

/// The passes of the air in one builder. They run before the blended surfaces
/// and the particles draw, which take the fog at their own depth.
class VibrantAir {
  final _fog = VibrantFog();
  final _sky = VibrantSky();
  final _blocks = <String, Uint8List>{};
  final _textures = <String, TextureRef>{};

  /// The programs by whether the scene has a haze, a fog and display values,
  /// as bits from the lowest up.
  static const _programs = [
    '', 'Vibrant/air_haze.frag', //
    'Vibrant/air_fog.frag', 'Vibrant/air_haze_fog.frag',
    'Vibrant/light.frag', 'Vibrant/light_haze.frag',
    'Vibrant/light_fog.frag', 'Vibrant/light_haze_fog.frag',
  ];

  /// The scene's colour in linear light, for a scene of display values.
  static const light = 'light';

  /// Takes the player's options [prefs].
  void optionsChanged(Map<String, Object?> prefs) => _fog.optionsChanged(prefs);

  /// The block `Fog` of this frame, or null in a frame without the fog.
  Uint8List? get fog => _laid;
  Uint8List? _laid;

  /// Starts a frame, which has no fog until [add].
  void begin() => _laid = null;

  /// The volume with the sum of the air of a frame with [fog].
  TargetTexture volumeOf(LookInputs f) => _fog.volumeOf(f);

  /// Whether the frames have the fog.
  bool get fogs => _fog.enabled;

  /// Lays the haze of the sky of [f]'s scene over the scene and the fog of
  /// [v] over both, with the factors [tint] of the light from all sides in the
  /// air. A scene of display values is in linear light from then on.
  void add(LookInputs f, FogValues v, [List<double> tint = const [1, 1, 1]]) {
    _laid = null;
    final scene = f[FrameInput.sceneColour];
    if (scene is! TargetTexture) return;
    final turns = f.displayValues;
    final target = turns
        ? f.takeLinear(f.target(light, f.width, f.height, _format))
        : scene;
    final fog = _laid = _fog.add(f, v, tint), hazes = _sky.hazes(f);
    final program =
        _programs[(hazes ? 1 : 0) | (fog != null ? 2 : 0) | (turns ? 4 : 0)];
    if (program.isEmpty) return;
    _blocks.clear();
    _textures.clear();
    if (fog != null) {
      _blocks['Fog'] = fog;
      _textures['integrated'] = _fog.volumeOf(f);
    } else if (hazes) {
      _blocks['Sky'] = _sky.blockOf(f);
    }
    if (hazes) _blocks['LookSky'] = SkyPaint.role.block;
    if (hazes || fog != null) _textures['depth'] = f[FrameInput.depth]!;
    if (turns) _textures['source'] = scene;
    f.draw(
      'air',
      program,
      target: target,
      blocks: _blocks,
      textures: _textures,
      over: !turns,
    );
  }

  static const _format = 'R16G16B16A16_FLOAT';
}
