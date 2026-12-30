// The values of the look per material, read from the mod's
// look/materials.yml, and the light per scene of its look/scenes.yml.
import 'dart:math' as math;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:yaml/yaml.dart';

import 'vibrant_values.dart';

/// The reader of the look's materials, by the name of the base texture.
abstract final class MaterialTable {
  // alloc-cold: once per change of an option.
  /// Reads the values from the text [yaml] of `materials.yml`. Throws a
  /// [FormatException] that names the place of a wrong value.
  static SurfaceTable read(String yaml) {
    final doc = loadYaml(yaml);
    if (doc is! Map) {
      throw const FormatException('materials.yml is not a map of sections.');
    }
    final own = switch (doc['fallback']) {
      final Map<Object?, Object?> m => m,
      _ => throw const FormatException('materials.yml has no fallback.'),
    };
    final list = doc['materials'];
    if (list is! List) {
      throw const FormatException('materials.yml: materials is not a list.');
    }
    final meshes = switch (doc['meshes']) {
      null => const <Object?>[],
      final List<Object?> l => l,
      _ => throw const FormatException('materials.yml: meshes is not a list.'),
    };
    return SurfaceTable(
      fallback: _values(const {}, own, where: 'fallback'),
      materials: [
        for (final (i, e) in list.indexed)
          if (e case {'match': final List<Object?> patterns})
            (
              [for (final p in patterns) '$p'],
              _values(own, e, where: 'entry ${i + 1}'),
            )
          else
            throw FormatException(
              'materials.yml: entry ${i + 1} has no list of patterns in match.',
            ),
      ],
      meshes: [
        for (final (i, e) in meshes.indexed)
          if (e case {
            'match': final List<Object?> patterns,
            'lamp': final Map<Object?, Object?> lamp,
          })
            ([for (final p in patterns) '$p'], _lamp(lamp, 'mesh ${i + 1}'))
          else
            throw FormatException(
              'materials.yml: mesh ${i + 1} has no list of patterns in match '
              'or no lamp.',
            ),
      ],
    );
  }

  static const _numbersOf = {
    'metalness',
    'relief',
    'subsurface',
    'emissive',
    'from',
    'steps',
    'lamplight',
  };
  static const _others = {
    'match',
    'area',
    'roughness',
    'inverted',
    'glows',
    'light',
    'water',
    'glass',
    'lamp',
    'hidden',
    'mixed',
    'sky',
    'dust',
    'nearer',
    'lower',
  };

  // alloc-cold: once per entry of the file.
  static SurfaceValues _values(
    Map<Object?, Object?> fallback,
    Map<Object?, Object?> entry, {
    required String where,
  }) {
    for (final key in entry.keys) {
      if (!_numbersOf.contains(key) && !_others.contains(key)) {
        throw FormatException(
          'materials.yml: $key of $where is no value of a material.',
        );
      }
    }
    final v = {...fallback, ...entry};
    double number(String key) => switch (v[key]) {
      null => 0,
      final num n => n.toDouble(),
      _ => throw FormatException(
        'materials.yml: $key of $where is not a number.',
      ),
    };
    final (bright, dark) = switch (v['roughness']) {
      final num n => (n.toDouble(), n.toDouble()),
      [final num bright, final num dark] => (
        bright.toDouble(),
        dark.toDouble(),
      ),
      _ => throw FormatException(
        'materials.yml: roughness of $where is neither a number nor two.',
      ),
    };
    return SurfaceValues(
      listed: entry.containsKey('match'),
      shipped: v['light'] == 'shipped',
      glows: v['glows'] != false,
      inverted: v['inverted'] == true,
      metalness: number('metalness'),
      brightRoughness: bright,
      darkRoughness: dark,
      relief: number('relief'),
      subsurface: number('subsurface'),
      emissive: number('emissive'),
      emissiveFrom: number('from'),
      emissiveArea: switch (v['area']) {
        null => null,
        final List<Object?> a
            when a.length == 4 &&
                a.every((x) => x is num && x >= 0 && x <= 1) =>
          [for (final x in a) (x! as num).toDouble()],
        _ => throw FormatException(
          'materials.yml: area of $where is not four numbers from 0 to 1.',
        ),
      },
      water: switch (v['water']) {
        null => null,
        final Map<Object?, Object?> w => _water(w, where),
        _ => throw FormatException(
          'materials.yml: water of $where is not a map of values.',
        ),
      },
      glass: switch (v['glass']) {
        null => null,
        final Map<Object?, Object?> g => _glass(g, where),
        _ => throw FormatException(
          'materials.yml: glass of $where is not a map of values.',
        ),
      },
      steps: number('steps').round(),
      lamplight: v.containsKey('lamplight') ? number('lamplight') : 1,
      hidden: v['hidden'] == true,
      mixed: v['mixed'] == true,
      dust: v['dust'] == true,
      nearer: number('nearer'),
      lower: number('lower'),
      sky: switch (v['sky']) {
        null => SkyPart.none,
        final part => SkyPart.values.firstWhere(
          (p) => p != SkyPart.none && p.name == part,
          orElse: () => throw FormatException(
            'materials.yml: sky of $where is not dome, clouds, disc, stars '
            'or halo.',
          ),
        ),
      },
      lamp: switch (v['lamp']) {
        null => null,
        final Map<Object?, Object?> l => _lamp(l, where),
        _ => throw FormatException(
          'materials.yml: lamp of $where is not a map of values.',
        ),
      },
    );
  }

