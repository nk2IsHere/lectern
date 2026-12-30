// The editor of the look as a tool beside the running game. Lectern draws its
// panel. The values reach the frames through the file of the edits, which the
// look reads again.
import 'dart:io';
import 'dart:math' as math;

import 'package:lectern_mod/lectern_mod.dart';

import '../look_layers.dart';
import '../look_shots.dart';
import '../look_times.dart';
import 'look_edits.dart';
import 'look_fields.dart';
import 'look_topics.dart';

/// The editor over the look's files in [folder] with the edits in [file], from
/// its opening until [close].
final class LookTool {
  /// [show] turns the look on or off. [changed] lets the look read its files
  /// again, [later] calls [LookEdits.flush] after a while and [copy] gives a text
  /// to the clipboard.
  LookTool({
    required this.folder,
    required this.file,
    required this.show,
    required void Function() changed,
    required void Function() later,
    required this.copy,
  }) : edits = LookEdits(file, changed: changed, later: later);

  final String folder, file;
  final void Function(bool on) show;
  final void Function(String text) copy;
  final LookEdits edits;

  late final Map<String, List<String>> _moods = _listMoods();
  EditTarget _target = EditTarget.scene;

  /// The group of moods on show, or null for the one of the scene's mood.
  String? _group;

  /// The topic whose single values show, and whether all of them do.
  String? _open;
  bool _all = false;

  ToolView _view = const ToolView();

  /// The entry of the shot on the screen, or null for a shot without one, and
  /// the name that a new entry for it gets.
  String? _shot;
  String _newShot = '';

  /// The values and the place of a slider at the start of its drag.
  Map<String, Object> _start = const {};
  double _from = 1;

  /// The edited direction of the sun at the start of a drag of the clock.
  Object? _sunFrom;

  void close() => edits
    ..hidden = false
    ..flush();

  /// The moods of the look's folder in their groups.
  Map<String, List<String>> _listMoods() {
    final Set<String> found;
    try {
      found = {
        for (final f in Directory('$folder/moods').listSync())
          if (f.uri.pathSegments.last case final n when n.endsWith('.yml'))
            n.substring(0, n.length - 4),
      }..removeAll(const ['default', LookLayers.bakedMood]);
    } on FileSystemException {
      return const {};
    }
    final out = {
      for (final MapEntry(:key, :value) in moodGroups.entries)
        key: [
          for (final m in value)
            if (found.remove(m)) m,
        ],
      'Other': found.toList()..sort(),
    };
    return out..removeWhere((_, moods) => moods.isEmpty);
  }

  String _read(String file) => File('$folder/$file').readAsStringSync();

  /// The panel for the frame of [view]. [on] says whether the look is on.
  ToolPanel panel(ToolView view, {required bool on}) {
    _view = view;
    final scene = view.scene;
    LookLayers? layers, shown;
    String? problem;
    _shot = null;
    if (scene != null) {
      try {
        _findShot(scene);
        shown = _layersOf(_shot ?? scene);
        // The mood is the one on the screen, also that of a shot.
        layers = _target == EditTarget.scene && _shot != null
            ? _layersOf(scene)
            : shown;
      } on FormatException catch (e) {
        problem = e.message;
      } on FileSystemException catch (e) {
        problem = '${e.path}: ${e.message}';
      }
    }
    return ToolPanel(
      'Look Editor',
      note: _shot == null || scene == null
          ? scene ?? ''
          : '$scene, shot ${_shot!.split('/').last}',
      buttons: [
        ToolButton(
          'look',
          on ? 'Show the original look' : 'Show the new look',
          icon: on ? ToolIcon.shown : ToolIcon.hidden,
          lit: on,
          onPressed: () => show(!on),
        ),
        ToolButton(
          'undo',
          'Undo',
          icon: ToolIcon.undo,
          onPressed: edits.canUndo ? edits.undo : null,
        ),
      ],
      fields: [
        if (problem != null) ToolText('problem', problem, warns: true),
        if (scene == null)
          const ToolText('none', 'No 3D scene is on the screen.', warns: true),
        if (scene != null && !on)
          const ToolText(
            'off',
            'The frame shows the original look.',
            warns: true,
          ),
        if (layers != null) ..._fields(scene!, layers, shown!),
      ],
      footer: layers == null ? const [] : _footer(scene!, layers),
    );
  }

