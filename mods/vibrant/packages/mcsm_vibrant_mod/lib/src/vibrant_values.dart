// The values of the look for one scene, its mood, read from the files of the
// mod's folder look/moods/ and its look/scenes.yml.
import 'package:mcsm_look/mcsm_look.dart' show LookGrade;

import 'bounce_values.dart';
import 'fog_values.dart';
import 'look_layers.dart';
import 'sky_values.dart';
import 'weather_values.dart';

/// The values of the look for a scene. A new object changes nothing.
class VibrantValues {
  double strength = 0, threshold = 1, knee = 0, glow = 0;

  /// How much brighter a glowing surface gets itself, 0 for its own colour.
  double core = 0;

  /// The share of the light of [core] over the white of the screen that turns
  /// a coloured glow and its halo white.
  double white = 0;
  double bright = 0, bloomHighlights = 0;

  /// The square cells of the bloom down the height of the frame, 0 for a smooth
  /// one.
  double bloomCells = 0;
  double sun = 1, lamps = 1, emissive = 1, sky = 1, gleam = 1;
  double bloomFrom = 2, through = 1, reflectance = 0.04;
  double skyline = 0, relief = 1, occlusion = 1;
  double skinShade = 0.35, skinLevels = 2, skinOcclusion = 1, faces = 1;
  double blocks = 1, faceBlocks = 0, rig = 1;
  List<double> sunTint = const [1, 1, 1];
  List<double>? lampsTint;
  double sunHeight = 0, sunTurn = 0;
  List<double> ambient = const [1, 1, 1], zenith = const [1, 1, 1];
  List<double> water = const [1, 1, 1];
  double waterDepth = 1, causticsBelow = 0;
  double caustics = 1, causticCells = 2, causticSpeed = 1;
  List<double> horizon = const [1, 1, 1], ground = const [0.5, 0.5, 0.5];

  /// The style of the sun's shadows, `soft`, `crisp` or `blocky`.
  String shadowStyle = 'soft';
  double shadowContrast = 1, shadowTexels = 16;

  /// The squares of the light of lamps along a block, 0 for a smooth light.
  double lampCells = 0;

  /// The step between two levels of that light in stops, 0 for an even one.
  double lampStep = 0;

  /// The light that takes the place of a baked one, null without a sun.
  List<double>? relitSun, relitToward;

  /// Whether [relitToward] was found for the scene or its shot. The one of a
  /// mood gives the height alone, as the baked light of a scene comes from the
  /// side of its own sun.
  bool towardOfScene = false;

  /// The light of the sky from above and from the horizon. A sky of the look
  /// gives it its hues.
  List<double> relitZenith = const [0.2, 0.25, 0.4];
  List<double> relitHorizon = const [0.3, 0.3, 0.35];
  List<double> relitGround = const [0.08, 0.08, 0.05];
  double relitShade = 0.25, relitBounce = 0.5, relitLamps = 1, relitFaces = 0;
  double relitWarmth = 0.5,
      relitReach = 1,
      relitHue = 0.2,
      relitMist = 0,
      relitMistShare = 1;
  double relitRich = 1, relitOwnHue = 0, relitWater = 1;

  /// The factors of the colour of every glowing block.
  List<double> relitBlocksTint = const [1, 1, 1];
  double relitMost = 1, relitLeaves = 2.5, relitTint = 0;

  /// The factor of the sky's light on characters in a scene with baked light.
  double relitFaceShade = 0;

  /// The least light of a place in the baked map as a share of the open shade.
  double relitUnlit = 0;

  /// The direction towards the light of the characters' shadows, or null for
  /// the light that shows them, and the share of a lamp that they take.
  List<double>? relitKey;
  double cast = 0.7;
  double compensation = 0, key = 0, adaptation = 0, lowest = 0, highest = 0;
  double brighter = 0, darker = 0;

  /// The values of [grade].
  double gradeShare = 0, contrast = 1, saturation = 1, shoulder = 0.5;
  List<double> lift = const [0, 0, 0];

  final fog = FogValues();
  final skyPaint = SkyValues();
  final bounce = BounceValues();
  final weather = WeatherValues();

