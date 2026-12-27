// The files of the look's folder and a person's edits as the layers of one
// scene's values, in the order in which each covers the one before.
import 'package:yaml/yaml.dart';

import 'look_shots.dart';
import 'look_times.dart';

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
  LookLayers._(this.layers, this.mood, this.like, this.time, this.ownTime);
  final List<LookLayer> layers;

  /// The name of the mood, or null for the defaults alone.
  final String? mood;

  /// The scene whose values this one takes first, or null.
  final String? like;

  /// The time of day on the screen, and the one for which the mood's file was
  /// made. Both are null for a mood without times, such as a cave.
  final LookTime? time, ownTime;

  /// The name of the edits of [mood] at [time].
  String? get moodEntry => mood == null ? null : _entryOf(mood!, time, ownTime);

  /// A mood has edits of its own for each time with another light than its own.
  static String _entryOf(String mood, LookTime? time, LookTime? own) =>
      time == null || time.phase == own!.phase ? mood : '$mood/${time.entry}';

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
    // A recap has the values of the place that it shows, as has a case that
    // shows another place than its scene.
    (Map<Object?, Object?>?, Map<Object?, Object?>?) placeOf(
      Object? place,
      String of,
    ) {
      if (place == null) return (null, null);
      final like = _entry(scenes, '$place', scenesFile);
      if (like == null) {
        throw FormatException('$scenesFile: $of is like $place, no scene.');
      }
      return (like, _entry(editedScenes, '$place', editsFile));
    }

    final place = own?['like'], cutPlace = cut?['like'];
    final (like, likeEdits) = placeOf(place, scene);
    final (cutLike, cutLikeEdits) = placeOf(cutPlace, '$shot');
    final (named, namedTime) = _moodOf([own, like]);
    final (found, wanted) = _moodOf([
      cutEdits, cut, cutLikeEdits, cutLike, //
      ownEdits, own, likeEdits, like,
    ]);
    final mood = found ?? (displayValues ? bakedMood : null);
    final moodFile = mood == null
        ? _none
        : _map(read('moods/$mood.yml'), 'moods/$mood.yml');
    // The time for which the mood was made, and the one on the screen.
    final ownTime = LookTime.of(moodFile['time']);
    final asked = ownTime == null ? null : LookTime.of(wanted);
    final time = asked ?? ownTime;
    // The scene's values were found over its own mood at its own time. Under
    // another one that the editor chose they would hide most of it.
    // They fade while its time goes away from the one for which they were made.
    final other = named != null && mood != named;
    final foundTime = other ? ownTime : LookTime.of(namedTime) ?? ownTime;
    final away = other
        ? 1.0
        : time == null
        ? 0.0
        : LookTime.between(foundTime!.phase, time.phase).clamp(0.0, 1.0);
    final shotMood = _moodOf([cutEdits, cut, cutLike]) != (null, null);
    Map<Object?, Object?> fitted(
      Map<Object?, Object?>? own,
      List<LookLayer> below,
    ) {
      final all = _sections(own);
      // The sun of a scene belongs to the hour that the scene itself names.
      final moves = asked != null && (other || LookTime.of(namedTime) != asked);
      if (away == 0 && !moves) return all;
      return _fitted(
        all,
        _valuesOf(below).map((k, v) => MapEntry(k, v.$1)),
        away,
        moves ? asked : null,
      );
    }

    LookLayer moodLayer(
      LookLayerKind kind,
      Map<Object?, Object?> values,
      String where, {
      bool edited = false,
    }) => LookLayer(kind, _sections(values), where, edited: edited);
    final defaultMood = _map(read('moods/default.yml'), 'moods/default.yml');
    final base = [
      moodLayer(LookLayerKind.defaults, defaultMood, 'moods/default.yml'),
      moodLayer(
        LookLayerKind.defaults,
        _section(editedMoods, 'default', editsFile),
        '$editsFile: default',
        edited: true,
      ),
      if (mood != null) ...[
        moodLayer(LookLayerKind.mood, moodFile, 'moods/$mood.yml'),
        moodLayer(
          LookLayerKind.mood,
          _section(editedMoods, mood, editsFile),
          '$editsFile: $mood',
          edited: true,
        ),
      ],
    ];
    // A time that is asked for has the sun of its hour, also the mood's own.
    if (asked != null) {
      final file = 'moods/$mood.yml', where = '$file: $time';
      Map<String, Object?> flat() =>
          _valuesOf(base).map((k, v) => MapEntry(k, v.$1));
      base.add(
        moodLayer(
          LookLayerKind.mood,
          LookTimes.between(flat(), ownTime!, asked),
          where,
        ),
      );
      final at = asked.phase, own = ownTime.phase;
      final entry = _entryOf(mood!, time, ownTime);
      void frames(Map<Object?, Object?> of, String from, String start) {
        final found = [
          for (final MapEntry(:key, :value) in of.entries)
            if ('$key'.startsWith(start) && '$key' != entry && value is Map)
              if (LookTime.of('$key'.substring(start.length)) case final t?
                  when t.phase != own)
                (
                  t.phase,
                  _valuesOf([
                    moodLayer(LookLayerKind.mood, value, from),
                  ]).map((k, v) => MapEntry(k, v.$1)),
                ),
        ];
        if (found.isEmpty) return;
        base.add(
          moodLayer(
            LookLayerKind.mood,
            LookTimes.framesAt(at, own, flat(), found),
            from,
          ),
        );
      }

      frames(_section(moodFile, 'times', file), where, '');
      frames(editedMoods, '$editsFile: $time', '$mood/');
      if (at != own) {
        base.add(
          moodLayer(
            LookLayerKind.mood,
            _section(editedMoods, entry, editsFile),
            '$editsFile: $entry',
            edited: true,
          ),
        );
      }
    }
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
        ...base,
        LookLayer(
          own_,
          _section(lit, scene, bounceFile),
          '$bounceFile: $scene',
        ),
        LookLayer(own_, fitted(like, base), '$scenesFile: $scene'),
        LookLayer(
          own_,
          _sections(likeEdits),
          '$editsFile: $place',
          edited: true,
        ),
        LookLayer(own_, fitted(own, base), '$scenesFile: $scene'),
        LookLayer(
          own_,
          // Those of the scene were made under its mood, not the shot's.
          shotMood ? _ofPlace(_sections(ownEdits)) : _sections(ownEdits),
          '$editsFile: $scene',
          edited: true,
        ),
        if (shot != null) ...[
          if (cutPlace != null) ...[
            LookLayer(
              LookLayerKind.shot,
              _sections(cutLike),
              '$scenesFile: $cutPlace',
            ),
            LookLayer(
              LookLayerKind.shot,
              _sections(cutLikeEdits),
              '$editsFile: $cutPlace',
              edited: true,
            ),
          ],
          LookLayer(LookLayerKind.shot, _sections(cut), '$scenesFile: $shot'),
          LookLayer(
            LookLayerKind.shot,
            _sections(cutEdits),
            '$editsFile: $shot',
            edited: true,
          ),
        ],
      ],
      mood,
      place == null ? null : '$place',
      time,
      ownTime,
    );
  }

  /// The mood and the time that the first of [entries] with a mood names. A
  /// time holds for the mood of its own entry or of one behind it.
  static (String?, String?) _moodOf(List<Map<Object?, Object?>?> entries) {
    String? time;
    for (final e in entries) {
      if (time == null && e?['time'] != null) time = '${e!['time']}';
      if (e?['mood'] != null) return ('${e!['mood']}', time);
    }
    return (null, time);
  }

  /// The values as `section.key` with the layer that each comes from, the
  /// last one that has it. [takes] leaves layers out.
  Map<String, (Object?, LookLayer)> values([
    bool Function(LookLayer layer)? takes,
  ]) => _valuesOf(takes == null ? layers : layers.where(takes));

  static Map<String, (Object?, LookLayer)> _valuesOf(
    Iterable<LookLayer> layers,
  ) {
    final out = <String, (Object?, LookLayer)>{};
    for (final layer in layers) {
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

  /// The cases of [scene] in `scenes.yml` with the names of the agents that
  /// bring them on, by the name of their entry. A recap has none.
  static Map<String, List<RegExp>> casesOf(
    String Function(String file) read,
    String scene,
  ) => {
    for (final MapEntry(:key, :value) in _map(
      read(scenesFile),
      scenesFile,
    ).entries)
      if (LookShots.isShot('$key') &&
          LookShots.sceneOf('$key').toLowerCase() == scene.toLowerCase())
        '$key': ?LookShots.whileOf(value),
  };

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
    'fog.base', 'fog.beam_from', 'water.depth', 'relight.water', //
  };

  /// The values of a scene in [sections] under another light than the one for
  /// which they were made. The ones of [placeKeys] stay, with the sun at the
  /// height of the time [to] if that is given. The others lose the share [away]
  /// to the values [below] them.
  static Map<Object?, Object?> _fitted(
    Map<Object?, Object?> sections,
    Map<String, Object?> below,
    double away, [
    LookTime? to,
  ]) {
    final out = <String, Object?>{};
    for (final MapEntry(key: section, value: own) in sections.entries) {
      if (own is! Map) continue;
      for (final MapEntry(key: name, :value) in own.entries) {
        final key = '$section.$name';
        if (key == 'relight.toward' && value is List && to != null) {
          out[key] = LookTimes.lowered(value, to);
        } else if (key == 'light.sun_height' && to != null) {
          // The mood has the height for the time.
          continue;
        } else if (placeKeys.contains(key)) {
          out[key] = value;
        } else if (away < 1) {
          out[key] = LookTimes.mixed(value, below[key], away);
        }
      }
    }
    return LookTimes.sections(out);
  }

  static Map<Object?, Object?> _ofPlace(Map<Object?, Object?> sections) =>
      _fitted(sections, const {}, 1);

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
          ..remove('time')
          ..remove('times')
          ..remove('like')
          ..remove('while')
          ..remove('camera')
          ..remove('at')
          ..remove('toward'));
}