  LookLayers _layersOf(String name) => LookLayers.read(
    _read,
    name,
    displayValues: _view.displayValues,
    edits: edits.text,
  );

  void _findShot(String scene) {
    final shots = LookLayers.shotsOf(_read, scene, edits: edits.text);
    final s = _view.shot, on = _view.entry;
    _shot = s == null
        ? null
        : LookShots.find(shots, s.camera, [...s.at, ...s.toward]);
    // A case of the scene stands where the shot has no entry. The frame can
    // still have the entry of a shot that the person has just removed.
    if (_shot == null && LookLayers.casesOf(_read, scene).containsKey(on)) {
      _shot = on;
    }
    var n = 1;
    while (shots.containsKey(LookShots.nameOf(scene, '$n'))) {
      n++;
    }
    _newShot = LookShots.nameOf(scene, '$n');
  }

  EditTarget _targetOf(LookLayers layers) => switch (_target) {
    EditTarget.mood when layers.mood == null => EditTarget.scene,
    EditTarget.shot when _view.shot == null => EditTarget.scene,
    _ => _target,
  };

  /// The name under which the edits of [target] stand.
  String _nameOf(EditTarget target, String scene, LookLayers layers) =>
      switch (target) {
        EditTarget.shot => _shot ?? _newShot,
        EditTarget.scene => scene,
        EditTarget.mood => layers.moodEntry!,
      };

  /// Sets [key] of [target], and first the place of a shot without an entry.
  void _set(EditTarget target, String name, String key, Object? value) {
    if (target == EditTarget.shot && _shot == null) {
      final s = _view.shot;
      if (s == null) return;
      edits.place(name, ShotStart(s.camera, s.at, s.toward));
      _shot = name;
    }
    edits.set(target, name, key, value);
  }

  /// The shot or the scene, one of which has the mood and the time.
  (EditTarget, String) _place(String scene) => _target == EditTarget.shot
      ? (EditTarget.shot, _shot ?? _newShot)
      : (EditTarget.scene, scene);

  /// The name of a mood's file in words.
  static String _named(String mood) => [
    for (final w in mood.split('_'))
      if (w.isNotEmpty) '${w[0].toUpperCase()}${w.substring(1)}',
  ].join(' ');

  List<ToolField> _fields(String scene, LookLayers layers, LookLayers shown) {
    final target = _targetOf(layers);
    final v = _Values(
      this,
      layers,
      shown,
      target,
      _nameOf(target, scene, layers),
    );
    return [
      ..._moodFields(scene, layers.mood),
      ..._clock(scene, layers),
      _targets(layers),
      if (_shot != null && target != EditTarget.shot)
        const ToolText(
          'covered',
          'This shot has values of its own, which cover these.',
        ),
      if (!v.baked || v.relit)
        _pad(v)
      else
        const ToolText(
          'baked',
          'This scene has the light that the original game baked into its '
              'textures. The sun, the shade and the air act once it has a new '
              'sun.',
        ),
      if (v.baked)
        ToolAction(
          'relight',
          v.relit ? 'Go Back to the Baked Light' : 'Add a New Sun',
          onPressed: () {
            edits.begin();
            v.setAll({
              'relight.sun': v.relit ? null : const [3.0, 2.4, 1.7],
            });
          },
        ),
      for (final t in lookTopics) ..._topic(t, v),
    ];
  }

