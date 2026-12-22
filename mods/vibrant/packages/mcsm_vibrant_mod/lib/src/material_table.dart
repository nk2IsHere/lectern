// The values of the look per material, read from the mod's
// look/materials.yml, and the light per scene of its look/scenes.yml.
import 'package:mcsm_look/mcsm_look.dart';
import 'package:yaml/yaml.dart';

import 'vibrant_values.dart';

/// The surfaces of the look by the name of the base texture.
class MaterialTable extends SurfaceLook {
  MaterialTable._(this._fallback, this._entries, this._light);

  /// Reads the text [yaml] of a materials.yml. [light] gives the light of a
  /// scene. Throws a [FormatException] for a text of another form.
  factory MaterialTable.read(
    String yaml, {
    SurfaceLight Function(String scene)? light,
  }) {
    final doc = loadYaml(yaml);
    if (doc is! Map) {
      throw const FormatException('materials.yml is not a map of sections.');
    }
    final own = _numbers(doc['fallback'], 'fallback');
    final list = doc['materials'];
    if (list is! List) {
      throw const FormatException('materials.yml: materials is not a list.');
    }
    return MaterialTable._(_values(own, const {}, listed: false), [
      for (final (i, e) in list.indexed)
        if (e case {'match': final List patterns})
          (
            [for (final p in patterns) _pattern('$p')],
            _values(own, e.cast<String, Object?>(), listed: true, at: i),
          )
        else
          throw FormatException(
            'materials.yml: entry ${i + 1} has no list of patterns in match.',
          ),
    ], light ?? (_) => SurfaceLight());
  }

  final SurfaceValues _fallback;
  final List<(List<RegExp>, SurfaceValues)> _entries;
  final SurfaceLight Function(String scene) _light;
  final _byTexture = <String, SurfaceValues>{};

  @override
  SurfaceValues valuesOf(LookMaterial material) =>
      ofTexture(material.base?.stem ?? '');

  @override
  SurfaceLight lightOf(String scene) => _light(scene);

  /// Returns the values of the base texture [name].
  SurfaceValues ofTexture(String name) => _byTexture[name] ??= _find(name);

  // alloc-cold: once per texture.
  SurfaceValues _find(String name) {
    for (final (patterns, values) in _entries) {
      if (patterns.any((p) => p.hasMatch(name))) return values;
    }
    return _fallback;
  }

  static RegExp _pattern(String p) =>
      RegExp('^${p.split('*').map(RegExp.escape).join('.*')}\$');

  static const _names = {
    'metalness',
    'roughness',
    'variation',
    'relief',
    'subsurface',
    'emissive',
    'from',
  };

  static Map<String, double> _numbers(Object? of, String where) {
    final out = <String, double>{};
    if (of is! Map) return out;
    for (final MapEntry(:key, :value) in of.entries) {
      if (_names.contains(key)) {
        if (value is! num) {
          throw FormatException(
            'materials.yml: $key of $where is not a number.',
          );
        }
        out['$key'] = value.toDouble();
      } else if (!const {'match', 'glows', 'split', 'light'}.contains(key)) {
        throw FormatException(
          'materials.yml: $key of $where is no value of a material.',
        );
      }
    }
    return out;
  }

  static SurfaceValues _values(
    Map<String, double> fallback,
    Map<String, Object?> entry, {
    required bool listed,
    int at = 0,
  }) {
    final v = {...fallback, ..._numbers(entry, 'entry ${at + 1}')};
    return SurfaceValues(
      listed: listed,
      shipped: entry['light'] == 'shipped',
      glows: entry['glows'] != false,
      split: entry['split'] == true,
      metalness: v['metalness'] ?? 0,
      roughness: v['roughness'] ?? 0.85,
      variation: v['variation'] ?? 0,
      relief: v['relief'] ?? 0,
      subsurface: v['subsurface'] ?? 0,
      emissive: v['emissive'] ?? 0,
      emissiveFrom: v['from'] ?? 0,
    );
  }
}

/// Returns the light that the values [v] of a scene give its surfaces.
SurfaceLight surfaceLight(VibrantValues v) => SurfaceLight()
  ..sun = v.sun
  ..lamps = v.lamps
  ..ambient = v.ambient
  ..emissive = v.emissive
  ..zenith = v.zenith
  ..horizon = v.horizon
  ..ground = v.ground
  ..sky = v.sky
  ..highlights = v.gleam
  ..bloomFrom = v.bloomFrom
  ..through = v.through
  ..reflectance = v.reflectance
  ..skyline = v.skyline
  ..white = v.sunWhite
  ..edge = v.shadowStyle == 'soft' ? 1 : v.shadowContrast
  ..cells = v.shadowStyle == 'blocky' ? v.shadowTexels : 0;