  /// Reads the values of [scene] with [read], which returns the text of a
  /// file of the look's folder, and with the text [edits] of the editor over
  /// them. [LookLayers.read] has their order. A scene without a mood has
  /// `baked_light` when [displayValues] is true. Throws a [FormatException] for
  /// a file of another form.
  factory VibrantValues.read(
    String Function(String file) read,
    String scene, {
    required bool displayValues,
    String? edits,
  }) {
    final out = VibrantValues();
    for (final layer in LookLayers.read(
      read,
      scene,
      displayValues: displayValues,
      edits: edits,
    ).layers) {
      out._apply(layer.values, layer.where);
      if (layer.kind case LookLayerKind.scene || LookLayerKind.shot) {
        if (layer.values['relight'] case final Map<Object?, Object?> relight) {
          out.towardOfScene |= relight.containsKey('toward');
        }
      }
    }
    return out;
  }

  VibrantValues();

  void _apply(Map<Object?, Object?> sections, String where) {
    for (final MapEntry(key: section, value: values) in sections.entries) {
      if (values is! Map) {
        throw FormatException('$where: $section is not a map.');
      }
      if (section == 'bounce') {
        bounce.apply(values, '$where: bounce');
        continue;
      }
      for (final MapEntry(:key, :value) in values.entries) {
        _set('$section.$key', value, '$where: $section.$key');
      }
    }
  }

