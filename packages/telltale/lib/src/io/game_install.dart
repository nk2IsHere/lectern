import 'dart:io';
import 'dart:typed_data';

import '../archive/tta4.dart';
import '../container/container.dart';
import '../crypto/blowfish.dart';
import '../errors.dart';
import '../game/profile.dart';
import 'file_byte_source.dart';

String baseName(String path) =>
    path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);

/// An original game install directory (contains the exe and `Archives/`).
class GameInstall {
  GameInstall._(this.dir, this.profile, this._exePath)
    : cipher = profile.newCipher();

  /// Opens [dir] as the install of [season], whose exe must be there, or
  /// else of the first of [seasons] whose exe is there.
  factory GameInstall.open(
    String dir, {
    GameProfile? season,
    List<GameProfile> seasons = const [],
  }) {
    final d = Directory(dir);
    if (!d.existsSync()) {
      throw ArgumentError.value(dir, 'dir', 'does not exist');
    }
    final files = {
      for (final e in d.listSync().whereType<File>())
        baseName(e.path).toLowerCase(): e.path,
    };
    for (final p in season == null ? seasons : [season]) {
      final exe = files[p.exeName.toLowerCase()];
      if (exe != null) return GameInstall._(dir, p, exe);
    }
    if (season != null) {
      throw ArgumentError.value(
        dir,
        'dir',
        'not a ${season.title} install (no ${season.exeName})',
      );
    }
    throw ArgumentError.value(
      dir,
      'dir',
      'not an install of a declared season (no '
          '${seasons.map((p) => p.exeName).join(' or ')})',
    );
  }

  final String dir;
  final GameProfile profile;
  final Blowfish cipher;
  final String _exePath;

  String get archivesDir => '$dir${Platform.pathSeparator}Archives';

  List<String> _list(bool Function(String lowerName) keep) {
    final d = Directory(archivesDir);
    if (!d.existsSync()) return const [];
    return d
        .listSync()
        .whereType<File>()
        .map((f) => f.path)
        .where((p) => keep(baseName(p).toLowerCase()))
        .toList()
      ..sort();
  }

  List<String> archivePaths() => _list((n) => n.endsWith('.ttarch2'));
  List<String> luaPaths() => _list((n) => n.endsWith('.lua'));
  List<String> resdescPaths() =>
      _list((n) => n.endsWith('.lua') && n.startsWith('_resdesc_'));

  /// Reads a whole loose file (e.g. a resource descriptor). I/O failures
  /// become [TelltaleIoError].
  Uint8List readFile(String path) {
    try {
      return File(path).readAsBytesSync();
    } on FileSystemException catch (e) {
      throw TelltaleIoError(
        'cannot read: ${e.osError?.message ?? e.message}',
        source: path,
      );
    }
  }

  Uint8List readExecutable() => File(_exePath).readAsBytesSync();

  /// Opens and parses one archive. On failure the file handle is released.
  Tta4Archive openArchive(String path) {
    final file = FileByteSource.open(path);
    try {
      return Tta4Archive.parse(openContainer(file, decrypt: cipher.decrypt));
    } catch (_) {
      file.close();
      rethrow;
    }
  }
}