  /// Returns the read of a number of [map], the section [name] of an entry
  /// that may hold [keys].
  // alloc-cold: once per entry of the file.
  static double Function(String key, double missing) _reader(
    Map<Object?, Object?> map,
    String name,
    String where,
    Set<String> keys,
  ) {
    for (final key in map.keys) {
      if (!keys.contains(key)) {
        throw FormatException(
          'materials.yml: $name.$key of $where is no value of $name.',
        );
      }
    }
    return (key, missing) => switch (map[key]) {
      null => missing,
      final num n => n.toDouble(),
      _ => throw FormatException(
        'materials.yml: $name.$key of $where is not a number.',
      ),
    };
  }

  // alloc-cold: once per entry of the file.
  static GlassValues _glass(Map<Object?, Object?> g, String where) {
    const own = GlassValues();
    final of = _reader(g, 'glass', where, const {
      'reflectance',
      'refraction',
      'shadow',
    });
    return GlassValues(
      reflectance: of('reflectance', own.reflectance),
      refraction: of('refraction', own.refraction),
      shadow: of('shadow', own.shadow),
    );
  }

  // alloc-cold: once per entry of the file.
  static LampValues _lamp(Map<Object?, Object?> l, String where) {
    final colour = switch (l['colour']) {
      final List<Object?> c
          when c.length == 3 && c.every((x) => x is num && x >= 0 && x <= 1) =>
        [for (final x in c) (x! as num).toDouble()],
      _ => throw FormatException(
        'materials.yml: lamp.colour of $where is not three numbers from 0 '
        'to 1.',
      ),
    };
    final own = LampValues(colour: colour);
    final of = _reader(l, 'lamp', where, const {
      'colour',
      'strength',
      'reach',
      'at',
      'always',
      'beam',
      'glow',
    });
    return LampValues(
      colour: colour,
      strength: of('strength', own.strength),
      reach: of('reach', own.reach),
      always: l['always'] == true,
      beam: l['beam'] == true,
      glow: l['glow'] == true,
      at: l.containsKey('at') ? of('at', 0).clamp(0, 1).toDouble() : null,
    );
  }

  // alloc-cold: once per entry of the file.
  static WaterValues _water(Map<Object?, Object?> w, String where) {
    const own = WaterValues();
    final of = _reader(w, 'water', where, const {
      'depth',
      'waves',
      'scale',
      'refraction',
      'roughness',
      'texture',
      'deep',
      'glitter',
      'streams',
    });
    return WaterValues(
      depth: of('depth', own.depth),
      waves: of('waves', own.waves),
      scale: of('scale', own.scale),
      refraction: of('refraction', own.refraction),
      roughness: of('roughness', own.roughness),
      texture: of('texture', own.texture),
      deep: of('deep', own.deep),
      glitter: of('glitter', own.glitter),
      streams: w['streams'] == true,
    );
  }
}