  List<ToolField> _moodFields(String scene, String? mood) {
    final names = [..._moods.keys];
    if (names.isEmpty) return const [];
    final own = names.where((g) => _moods[g]!.contains(mood)).firstOrNull;
    final group = _group ?? own ?? names.first, moods = _moods[group]!;
    final at = moods.indexOf(mood ?? '');
    return [
      ToolChips(
        'mood groups',
        groups: true,
        values: names,
        index: names.indexOf(group),
        onChosen: (i) => _group = names[i],
      ),
      ToolChips(
        'moods',
        values: [for (final m in moods) _named(m)],
        index: at < 0 ? null : at,
        onChosen: (i) {
          edits.begin();
          final (target, name) = _place(scene);
          _set(target, name, 'mood', moods[i]);
        },
      ),
    ];
  }

  /// The clock of the scene on the screen, which makes another light of the
  /// mood.
  List<ToolField> _clock(String scene, LookLayers layers) {
    final now = layers.time;
    if (now == null) {
      return const [ToolText('no time', 'This mood has no time of day.')];
    }
    final (target, name) = _place(scene);
    void begin() {
      edits.begin();
      _sunFrom = edits.valueOf(target, name, 'relight.toward');
    }

    void go(LookTime to) {
      _set(
        target,
        name,
        'time',
        LookTime.named[to.name] == to ? to.name : to.hour,
      );
      // A sun that the person placed goes on from there, on the same side.
      edits.remove(target, name, 'light.sun_height');
      if (_sunFrom case final List l) {
        _set(target, name, 'relight.toward', LookTimes.lowered(l, to));
      }
    }

    final times = [...LookTime.named.entries];
    final at = times.indexWhere((t) => t.value == now);
    return [
      ToolClock(
        'Time of Day',
        ToolValue(
          'Time of Day',
          help:
              'Changes the light, the sky and the fog of the mood\nand the '
              'height of the sun. The sun stays on its side.',
          edited: edits.valueOf(target, name, 'time') != null,
          onBegin: begin,
          onReset: () => edits.remove(target, name, 'time'),
        ),
        hour: now.hour,
        onChanged: (h) => go(LookTime(h)),
      ),
      ToolChips(
        'times',
        values: [for (final t in times) _named(t.key)],
        index: at < 0 ? null : at,
        onChosen: (i) {
          begin();
          go(times[i].value);
        },
      ),
    ];
  }

  ToolField _targets(LookLayers layers) {
    final mood = layers.mood;
    final n = mood == null ? 0 : LookLayers.scenesOf(_read, mood);
    return ToolSegments(
      'target',
      values: [
        (
          label: 'This Shot',
          help:
              'The mood and the sliders change the scene from this cut to the '
              'next one.',
          enabled: _view.shot != null,
        ),
        (
          label: 'Scene',
          help: 'The mood and the sliders change this scene alone.',
          enabled: true,
        ),
        (
          label: n > 1 ? 'Mood ($n)' : 'Mood',
          help: 'The sliders change every scene with this mood.',
          enabled: mood != null,
        ),
      ],
      index: _targetOf(layers).index,
      onChosen: (i) => _target = EditTarget.values[i],
    );
  }

  static const _scenesSun =
      'This scene has its own sun. Change it under This Scene.';

  ToolField _pad(_Values v) {
    final keys = v.baked
        ? const ['relight.toward']
        : const ['light.sun_height', 'light.sun_turn'];
    final (height, turn) = v.baked
        ? _anglesOf(_colour(v.now('relight.toward')))
        : (
            (v.now('light.sun_height') as num).toDouble(),
            (v.now('light.sun_turn') as num).toDouble(),
          );
    final covered = keys.any(v.covered);
    return ToolPad(
      'sun pad',
      ToolValue(
        'Sun',
        edited: keys.any(v.edited),
        locked: covered ? _scenesSun : null,
        onBegin: edits.begin,
        onReset: () => v.resetAll(keys),
      ),
      height: height,
      turn: turn,
      text: covered
          ? _scenesSun
          : !v.baked && height <= 0
          ? 'The sun stands where the scene has it. Drag it to move it.'
          : 'Height ${height.round()}°, '
                '${v.baked ? 'direction' : 'turned by'} ${turn.round()}°',
      sun: _colour(v.now(v.baked ? 'relight.sun' : 'sky.disc')),
      above: _colour(v.now('sky.zenith')),
      horizon: _colour(v.now('sky.horizon')),
      onChanged: (h, t) => v.setAll(
        v.baked
            ? {'relight.toward': _towardOf(h, t)}
            : {'light.sun_height': h, 'light.sun_turn': t},
      ),
    );
  }

