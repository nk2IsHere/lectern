// The files of the look's folder and a person's edits as the layers of one
// scene's values, in the order in which each covers the one before.
import 'package:yaml/yaml.dart';

import 'look_shots.dart';

/// Where a layer of values stands.
enum LookLayerKind {
  /// The defaults of the look for every scene.
  defaults,

  /// The mood that the scene names.
  mood,

  /// The scene's own values or those of the scene that its `like` names.
  scene,

  /// The values of one shot of the scene.
  shot,
}

/// Values of one place by section, such as the ones of a mood.
class LookLayer {
  const LookLayer(this.kind, this.values, this.where, {this.edited = false});
  final LookLayerKind kind;
  final Map<Object?, Object?> values;

  /// The place for a message.
  final String where;

  /// Whether the person set them with the editor.
  final bool edited;
}

/// The layers of one scene and the names that it takes them from.
class LookLayers {
  LookLayers._(this.layers, this.mood, this.like);
  final List<LookLayer> layers;

  /// The name of the mood, or null for the defaults alone.
  final String? mood;

  /// The scene whose values this one takes first, or null.
  final String? like;

  /// The file that names the mood of each scene.
  static const scenesFile = 'scenes.yml';

  /// The file of the bounce light's defaults and of its scenes.
  static const bounceFile = 'bounce.yml';

  /// The name of the edits in a message.
  static const editsFile = 'edits.yml';

  /// The mood of a scene with display values that names none.
  static const bakedMood = 'baked_light';

  /// Reads the layers of [scene] with [read], which returns the text of a file
  /// of the look's folder. They are `moods/default.yml`, the scene's mood, its
  /// bounce light in `bounce.yml` and then its values in `scenes.yml`, after
  /// those of the scene that its `like` names. The text [edits] of the editor
  /// has the maps `moods` and `scenes`, which cover the files' own unless its
  /// `hidden` is true. Throws a
  /// [FormatException] for a file of another form.
  factory LookLayers.read(
    String Function(String file) read,
    String name, {
    required bool displayValues,
    String? edits,
  }) {
    final scenes = _map(read(scenesFile), scenesFile);
    final all = edits == null ? _none : _map(edits, editsFile);
    final edited = all['hidden'] == true ? _none : all;
    final editedScenes = _section(edited, 'scenes', editsFile);
    final editedMoods = _section(edited, 'moods', editsFile);
    final shot = LookShots.isShot(name) ? name : null;
    final scene = LookShots.sceneOf(name);
    final own = _entry(scenes, scene, scenesFile);
    final ownEdits = _entry(editedScenes, scene, editsFile);
    final cut = shot == null ? null : _entry(scenes, shot, scenesFile);
    final cutEdits = shot == null
        ? null
        : _entry(editedScenes, shot, editsFile);
    // A recap has the values of the place that it shows.
    final place = own?['like'];
    final like = place == null ? null : _entry(scenes, '$place', scenesFile);
    if (place != null && like == null) {
      throw FormatException('$scenesFile: $scene is like $place, no scene.');
    }
    final likeEdits = place == null
        ? null
        : _entry(editedScenes, '$place', editsFile);
    final named = own?['mood'] ?? like?['mood'];
    final mood =
        cutEdits?['mood'] ??
        cut?['mood'] ??
        ownEdits?['mood'] ??
        own?['mood'] ??
        likeEdits?['mood'] ??
        like?['mood'] ??
        (displayValues ? bakedMood : null);
    // The scene's values were found over its own mood. Under another one that
    // the editor chose they would hide most of it.
    final other = mood != null && named != null && '$mood' != '$named';
    final shotMood = (cutEdits?['mood'] ?? cut?['mood']) != null;
    Map<Object?, Object?> fitted(Map<Object?, Object?>? own) =>
        other ? _ofPlace(_sections(own)) : _sections(own);
    final light = _map(read(bounceFile), bounceFile);
    final lit = _section(light, 'scenes', bounceFile);
    const defaults = LookLayerKind.defaults, own_ = LookLayerKind.scene;
    return LookLayers._(
      [
        LookLayer(
          defaults,
          _section(light, 'defaults', bounceFile),
          '$bounceFile: defaults',
        ),
        for (final (name, kind) in [
          ('default', defaults),
          if (mood != null) ('$mood', LookLayerKind.mood),
        ]) ...[
          LookLayer(
            kind,
            _map(read('moods/$name.yml'), 'moods/$name.yml'),
            'moods/$name.yml',
          ),
          LookLayer(
            kind,
            _section(editedMoods, name, editsFile),
            '$editsFile: $name',
            edited: true,
          ),
        ],
        LookLayer(
          own_,
          _section(lit, scene, bounceFile),
          '$bounceFile: $scene',
        ),
        LookLayer(own_, fitted(like), '$scenesFile: $scene'),
        LookLayer(
          own_,
          _sections(likeEdits),
          '$editsFile: $place',
          edited: true,
        ),
        LookLayer(own_, fitted(own), '$scenesFile: $scene'),
        LookLayer(
          own_,
          // Those of the scene were made under its mood, not the shot's.
          shotMood ? _ofPlace(_sections(ownEdits)) : _sections(ownEdits),
          '$editsFile: $scene',
          edited: true,
        ),
        if (shot != null) ...[
          LookLayer(LookLayerKind.shot, _sections(cut), '$scenesFile: $shot'),
          LookLayer(
            LookLayerKind.shot,
            _sections(cutEdits),
            '$editsFile: $shot',
            edited: true,
          ),
        ],
      ],
      mood == null ? null : '$mood',
      place == null ? null : '$place',
    );
  }

