// The values that a person changed in the look's editor, as a file in the
// player's data folder with the form of the look's own files.
import 'dart:async';
import 'dart:io';

import 'package:yaml/yaml.dart';

import '../look_layers.dart';
import '../look_shots.dart';

/// Whose values an edit changes, those of one shot, of a scene or of a mood
/// with all its scenes. A shot has an entry of its own among the scenes, whose
/// name [LookShots] makes.
enum EditTarget { shot, scene, mood }

typedef _Values = Map<String, Object?>;

/// The edits in the file [path]. A change reaches the file and then [changed]
/// after [delay], so that a drag gives the frames a few values per second.
class LookEdits {
  LookEdits(this.path, {required this.changed, this.later}) {
    try {
      _all = _copy(loadYaml(File(path).readAsStringSync()))..remove('hidden');
    } on FileSystemException {
      // Nothing is edited yet.
    } on FormatException {
      // The look reports the file. The first edit replaces it.
    }
  }

  final String path;
  final void Function() changed;

  /// Asks for a call of [flush] after [delay] where no timer runs, as in the part
  /// of a mod.
  final void Function()? later;

  /// The time in which changes gather.
  static const delay = Duration(milliseconds: 60);
  Timer? _timer;
  bool _waits = false;

  _Values _all = {};
  final _before = <_Values>[];
  static const _steps = 200;

  bool _hidden = false;

  /// Whether the frames show the look without the edits, for a comparison.
  bool get hidden => _hidden;
  set hidden(bool on) {
    if (on == _hidden) return;
    _hidden = on;
    _save();
    flush();
  }

  /// Whether [undo] has a step to take back.
  bool get canUndo => _before.isNotEmpty;

  /// Whether the file holds an edit.
  bool get isEmpty => _all.isEmpty;

  /// The edit of [key] in [name], or null for none.
  Object? valueOf(EditTarget target, String name, String key) {
    final (section, field) = _split(key);
    final own = _of(target, name)?[section];
    return field == null
        ? own
        : own is _Values
        ? own[field]
        : null;
  }

  /// The number of values edited in [name], a scene or a mood.
  int countOf(EditTarget target, String name) {
    var n = 0;
    for (final MapEntry(:key, value: v)
        in _of(target, name)?.entries ?? const <MapEntry<String, Object?>>[]) {
      if (!_place.contains(key)) n += v is Map ? v.length : 1;
    }
    return n;
  }

  /// The keys of a shot's entry that say where the shot starts.
  static const _place = {'camera', 'at', 'toward'};

  /// Gives the shot [name] its [start], which every new entry of one needs.
  void place(String name, ShotStart start) {
    for (final MapEntry(:key, :value) in start.toMap().entries) {
      set(EditTarget.shot, name, key, value);
    }
  }

  /// Keeps the present values as the step that [undo] goes back to. A drag
  /// calls it once at its start.
  void begin() {
    _before.add(_copy(_all));
    if (_before.length > _steps) _before.removeAt(0);
  }

  /// Takes the last step back.
  void undo() {
    if (_before.isEmpty) return;
    _all = _before.removeLast();
    _save();
  }

  /// Sets [key], as `section.name` or `mood`, of the scene or mood [name].
  void set(EditTarget target, String name, String key, Object? value) {
    final own =
        (_all.putIfAbsent(_group(target), () => <String, Object?>{}) as _Values)
                .putIfAbsent(_nameIn(target, name), () => <String, Object?>{})
            as _Values;
    final (section, field) = _split(key);
    if (field == null) {
      own[section] = value;
    } else {
      (own.putIfAbsent(section, () => <String, Object?>{}) as _Values)[field] =
          value;
    }
    _save();
  }

  /// Removes the edit of [key] in [name].
  void remove(EditTarget target, String name, String key) {
    final own = _of(target, name);
    if (own == null) return;
    final (section, field) = _split(key);
    if (field == null) {
      own.remove(section);
    } else if (own[section] case final _Values values) {
      values.remove(field);
      if (values.isEmpty) own.remove(section);
    }
    _prune(target, name);
    _save();
  }