  List<ToolField> _topic(LookTopic t, _Values v) {
    final open = _open == t.title;
    bool used(String key) => fieldOf(key).usedIn(baked: v.baked);
    final more = t.more.where(used).toList();
    // The changes that no slider of the first level shows.
    final hidden = [
      for (final k in t.keys)
        if (used(k) && v.edited(k)) k,
    ].length;
    return [
      ToolHeading(
        t.title,
        t.title,
        note: hidden == 0
            ? ''
            : hidden == 1
            ? '1 change'
            : '$hidden changes',
        open: open,
        action: open ? 'Close' : 'Fine Tune',
        onPressed: () {
          _open = open ? null : t.title;
          _all = false;
        },
      ),
      for (final q in t.quick)
        switch (q) {
          final QuickScale s => _scale(s, v),
          final QuickWarmth w => _warmth(w, v),
          final QuickField f => _field(
            f.key,
            v,
            id: 'quick ${f.key}',
            label: f.label,
            shows: f.shows,
          ),
          _ => throw StateError('$q'),
        },
      if (open) ...[
        for (final k in [...t.fields.where(used), if (_all) ...more])
          _field(k, v, id: k, inset: true),
        if (more.isNotEmpty)
          ToolAction(
            'more',
            _all ? 'Fewer Values' : '${more.length} More Values',
            inset: true,
            onPressed: () => _all = !_all,
          ),
      ],
    ];
  }

  static const _scenesOwn =
      'This scene has its own value. Change it under This Scene.';

  /// The field of the single value [key]. A change of it raises the others in
  /// [shows] to these values at least.
  ToolField _field(
    String key,
    _Values v, {
    required String id,
    String? label,
    Map<String, double> shows = const {},
    bool inset = false,
  }) {
    final field = fieldOf(key), value = v.now(key);
    final about = ToolValue(
      label ?? field.label,
      help: field.help,
      edited: v.edited(key),
      locked: v.covered(key) ? _scenesOwn : null,
      onBegin: edits.begin,
      onReset: () => v.resetAll([key]),
    );
    void set(Object? to) => v.setAll({
      key: to,
      for (final MapEntry(key: other, value: least) in shows.entries)
        if (v.now(other) case final num have when have < least) other: least,
    });
    switch (field) {
      case NumberField(:final least, :final most, :final curve, :final digits):
        final now = value is num ? value.toDouble() : field.standard;
        final span = most - least;
        return ToolSlider(
          id,
          about,
          inset: inset,
          value: math
              .pow(((now - least) / span).clamp(0.0, 1.0), 1 / curve)
              .toDouble(),
          text: now.toStringAsFixed(digits),
          onChanged: (t) => set(least + span * math.pow(t, curve)),
        );
      case ColourField(:final most, :final standard):
        return ToolColour(
          id,
          about,
          inset: inset,
          colour: value is List && value.length == 3
              ? _colour(value)
              : standard,
          most: most,
          onChanged: set,
        );
      case SwitchField(:final words, :final standard):
        return ToolSwitch(
          id,
          about,
          inset: inset,
          on: switch (value) {
            final bool b => b,
            final num n => n > 0,
            _ => standard,
          },
          onChanged: (on) => set(words ? on : (on ? 1 : 0)),
        );
      case ChoiceField(:final choices, :final standard):
        return ToolChoice(
          id,
          about,
          inset: inset,
          values: choices,
          index: choices.indexOf(choices.contains(value) ? '$value' : standard),
          onChanged: (i) => set(choices[i]),
        );
      case DirectionField():
        throw StateError('$key has its place on the pad.');
    }
  }