  /// The values as `section.key` with the layer that each comes from, the
  /// last one that has it. [takes] leaves layers out.
  Map<String, (Object?, LookLayer)> values([
    bool Function(LookLayer layer)? takes,
  ]) {
    final out = <String, (Object?, LookLayer)>{};
    for (final layer in layers) {
      if (takes != null && !takes(layer)) continue;
      for (final MapEntry(key: section, value: own) in layer.values.entries) {
        if (own is! Map) continue;
        for (final MapEntry(:key, :value) in own.entries) {
          out['$section.$key'] = (value, layer);
        }
      }
    }
    return out;
  }

  /// The shots of [scene] in `scenes.yml` and in the text [edits] by the name
  /// of their entry.
  static Map<String, ShotStart> shotsOf(
    String Function(String file) read,
    String scene, {
    String? edits,
  }) {
    final out = <String, ShotStart>{};
    final all = edits == null ? _none : _map(edits, editsFile);
    for (final from in [
      _map(read(scenesFile), scenesFile),
      if (all['hidden'] != true) _section(all, 'scenes', editsFile),
    ]) {
      for (final MapEntry(:key, :value) in from.entries) {
        final name = '$key';
        if (!LookShots.isShot(name)) continue;
        if (LookShots.sceneOf(name).toLowerCase() != scene.toLowerCase()) {
          continue;
        }
        if (ShotStart.of(value) case final start?) out[name] = start;
      }
    }
    return out;
  }

  /// The scenes in [read]'s `scenes.yml` that have the mood [mood].
  static int scenesOf(String Function(String file) read, String mood) {
    final scenes = _map(read(scenesFile), scenesFile);
    var n = 0;
    for (final MapEntry(:key, value: own) in scenes.entries) {
      if (own is! Map || LookShots.isShot('$key')) continue;
      final like = own['like'];
      final from = own['mood'] == null && like != null ? scenes[like] : own;
      if (from is Map && '${from['mood']}' == mood) n++;
    }
    return n;
  }

  static const _none = <Object?, Object?>{};

  /// The values of a scene that belong to its place and not to its mood, such
  /// as the side on which its walls are lit.
  static const placeKeys = {
    'relight.toward', 'relight.key', 'relight.lamps', //
    'fog.base', 'fog.beam_from', 'water.depth', //
  };

  static Map<Object?, Object?> _ofPlace(Map<Object?, Object?> sections) => {
    for (final MapEntry(key: section, value: own) in sections.entries)
      if (own is Map)
        section: {
          for (final MapEntry(:key, :value) in own.entries)
            if (placeKeys.contains('$section.$key')) key: value,
        },
  };

  /// The last text of each file with its map. A drag in the editor reads all
  /// the files again many times a second, and only the edits differ.
  static final _parsed = <String, (String, Map<Object?, Object?>)>{};

  static Map<Object?, Object?> _map(String yaml, String file) {
    if (_parsed[file] case (final text, final map) when text == yaml) {
      return map;
    }
    final map = switch (loadYaml(yaml)) {
      final Map m => m,
      null => _none,
      _ => throw FormatException('$file is not a map of sections.'),
    };
    _parsed[file] = (yaml, map);
    return map;
  }

  static Map<Object?, Object?> _section(
    Map<Object?, Object?> of,
    String name,
    String file,
  ) => switch (of[name]) {
    final Map m => m,
    null => _none,
    _ => throw FormatException('$file: $name is not a map.'),
  };

  /// The values of [scene] in the map of the scenes, or null.
  static Map<Object?, Object?>? _entry(
    Map<Object?, Object?> scenes,
    String scene,
    String file,
  ) {
    final name = scene.toLowerCase();
    Object? own;
    for (final MapEntry(:key, :value) in scenes.entries) {
      if ('$key'.toLowerCase() == name) own = value;
    }
    return own is Map?
        ? own
        : throw FormatException('$file: $scene is not a map.');
  }

  static Map<Object?, Object?> _sections(Map<Object?, Object?>? own) =>
      own == null
      ? _none
      : ({...own}
          ..remove('mood')
          ..remove('like')
          ..remove('camera')
          ..remove('at')
          ..remove('toward'));
}