  void _set(String name, Object? value, String where) {
    double number() => value is num
        ? value.toDouble()
        : throw FormatException('$where is not a number.');
    List<double> tint() =>
        value is List && value.length == 3 && value.every((v) => v is num)
        ? [for (final v in value) (v as num).toDouble()]
        : throw FormatException('$where is not three numbers.');
    switch (name) {
      case 'bloom.bright':
        bright = number();
      case 'bloom.highlights':
        bloomHighlights = number();
      case 'light.sun':
        sun = number();
      case 'light.sun_tint':
        sunTint = tint();
      case 'light.sun_height':
        sunHeight = number().clamp(0, 90);
      case 'light.sun_turn':
        sunTurn = number();
      case 'light.rig':
        rig = number();
      case 'light.lamps':
        lamps = number();
      case 'light.lamps_tint':
        lampsTint = tint();
      case 'light.emissive':
        emissive = number();
      case 'light.sky':
        sky = number();
      case 'light.highlights':
        gleam = number();
      case 'light.bloom_from':
        bloomFrom = number();
      case 'light.through':
        through = number();
      case 'light.reflectance':
        reflectance = number();
      case 'light.occlusion':
        occlusion = number();
      case 'light.skyline':
        skyline = number();
      case 'light.relief':
        relief = number();
      case 'light.ambient':
        ambient = tint();
      case 'light.zenith':
        zenith = tint();
      case 'light.horizon':
        horizon = tint();
      case 'light.ground':
        ground = tint();
      case 'water.tint':
        water = tint();
      case 'water.depth':
        waterDepth = number();
      case 'water.caustics':
        caustics = number();
      case 'water.caustic_cells':
        causticCells = number();
      case 'water.caustic_speed':
        causticSpeed = number();
      case 'water.caustics_below':
        causticsBelow = number();
      case 'relight.sun':
        // A scene can go back to the light that the game baked.
        relitSun = value == null ? null : tint();
      case 'relight.toward':
        relitToward = tint();
      case 'relight.key':
        relitKey = tint();
      case 'relight.zenith':
        relitZenith = tint();
      case 'relight.horizon':
        relitHorizon = tint();
      case 'relight.ground':
        relitGround = tint();
      case 'relight.shade':
        relitShade = number().clamp(0.001, 10);
      case 'relight.bounce':
        relitBounce = number().clamp(0, 1);
      case 'relight.most':
        relitMost = number().clamp(0, 10);
      case 'relight.leaves':
        relitLeaves = number().clamp(0.01, 100);
      case 'relight.unlit':
        relitUnlit = number().clamp(0, 0.99);
      case 'relight.faces_shade':
        relitFaceShade = number().clamp(0, 10);
      case 'relight.faces_tint':
        relitTint = number().clamp(0, 1);
      case 'relight.warmth':
        relitWarmth = number().clamp(0, 2);
      case 'relight.blocks_tint':
        relitBlocksTint = tint();
      case 'relight.reach':
        relitReach = number().clamp(0.1, 4);
      case 'relight.lamp_hue':
        relitHue = number().clamp(-1, 1);
      case 'relight.mist':
        relitMist = number().clamp(0, 1);
      case 'relight.mist_share':
        relitMistShare = number().clamp(0, 1);
      case 'relight.rich':
        relitRich = number().clamp(0, 4);
      case 'relight.own_hue':
        relitOwnHue = number().clamp(0, 1);
      case 'relight.water':
        relitWater = number().clamp(0, 8);
      case 'relight.lamps':
        relitLamps = number().clamp(0, 10);
      case 'relight.faces':
        relitFaces = number().clamp(0, 1);
      case 'shadow.style':
        shadowStyle = const {'soft', 'crisp', 'blocky'}.contains(value)
            ? '$value'
            : throw FormatException('$where is not soft, crisp or blocky.');
      case 'shadow.contrast':
        shadowContrast = number();
      case 'shadow.cast':
        cast = number().clamp(0, 1);
      case 'shadow.skin':
        skinShade = number().clamp(0, 1);
      case 'shadow.skin_levels':
        skinLevels = number().clamp(0, 8);
      case 'light.skin_occlusion':
        skinOcclusion = number().clamp(0, 4);
      case 'light.blocks':
        blocks = number().clamp(0, 10);
      case 'light.faces_blocks':
        faceBlocks = number().clamp(0, 1);
      case 'light.faces':
        faces = number().clamp(0, 2);
      case 'light.lamp_step':
        lampStep = number().clamp(0, 0.99);
      case 'light.lamp_cells':
        lampCells = number().clamp(0, 16);
      case 'shadow.texels':
        shadowTexels = number();
      case 'bloom.strength':
        strength = number();
      case 'bloom.threshold':
        threshold = number();
      case 'bloom.knee':
        knee = number();
      case 'bloom.glow':
        glow = number();
      case 'bloom.cells':
        bloomCells = number().clamp(0, 540);
      case 'bloom.white':
        white = number().clamp(0, 1);
      case 'bloom.core':
        core = number().clamp(0, 32);
      case 'exposure.compensation':
        compensation = number();
      case 'exposure.key':
        key = number();
      case 'exposure.adaptation':
        adaptation = number();
      case 'exposure.lowest':
        lowest = number();
      case 'exposure.highest':
        highest = number();
      case 'exposure.brighter':
        brighter = number();
      case 'exposure.darker':
        darker = number();
      case 'grade.share':
        gradeShare = number().clamp(0, 1);
      case 'grade.contrast':
        contrast = number().clamp(0.5, 2);
      case 'grade.saturation':
        saturation = number().clamp(0, 2);
      case 'grade.shoulder':
        shoulder = number().clamp(0.05, 0.95);
      case 'grade.lift':
        lift = tint();
      default:
        if (name.startsWith('fog.')) {
          final key = name.substring(4);
          final known = value is List
              ? fog.setVector(key, tint())
              : fog.set(key, number());
          if (known) return;
        }
        if (name.startsWith('sky.')) {
          final key = name.substring(4);
          final known = value is List
              ? skyPaint.setColour(key, tint())
              : skyPaint.set(key, number());
          if (known) return;
        }
        if (name.startsWith('weather.')) {
          final key = name.substring(8);
          final known = value is List
              ? weather.setColour(key, tint())
              : weather.set(key, number());
          if (known) return;
        }
        throw FormatException('$where is no value of the look.');
    }
  }

  /// The look's grading, or null for the scene's own alone.
  late final LookGrade? grade = gradeShare > 0
      ? LookGrade(
          share: gradeShare,
          contrast: contrast,
          saturation: saturation,
          shoulder: shoulder,
          lift: lift,
        )
      : null;
}