  /// The slider of [q]. A value that was tuned alone keeps its distance to the
  /// others.
  ToolField _scale(QuickScale q, _Values v) {
    final parts = q.partsFor(baked: v.baked), keys = parts.keys;
    final MapEntry(key: first, value: gain) = parts.entries.first;
    final f = QuickScale.factorOf(
      _bright(v.base(first)),
      gain,
      _bright(v.now(first)),
    );
    return ToolSlider(
      q.label,
      ToolValue(
        q.label,
        help: q.help,
        edited: keys.any(v.edited),
        locked: keys.every(v.covered) ? _scenesOwn : null,
        onBegin: () {
          edits.begin();
          _from = f;
          _start = {for (final k in keys) k: v.now(k)};
        },
        onReset: () => v.resetAll(keys),
      ),
      value: QuickScale.placeOf(f),
      text: '${(f * 100).round()} %',
      onChanged: (place) {
        final to = QuickScale.factorAt(place);
        v.setAll({
          for (final MapEntry(:key, value: gain) in parts.entries)
            key: _scaled(key, v.base(key), _start[key] ?? v.now(key), gain, to),
        });
      },
    );
  }

  static double _bright(Object v) =>
      v is List ? _colour(v).reduce(math.max) : (v as num).toDouble();

  Object _scaled(String key, Object base, Object from, double gain, double f) {
    final field = fieldOf(key);
    if (field is ColourField) {
      final b = _colour(base), s = _colour(from);
      final most = b.reduce(math.max);
      return [
        for (var i = 0; i < 3; i++)
          _one(
            b[i],
            s[i],
            most <= 0 ? gain : gain * b[i] / most,
            f,
          ).clamp(0.0, field.most),
      ];
    }
    final n = field as NumberField;
    return _one(
      (base as num).toDouble(),
      (from as num).toDouble(),
      gain,
      f,
    ).clamp(n.least, n.most);
  }

  double _one(double base, double from, double gain, double f) {
    final tuned =
        (from - QuickScale.value(base, gain, _from)).abs() >
        1e-6 + 1e-3 * from.abs();
    // A factor near 0 says nothing of what the tuned value was.
    return tuned && _from > 0.05
        ? from * f / _from
        : QuickScale.value(base, gain, f);
  }

  ToolField _warmth(QuickWarmth q, _Values v) {
    final key = v.baked ? q.baked : q.key;
    final now = _colour(v.now(key));
    final warmth = QuickWarmth.warmthOf(_colour(v.base(key)), now);
    final most = (fieldOf(key) as ColourField).most;
    return ToolSlider(
      q.label,
      ToolValue(
        q.label,
        help: q.help,
        edited: v.edited(key),
        locked: v.covered(key) ? _scenesOwn : null,
        onBegin: () {
          edits.begin();
          _start = {key: now};
          _from = warmth;
        },
        onReset: () => v.resetAll([key]),
      ),
      value: (warmth + 1) / 2,
      text: warmth.abs() < 0.005
          ? '0'
          : '${warmth > 0 ? '+' : ''}${(warmth * 100).round()}',
      onChanged: (t) => v.setAll({
        key: [
          for (final c in QuickWarmth.value(
            _colour(_start[key] ?? now),
            t * 2 - 1 - _from,
          ))
            c.clamp(0.0, most),
        ],
      }),
    );
  }

