import 'dart:io';

import 'package:yaml/yaml.dart';

import 'read_text.dart';

/// The form of a field's value in a declaration.
enum FieldForm {
  text,
  flag,
  whole,
  number,
  texts,
  wholes,
  scalar,

  /// A map of names to texts, numbers or flags.
  named,
}

/// One subject of the declarations: its file, the fields of a record that
/// form its key, every field it knows with its form and the fields that a
/// record must have once the files are merged.
final class DeclarationSubject {
  const DeclarationSubject(
    this.file, {
    required this.key,
    required this.fields,
    this.required = const {},
  });

  /// The file's name at a mod's root, such as `slices.yml`.
  final String file;

  /// The fields whose values together identify a record. A field of the key
  /// may be absent where every record of the subject may lack it.
  final List<String> key;
  final Map<String, FieldForm> fields;
  final Set<String> required;

  /// The key of [record] as one text, the absent fields left empty.
  String keyOf(Map<String, Object?> record) =>
      [for (final k in key) '${record[k] ?? ''}'].join('|');

  /// The key of [record] for a message, such as `name ep101`.
  String describe(Map<String, Object?> record) => [
    for (final k in key)
      if (record[k] != null) '$k ${record[k]}',
  ].join(', ');
}

const _text = FieldForm.text, _flag = FieldForm.flag;
const _whole = FieldForm.whole, _number = FieldForm.number;
const _texts = FieldForm.texts;

/// The subjects of the declarations, by file name ([DeclarationSubject]).
/// The design of game content from data in docs/superpowers/specs gives the
/// meaning of each field.
const declarationSubjects = {
  'seasons.yml': DeclarationSubject(
    'seasons.yml',
    key: ['id'],
    fields: {
      'id': _text, 'label': _text, 'title': _text, 'exe': _text, //
      'archive_prefix': _text, 'key': _text, 'engine': _text,
      'base': _text, 'follows': _text,
      'new_game_save': _text, 'menu_text_script': _text,
      'shared_store': _flag, 'extra_roots': _texts,
      'previous_game_saves': _texts, 'removed': _flag,
    },
    required: {
      'id', 'label', 'title', 'exe', 'archive_prefix', 'key', 'engine', //
      'base',
      'menu_text_script',
    },
  ),
  'builds.yml': DeclarationSubject(
    'builds.yml',
    key: ['season', 'sha256'],
    fields: {
      'season': _text, 'sha256': _text, 'store': _text, 'version': _text, //
      'removed': _flag,
    },
    required: {'season', 'sha256', 'store', 'version'},
  ),
  'slices.yml': DeclarationSubject(
    'slices.yml',
    key: ['name'],
    fields: {
      'name': _text, 'season': _text, 'scope': _text, 'label': _text, //
      'episode': _text, 'scene': _text, 'with_scenes': _texts,
      'variants': _texts, 'start': _text, 'start_script': _text,
      'choice_logs': _texts,
      'replaces': _text, 'removed': _flag,
    },
    required: {'name', 'season', 'scope'},
  ),
  'variants.yml': DeclarationSubject(
    'variants.yml',
    key: ['variant', 'option', 'season'],
    fields: {
      'variant': _text, 'option': _text, 'season': _text, 'label': _text, //
      'default': _flag, 'optional': _flag, 'made_by_default': _flag,
      'overlay': _text, 'reuses': _text, 'sets': _texts, 'property': _text,
      'values': FieldForm.wholes, 'new_game': _whole, 'removed': _flag,
      'start_agent': _text, 'start_values': FieldForm.named,
    },
    required: {'variant'},
  ),
  'starts.yml': DeclarationSubject(
    'starts.yml',
    key: ['start', 'agent'],
    fields: {
      'start': _text, 'agent': _text, 'values': FieldForm.named, //
      'removed': _flag,
    },
    required: {'start', 'agent', 'values'},
  ),
  'estimates.yml': DeclarationSubject(
    'estimates.yml',
    key: ['season', 'slice', 'variant', 'option'],
    fields: {
      'season': _text, 'slice': _text, 'variant': _text, 'option': _text, //
      'overlay_bytes': _whole, 'balanced_bytes': _whole,
      'balance_bytes': _whole, 'staging_bytes': _whole, 'build_bytes': _whole,
      'spare_bytes': _whole, 'overlay_minutes': _number,
      'balance_minutes': _number, 'first_minutes': _number,
      'removed': _flag,
    },
  ),
  'settings_rows.yml': DeclarationSubject(
    'settings_rows.yml',
    key: ['season', 'page', 'option'],
    fields: {
      'season': _text, 'page': _text, 'option': _text, 'after': _text, //
      'removed': _flag,
    },
    required: {'season', 'page', 'option'},
  ),
};

