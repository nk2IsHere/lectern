// The values of the look for one scene, its mood, read from the files of the
// mod's folder look/moods/ and its look/scenes.yml.
import 'package:mcsm_look/mcsm_look.dart' show LookGrade;
import 'package:yaml/yaml.dart';

import 'bounce_values.dart';
import 'fog_values.dart';
import 'sky_values.dart';

/// The values of the look for a scene. A new object changes nothing.
class VibrantValues {
  double strength = 0, threshold = 1, knee = 0, glow = 0;

  /// How much brighter a glowing surface gets itself, 0 for its own colour.
  double core = 0;
  double bright = 0, bloomHighlights = 0;
  double sun = 1, lamps = 1, emissive = 1, sky = 1, gleam = 1;
  double bloomFrom = 2, through = 1, reflectance = 0.04;
  double skyline = 0, relief = 1, occlusion = 1;
  double skinShade = 0.35, skinLevels = 2, skinOcclusion = 1, faces = 1;
  double blocks = 1, faceBlocks = 0, rig = 1;
  List<double> sunTint = const [1, 1, 1];
  double sunHeight = 0, sunTurn = 0;
  List<double> ambient = const [1, 1, 1], zenith = const [1, 1, 1];
  List<double> water = const [1, 1, 1];
  double waterDepth = 1, causticsBelow = 0;
  double caustics = 1, causticCells = 2, causticSpeed = 1;
  List<double> horizon = const [1, 1, 1], ground = const [0.5, 0.5, 0.5];

  /// The style of the sun's shadows, `soft`, `crisp` or `blocky`.
  String shadowStyle = 'soft';
  double shadowContrast = 1, shadowTexels = 16;

  /// The light that takes the place of a baked one, null without a sun.
  List<double>? relitSun, relitToward;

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
  double relitRich = 1, relitOwnHue = 0;
  double relitMost = 1, relitLeaves = 2.5, relitTint = 0;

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

  /// Reads the values of [scene] with [read], which returns the text of a
  /// file of the look's folder. They are the ones of `moods/default.yml`,
  /// then of the scene's mood and then the scene's own of `scenes.yml`, after
  /// those of the scene that its `like` names. The
  /// bounce light has its defaults and its scenes in `bounce.yml` too. A
  /// scene without a mood has `baked_light` when [displayValues] is true.
  /// Throws a [FormatException] for a file of another form.
  factory VibrantValues.read(
    String Function(String file) read,
    String scene, {
    required bool displayValues,
  }) {
    final scenes = _map(read(scenesFile), scenesFile);
    final own = _entry(scenes, scene);
    // A recap has the values of the place that it shows.
    final place = own?['like'];
    final like = place == null ? null : _entry(scenes, '$place');
    if (place != null && like == null) {
      throw FormatException('$scenesFile: $scene is like $place, no scene.');
    }
    final mood =
        own?['mood'] ?? like?['mood'] ?? (displayValues ? 'baked_light' : null);
    final out = VibrantValues();
    final light = _map(read(bounceFile), bounceFile);
    out._apply(_section(light, 'defaults'), '$bounceFile: defaults');
    for (final m in ['default', ?mood]) {
      final file = 'moods/$m.yml';
      out._apply(_map(read(file), file), file);
    }
    final lit = _section(light, 'scenes');
    out._apply(_section(lit, scene), bounceFile, scene);
    for (final values in [?like, ?own]) {
      final sections = {...values}
        ..remove('mood')
        ..remove('like');
      out._apply(sections, scenesFile, scene);
    }
    return out;
  }

  /// The values of [scene] in the file of the scenes, or null.
  static Map<Object?, Object?>? _entry(
    Map<Object?, Object?> scenes,
    String scene,
  ) {
    final name = scene.toLowerCase();
    Object? own;
    for (final MapEntry(:key, :value) in scenes.entries) {
      if ('$key'.toLowerCase() == name) own = value;
    }
    return own is Map?
        ? own
        : throw FormatException('$scenesFile: $scene is not a map.');
  }

  /// The file that names the mood of each scene.
  static const scenesFile = 'scenes.yml';

  /// The file of the bounce light's defaults and of its scenes.
  static const bounceFile = 'bounce.yml';

  static Map<Object?, Object?> _section(
    Map<Object?, Object?> of,
    String name,
  ) => switch (of[name]) {
    final Map m => m,
    null => const {},
    _ => throw FormatException('$bounceFile: $name is not a map.'),
  };

  static Map<Object?, Object?> _map(String yaml, String file) =>
      switch (loadYaml(yaml)) {
        final Map m => m,
        null => const {},
        _ => throw FormatException('$file is not a map of sections.'),
      };

  VibrantValues();

  void _apply(Map<Object?, Object?> sections, String file, [String? scene]) {
    final where = scene == null ? file : '$file: $scene';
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
        relitSun = tint();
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
      case 'relight.faces_tint':
        relitTint = number().clamp(0, 1);
      case 'relight.warmth':
        relitWarmth = number().clamp(0, 2);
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
