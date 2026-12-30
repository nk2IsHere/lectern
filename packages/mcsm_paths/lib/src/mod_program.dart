import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../mcsm_paths.dart' show mcsmPath;
import 'replace_file.dart';
import 'slashed.dart';

/// What a mod's `metadata.yml` says about its program: the number of Lectern's
/// interface for programs and the version of Dart that made it. The number is 0
/// and the version empty where the file does not say it.
final class ModProgram {
  const ModProgram({this.api = 0, this.dart = ''});

  /// Reads [value], the key `program` of a `metadata.yml`.
  factory ModProgram.of(Object? value) => value is Map
      ? ModProgram(
          api: switch (value['api']) {
            final int n => n,
            _ => 0,
          },
          dart: '${value['dart'] ?? ''}'.trim(),
        )
      : const ModProgram();

  final int api;
  final String dart;

  /// The file with the code of a compiled mod.
  static const file = 'program.dill';

  /// The folder with the author's code, which a finished mod does not have.
  static const source = 'program';

  /// The number of the interface that this Lectern has for programs, that of
  /// `modApi` in `lectern_mod`.
  static const lecternApi = 1;

  /// The version of the Dart that runs this Lectern.
  static final String lecternDart = Platform.version.split(' ').first;

  /// Whether the program was made for this version of Lectern.
  bool get fits => api == lecternApi && dart == lecternDart;

  /// The whole SHA-256 of a program's [bytes].
  static String hashOf(Uint8List bytes) => '${sha256.convert(bytes)}';

  // alloc-cold: a change of the mods.
  /// The hash of the program in the mod's folder [dir], or null without one.
  static String? hashIn(String dir) {
    try {
      final f = File('$dir/$file');
      return f.existsSync() ? hashOf(f.readAsBytesSync()) : null;
    } on FileSystemException {
      return null;
    }
  }
}

/// The programs that the player trusts.
///
/// A program can do everything on the computer, so no code of one runs before
/// the player said yes to that very file. The answer belongs to the hash of the
/// file. It is kept outside of the folder of the mods, so a folder that somebody
/// copies there cannot bring its own answer.
abstract final class ModTrust {
  /// The file of the answers in the data folder. A test sets it.
  static String? path;
  static String get _path => path ?? mcsmPath('trusted_programs.json');

  /// Whether the player trusts the program with the hash [hash].
  static bool has(String hash) =>
      _trusted.containsKey(hash) || _own.containsValue(hash);

  /// Whether the player trusted some program of the mod in the folder [dir]
  /// before.
  static bool knows(String dir) =>
      _trusted.containsValue(baseNameOf(dir)) || isOwn(dir);

  /// Keeps that the player trusts the program with the hash [hash] of the mod
  /// in the folder [dir].
  static void add(String dir, String hash) {
    if (!has(hash)) _write({..._trusted, hash: baseNameOf(dir)}, _own);
  }

  /// Forgets everything about the mod in the folder [dir], which is removed.
  static void forget(String dir) => _write(
    _trusted..removeWhere((_, id) => id == baseNameOf(dir)),
    _own..remove(slashed(dir)),
  );

  /// Whether the player marked the mod's folder [dir] as own work.
  static bool isOwn(String dir) => _own.containsKey(slashed(dir));

  /// Marks the mod's folder [dir] with the program [hash] as the player's own
  /// work. The player confirms no later program of it. Lectern calls this again
  /// after a change, and only while Developer Options is on.
  static void setOwn(String dir, String hash) {
    final own = _own, at = slashed(dir);
    if (own[at] == hash) return;
    _write(_trusted, {...own, at: hash});
  }

  /// Takes the mark of [setOwn] away. The program that is in the folder [dir]
  /// now keeps the player's trust with [keeps].
  static void dropOwn(String dir, {bool keeps = false}) {
    final own = _own, hash = own.remove(slashed(dir));
    if (hash == null) return;
    _write({..._trusted, if (keeps) hash: baseNameOf(dir)}, own);
  }

  // alloc-cold: a change of the mods.
  /// The trusted programs, each with the id of its mod.
  static Map<String, String> get _trusted => _texts('trusted');

  // alloc-cold: a change of the mods.
  /// The folders of the player's own work, each with its last program.
  static Map<String, String> get _own => _texts('own');

  static Map<String, String> _texts(String key) => switch (_read()[key]) {
    final Map m => {
      for (final MapEntry(:key, :value) in m.entries)
        if (value is String) '$key': value,
    },
    _ => {},
  };

  static void _write(Map<String, String> trusted, Map<String, String> own) {
    final tmp = File('$_path.tmp')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        const JsonEncoder.withIndent(
          ' ',
        ).convert({'trusted': trusted, 'own': own}),
      );
    replaceFile(tmp.path, _path);
  }

  static Map<String, Object?> _read() {
    try {
      final j = jsonDecode(File(_path).readAsStringSync());
      return j is Map<String, Object?> ? j : {};
    } on Exception {
      return {};
    }
  }
}