  List<ToolButton> _footer(String scene, LookLayers layers) {
    final target = _targetOf(layers);
    final name = _nameOf(target, scene, layers);
    final n = edits.countOf(target, name);
    return [
      ToolButton(
        'before',
        'Hold for Before',
        help: 'Hold it to see the frame without your changes.',
        onHeld: edits.isEmpty ? null : (down) => edits.hidden = down,
      ),
      ToolButton(
        'reset all',
        n == 0 ? 'No Changes' : 'Reset All ($n)',
        onPressed: n == 0
            ? null
            : () => edits
                ..begin()
                ..clear(target, name),
      ),
      ToolButton(
        'copy',
        'Copy',
        help: 'Copies your changes. They are saved in\n$file',
        onPressed: edits.isEmpty ? null : () => copy(edits.text),
      ),
    ];
  }

  static List<double> _colour(Object v) => [
    for (final c in v as List) (c as num).toDouble(),
  ];

  static const _degrees = 180 / math.pi;

  /// The height over the horizon and the direction in degrees of the vector
  /// [v].
  static (double, double) _anglesOf(List<double> v) {
    final [x, y, z] = v;
    return (
      math.atan2(y, math.sqrt(x * x + z * z)) * _degrees,
      math.atan2(x, z) * _degrees,
    );
  }

  /// The vector of the length 1 for a height and a direction in degrees.
  static List<double> _towardOf(double height, double turn) {
    final flat = math.cos(height / _degrees);
    return [
      flat * math.sin(turn / _degrees),
      math.sin(height / _degrees),
      flat * math.cos(turn / _degrees),
    ];
  }
}

/// The values of the shot, the scene or the mood with the edits of one target.
final class _Values {
  _Values(
    this._tool,
    LookLayers layers,
    LookLayers shown,
    this._target,
    this._name,
  ) : _now = layers.values((l) => l.kind.index <= _kindOf(_target).index),
      _shown = shown.values(),
      _base = layers.values(
        (l) => l.kind.index <= _kindOf(_target).index && !_isOf(l, _target),
      );
  final LookTool _tool;
  final EditTarget _target;
  final String _name;
  final Map<String, (Object?, LookLayer)> _now, _shown, _base;

  static bool _isOf(LookLayer l, EditTarget target) =>
      l.edited && l.kind == _kindOf(target);

  static LookLayerKind _kindOf(EditTarget target) => switch (target) {
    EditTarget.shot => LookLayerKind.shot,
    EditTarget.scene => LookLayerKind.scene,
    EditTarget.mood => LookLayerKind.mood,
  };

  bool get relit => _now['relight.sun']?.$1 != null;
  bool get baked => _tool._view.displayValues;

  /// The value that the frames have, or the field's standard.
  Object now(String key) => _now[key]?.$1 ?? _standardOf(fieldOf(key));

  /// The value without the edits of the shown target.
  Object base(String key) => _base[key]?.$1 ?? _standardOf(fieldOf(key));

  /// Whether the shown target has an edit of [key].
  bool edited(String key) => switch (_now[key]) {
    (_, final layer) => _isOf(layer, _target),
    null => false,
  };

  /// Whether a layer over the shown target has its own value.
  bool covered(String key) => switch (_shown[key]?.$2.kind) {
    final kind? => kind.index > _kindOf(_target).index,
    null => false,
  };

  void setAll(Map<String, Object?> values) {
    for (final MapEntry(:key, :value) in values.entries) {
      if (!covered(key)) _tool._set(_target, _name, key, value);
    }
  }

  void resetAll(Iterable<String> keys) {
    for (final k in keys) {
      _tool.edits.remove(_target, _name, k);
    }
  }

  /// The standard of [f] as the look's files write it.
  static Object _standardOf(LookField f) => switch (f) {
    NumberField(:final standard) => standard,
    ColourField(:final standard) => standard,
    SwitchField(:final words, :final standard) =>
      words ? standard : (standard ? 1 : 0),
    ChoiceField(:final standard) => standard,
    DirectionField() => const [0.5, 0.6, 0.6],
  };
}