  /// Removes every edit of [name].
  void clear(EditTarget target, String name) {
    _of(target, name)?.clear();
    _prune(target, name);
    _save();
  }

  void _prune(EditTarget target, String name) {
    final group = _all[_group(target)];
    if (group is! _Values) return;
    final own = _of(target, name);
    if (own != null && !own.keys.every(_place.contains)) return;
    group.remove(_nameIn(target, name));
    if (group.isEmpty) _all.remove(_group(target));
  }

  static String _group(EditTarget target) => switch (target) {
    EditTarget.shot || EditTarget.scene => 'scenes',
    EditTarget.mood => 'moods',
  };

  static (String, String?) _split(String key) {
    final dot = key.indexOf('.');
    return dot < 0
        ? (key, null)
        : (key.substring(0, dot), key.substring(dot + 1));
  }

  _Values? _of(EditTarget target, String name) =>
      switch (_all[_group(target)]) {
        final _Values group => group[_nameIn(target, name)] as _Values?,
        _ => null,
      };

  /// The name under which the file has [name] already, in any case.
  String _nameIn(EditTarget target, String name) {
    if (_all[_group(target)] case final _Values group) {
      for (final own in group.keys) {
        if (own.toLowerCase() == name.toLowerCase()) return own;
      }
    }
    return name;
  }

  void _save() {
    if (_waits) return;
    _waits = true;
    later == null ? _timer = Timer(delay, flush) : later!();
  }

  /// The copy of the edits from before the look became a program of its own.
  static String firstOf(String path) =>
      path.replaceFirst(RegExp(r'\.yml$'), '.before-program.yml');

  /// Copies the edits that are there once in a data folder, before the first
  /// change of them. A copy that cannot be made stops the change.
  void _keepFirst(File file) {
    final first = File(firstOf(path));
    if (!file.existsSync() || first.existsSync()) return;
    // No half of a copy may count as the whole one.
    file.copySync('${first.path}.new');
    File('${first.path}.new').renameSync(first.path);
  }

  /// Writes a change that still waits for its [delay].
  void flush() {
    if (!_waits) return;
    _waits = false;
    _timer?.cancel();
    final file = File(path);
    _keepFirst(file);
    // The builders of the frames read the file from other isolates, which
    // never see half of it this way.
    final next = File('$path.new');
    file.parent.createSync(recursive: true);
    // The edits stay in the file, also should the game end meanwhile.
    final shown = _hidden ? 'hidden: true\n$text' : text;
    next.writeAsStringSync(shown);
    try {
      next.renameSync(path);
    } on FileSystemException {
      // Windows does not replace a file that a builder has open.
      file.writeAsStringSync(shown);
    }
    changed();
  }

  /// The file's text. The values of a scene or mood can go into the look's own
  /// files as they stand.
  String get text {
    final out = StringBuffer(
      '# The values that the editor of the look changed, over the ones of the '
      'files\n# moods/ and ${LookLayers.scenesFile} of the look.\n',
    );
    for (final MapEntry(key: group, value: names) in _all.entries) {
      out.writeln('$group:');
      for (final MapEntry(key: name, value: own)
          in (names as _Values).entries) {
        out.writeln('  $name:');
        for (final MapEntry(:key, :value) in (own as _Values).entries) {
          out.writeln('    $key: ${_flow(value)}');
        }
      }
    }
    return '$out';
  }

  static String _flow(Object? value) => switch (value) {
    final Map m =>
      '{${[for (final e in m.entries) '${e.key}: ${_flow(e.value)}'].join(', ')}}',
    final List l => '[${l.map(_flow).join(', ')}]',
    final double d => _number(d),
    _ => '$value',
  };

  static String _number(double d) {
    final text = d.toStringAsFixed(d.abs() < 0.1 ? 5 : 3);
    final short = text.replaceFirst(RegExp(r'0+$'), '');
    return short.endsWith('.') ? '${short}0' : short;
  }

  static _Values _copy(Object? of) => of is Map
      ? {
          for (final e in of.entries)
            '${e.key}': switch (e.value) {
              final Map m => _copy(m),
              final List l => [...l],
              final v => v,
            },
        }
      : {};
}