/// The records of one declaration file as read, before the merge.
typedef DeclarationFile = ({
  String path,
  DeclarationSubject subject,
  List<Map<String, Object?>> records,
});

/// Reads the declaration files of the mod folder [dir]: each `*.yml` at its
/// root but `metadata.yml`, in the order of [declarationSubjects]. Adds a
/// line to [problems] for a file of no subject, a file that is not a list of
/// records, a record without its key, a field the subject does not know and
/// a value of the wrong form, and leaves that record out.
List<DeclarationFile> readDeclarationFiles(String dir, List<String> problems) {
  final folder = Directory(dir);
  if (!folder.existsSync()) return const [];
  final names = {
    for (final e in folder.listSync().whereType<File>())
      e.uri.pathSegments.last,
  };
  for (final n in names) {
    if (n.endsWith('.yml') &&
        n != 'metadata.yml' &&
        !declarationSubjects.containsKey(n)) {
      problems.add(
        '$dir/$n: no declarations of this name. The files are '
        '${declarationSubjects.keys.join(', ')}.',
      );
    }
  }
  return [
    for (final subject in declarationSubjects.values)
      if (names.contains(subject.file))
        _readFile('$dir/${subject.file}', subject, problems),
  ];
}

DeclarationFile _readFile(
  String path,
  DeclarationSubject subject,
  List<String> problems,
) {
  final records = <Map<String, Object?>>[];
  Object? doc;
  try {
    doc = loadYaml(readText(File(path)));
  } on YamlException catch (e) {
    problems.add('$path: not YAML (${e.message}).');
  }
  if (doc != null && doc is! List) {
    problems.add('$path: not a list of records.');
    doc = null;
  }
  var index = 0;
  for (final r in (doc as List?) ?? const []) {
    index++;
    if (r is! Map) {
      problems.add('$path: record $index is not a map of fields.');
      continue;
    }
    final record = <String, Object?>{};
    var ok = true;
    for (final MapEntry(:key, :value) in r.entries) {
      final form = subject.fields['$key'];
      if (form == null) {
        problems.add(
          '$path: record $index has the field $key, which '
          '${subject.file} does not know.',
        );
        ok = false;
        continue;
      }
      final v = _value(value, form);
      if (v == null) {
        problems.add('$path: record $index: $key is not ${_formWords[form]}.');
        ok = false;
        continue;
      }
      record['$key'] = v;
    }
    for (final k in subject.key) {
      if (record[k] == null && subject.required.contains(k)) {
        problems.add('$path: record $index has no $k.');
        ok = false;
      }
    }
    if (ok) records.add(record);
  }
  return (path: path, subject: subject, records: records);
}

const _formWords = {
  FieldForm.text: 'a text',
  FieldForm.flag: 'true or false',
  FieldForm.whole: 'a whole number',
  FieldForm.number: 'a number',
  FieldForm.texts: 'a list of texts',
  FieldForm.wholes: 'a list of whole numbers',
  FieldForm.scalar: 'a text, a number or true or false',
  FieldForm.named: 'a map of names to texts, numbers or true or false',
};

/// [v] in the form [form], or null when it has another.
Object? _value(Object? v, FieldForm form) => switch (form) {
  FieldForm.text when v is String => v,
  FieldForm.text when v is num => '$v',
  FieldForm.flag when v is bool => v,
  FieldForm.whole when v is int => v,
  FieldForm.number when v is num => v.toDouble(),
  FieldForm.texts when v is List && v.every((e) => e is String || e is num) =>
    List<String>.unmodifiable([for (final e in v) '$e']),
  FieldForm.wholes when v is List && v.every((e) => e is int) =>
    List<int>.unmodifiable(v.cast<int>()),
  FieldForm.scalar when v is String || v is num || v is bool => v,
  FieldForm.named
      when v is Map &&
          v.values.every((e) => e is String || e is num || e is bool) =>
    Map<String, Object>.unmodifiable({
      for (final MapEntry(:key, :value) in v.entries) '$key': value as Object,
    }),
  _ => null,
};