/// Returns the light that the values [v] of a scene give its surfaces. The
/// mood's sky gives its hue to the light in the shade and to what a smooth
/// surface mirrors.
SurfaceLight surfaceLight(VibrantValues v) => _surfaceLight(v, v.skyPaint.tint);

SurfaceLight _surfaceLight(VibrantValues v, List<double> tint) => SurfaceLight()
  ..sun = v.sun
  ..sunTint = v.sunTint
  ..rig = v.rig
  ..sunHeight = v.sunHeight
  ..sunTurn = v.sunTurn
  ..lamps = v.lamps
  ..lampsTint = switch (v.lampsTint) {
    null => null,
    final t => [for (final c in t) math.sqrt(c < 0 ? 0 : c)],
  }
  ..ambient = [for (var i = 0; i < 3; i++) v.ambient[i] * tint[i]]
  ..emissive = v.emissive
  ..zenith = v.skyPaint.tinted(v.zenith, v.skyPaint.zenith, 1)
  ..horizon = v.skyPaint.tinted(v.horizon, v.skyPaint.around, 1)
  ..ground = v.ground
  ..sky = v.sky
  ..highlights = v.gleam
  ..bloomFrom = v.bloomFrom
  ..through = v.through
  ..reflectance = v.reflectance
  ..skyline = v.skyline
  ..occlusion = v.occlusion
  ..skinShade = v.skinShade
  ..skinLevels = v.skinLevels
  ..skinOcclusion = v.skinOcclusion
  ..faces = v.faces
  ..blocks = v.blocks
  ..faceBlocks = v.faceBlocks
  ..lampCells = v.lampCells
  ..lampStep = v.lampStep
  ..relief = v.relief
  ..edge = v.shadowStyle == 'soft' ? 1 : v.shadowContrast
  ..caustics = v.caustics
  ..causticCells = v.causticCells
  ..causticSpeed = v.causticSpeed
  ..causticsBelow = v.causticsBelow
  ..water = v.water
  ..waterDepth = v.waterDepth
  ..cells = v.shadowStyle == 'blocky' ? v.shadowTexels : 0;

// alloc-cold: a change of the scene or of an option.
/// Returns the light of [v] for a scene with baked light, or null for a mood
/// without a sun of its own.
BakedSceneLight? bakedSceneLight(VibrantValues v, {BounceLight? around}) =>
    switch (v.relitSun) {
      null => null,
      final sun => BakedSceneLight(
        sun: sun,
        toward: v.relitToward,
        sideOfScene: !v.towardOfScene,
        zenith: v.skyPaint.tinted(v.relitZenith, v.skyPaint.fromAbove, 1),
        horizon: v.skyPaint.tinted(v.relitHorizon, v.skyPaint.fromSides, 1),
        ground: v.relitGround,
        shade: v.relitShade,
        bounce: v.relitBounce,
        most: v.relitMost,
        lamps: v.relitLamps,
        faces: v.relitFaces,
        sky: v.sky,
        highlights: v.gleam,
        relief: v.relief,
        through: v.through,
        leafDepth: v.relitLeaves,
        unlit: v.relitUnlit,
        skinShade: v.skinShade,
        skinLevels: v.skinLevels,
        skinTint: v.relitTint,
        faceShade: v.relitFaceShade,
        blocks: v.blocks,
        blocksTint: v.relitBlocksTint,
        faceBlocks: v.faceBlocks,
        rig: v.rig,
        mist: v.relitMist,
        mistShare: v.relitMistShare,
        rich: v.relitRich,
        ownHue: v.relitOwnHue,
        waterGlow: v.relitWater,
        warmth: v.relitWarmth,
        reach: v.relitReach,
        lampHue: v.relitHue,
        cast: v.cast,
        occlusion: v.occlusion,
        skinOcclusion: v.skinOcclusion,
        key: v.relitKey,
        cells: v.shadowStyle == 'blocky' ? v.shadowTexels : 0,
        lampCells: v.lampCells,
        lampStep: v.lampStep,
        around: around,
        water: v.water,
        waterDepth: v.waterDepth,
        caustics: v.caustics,
        causticCells: v.causticCells,
        causticSpeed: v.causticSpeed,
      ),
    };
