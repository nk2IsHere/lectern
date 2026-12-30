import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_archive/prismarine_archive.dart';

import 'mod_checks.dart';
import 'mod_paths.dart';
import 'zip_listing.dart';

/// A mod that passed every check, in a staging folder beside the mods.
/// [ModInstaller.place] puts it into place and [ModInstaller.discard] deletes
/// it.
final class StagedMod {
  const StagedMod(this.mod, this.staging, this.warnings, this.replaces);

  /// The mod as it reads from the staging folder.
  final PlayerMod mod;

  /// The staging folder, which holds the mod's folder.
  final String staging;
  final List<String> warnings;

  /// The installed mod with the same id, or null.
  final PlayerMod? replaces;
}

/// Installs the mods of the player into the folder [root].
final class ModInstaller {
  const ModInstaller({
    required this.root,
    required this.game,
    this.reserved = const {},
    this.screens,
  });

  /// The installer of the player and the tools for the game folder [game]
  /// and the mods folder [root], by default those of the data folder.
  factory ModInstaller.standard({String? root, String? game}) {
    final g = game ?? gameDir();
    return ModInstaller(
      root: root ?? playerModsDir(),
      game: g,
      reserved: _taken(g),
      screens: _checkScreen,
    );
  }

  /// The folder of the player's mods.
  final String root;

  /// The game folder that the mods are checked against.
  final String game;

  /// The ids that a mod may not have, those of Lectern's own overlays.
  final Set<String> reserved;

  /// The check of a screen file, null for none. An isolate receives it, so
  /// it is a function without captured state.
  final ModScreenCheck? screens;

  static String? _checkScreen(String path, String text) => checkModScreen(text);

  static const _stagingPrefix = '.staging';

  static Set<String> _taken(String game) {
    Iterable<String> folders(String dir) sync* {
      final d = Directory(dir);
      if (!d.existsSync()) return;
      for (final e in listSlashed(d)) {
        final n = baseNameOf(e.path);
        if (e is Directory) yield n;
        if (e is File && n.endsWith('.yml')) yield n.substring(0, n.length - 4);
      }
    }

    final repo = mcsmRoot();
    Declarations? declared;
    try {
      declared = gameDeclarations();
    } on Object {
      declared = null;
    }
    return {
      'ui',
      'hdr',
      'vibrant',
      'base',
      ...folders(game),
      if (repo != null) ...folders('$repo/mods'),
      for (final s in declared?.seasons ?? const <DeclaredSeason>[]) s.id,
      for (final s in declared?.slices ?? const <DeclaredSlice>[]) s.name,
    };
  }

  /// Checks the zip or the folder [source] on a worker isolate as [stage]
  /// does.
  Future<StagedMod> stageInBackground(String source) => Isolate.run(() {
    try {
      return stage(source);
    } finally {
      SliceOverlays.forgetAll();
    }
  }, debugName: 'mod install');

  /// Unpacks the zip or copies the folder [source] into a staging folder in
  /// [root] and checks it. Throws a [ModRefused], which leaves nothing
  /// behind.
  StagedMod stage(String source) {
    source = slashed(source);
    _sweep();
    final staging =
        '$root/$_stagingPrefix-${DateTime.now().microsecondsSinceEpoch}';
    try {
      return switch (FileSystemEntity.typeSync(source)) {
        FileSystemEntityType.directory => _staged(
          _FolderSource(source, slashed(root)),
          staging,
        ),
        FileSystemEntityType.file => _staged(_ZipSource.open(source), staging),
        _ => throw ModRefused('Lectern found no file or folder at $source.'),
      };
    } on ModRefused {
      _delete(staging);
      rethrow;
    } on Exception catch (e) {
      _delete(staging);
      final why = switch (e) {
        FileSystemException(:final message, :final osError) =>
          osError?.message ?? message,
        ArchiveException(:final message) => message,
        _ => '$e',
      };
      throw ModRefused('Lectern could not read the mod. $why');
    }
  }

  StagedMod _staged(_Source source, String staging) {
    try {
      final (base, id) = _baseOf(source);
      if (!PlayerMods.idForm.hasMatch(id)) {
        throw ModRefused(
          'The ${source.kind} "$id" cannot be the name of a mod. Rename it to '
          'lower-case letters, digits and "_" alone.',
        );
      }
      if (reserved.contains(id)) {
        throw ModRefused(
          'The name "$id" belongs to Lectern. Rename the mod\'s folder.',
        );
      }
      final dir = '$staging/$id';
      var total = 0;
      void count(int bytes) {
        total += bytes;
        if (total > playerModMaxBytes) {
          throw ModRefused(
            'The mod is larger than ${playerModMaxBytes >> 30} GB.',
          );
        }
      }

      final files = [
        for (final f in source.files)
          if (!f.path.startsWith(base))
            throw ModRefused(
              'The file ${f.path} is outside the folder of the mod.',
            )
          else if (f.path.substring(base.length) case final path
              when !isProgramSource(path))
            (path: path, size: f.size, at: f.at),
      ];
      // A mod for a newer API may hold files that this version does not know.
      _refuseProblem(
        _write(source, files, SliceOverlays.metadataFile, dir),
        newerOnly: true,
      );
      final paths = ModPathSet();
      for (final f in files) {
        paths.add(f.path);
        checkModFile(f.path, f.size);
        count(f.size);
      }
      // The sizes above are what the source says. The second count is over
      // the bytes that it gives.
      total = 0;
      for (final f in files) {
        final bytes = source.read(f.at);
        checkModFile(f.path, bytes.length);
        count(bytes.length);
        checkModContent(f.path, bytes, screens);
        File('$dir/${f.path}')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(bytes);
      }
      final installed = Directory('$root/$id').existsSync()
          ? PlayerMods.read('$root/$id')
          : null;
      final mod = PlayerMods.read(dir);
      _refuseProblem(mod);
      return StagedMod(
        mod,
        staging,
        checkModAgainstGame(mod, dir, game),
        installed,
      );
    } finally {
      source.close();
    }
  }

  /// Writes the metadata file [name] of [files] into [dir] and reads the mod.
  static PlayerMod _write(
    _Source source,
    List<_SourceFile> files,
    String name,
    String dir,
  ) {
    final f = files.firstWhere((f) => f.path == name);
    checkModFile(name, f.size);
    File('$dir/$name')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(source.read(f.at));
    return PlayerMods.read(dir);
  }

  static void _refuseProblem(PlayerMod mod, {bool newerOnly = false}) {
    final p = mod.problem;
    if (p == null || newerOnly && !mod.needsNewer) return;
    throw ModRefused(
      mod.needsNewer ? '$p Update Lectern in Settings, Game.' : p,
    );
  }

  /// The path before the mod's files in [source], empty or with a slash at
  /// its end, and the mod's id.
  static (String, String) _baseOf(_Source source) {
    const meta = SliceOverlays.metadataFile;
    final paths = [for (final f in source.files) f.path];
    if (paths.contains(meta)) return ('', source.name);
    final tops = {for (final p in paths) p.split('/').first};
    if (tops.length == 1 && paths.contains('${tops.single}/$meta')) {
      return ('${tops.single}/', tops.single);
    }
    for (final p in paths) {
      if (p.toLowerCase() == meta ||
          tops.length == 1 && p.toLowerCase() == '${tops.single}/$meta') {
        throw ModRefused('Rename ${baseNameOf(p)} to $meta.');
      }
    }
    final mods = paths.where((p) => p.endsWith('/$meta')).length;
    throw ModRefused(
      mods > 1
          ? 'The ${source.kind} holds more than one mod. Add each mod alone.'
          : mods == 1
          ? 'The ${source.kind} holds other files beside the folder of the '
                'mod. Add the folder with $meta in it.'
          : 'The ${source.kind} holds no mod. A mod has a file $meta in its '
                'folder.',
    );
  }

  /// Puts [staged] into place with its switch on. The files of an installed
  /// version go, its place in the order and its options stay.
  void place(StagedMod staged) {
    final id = staged.mod.id, to = '$root/$id';
    final old = '${staged.staging}/.old';
    try {
      final had = Directory(to).existsSync();
      if (had) renameFolder(to, old);
      try {
        renameFolder(staged.mod.dir, to);
      } on FileSystemException {
        if (had) renameFolder(old, to);
        rethrow;
      }
    } on FileSystemException catch (e) {
      throw ModRefused(
        'Lectern could not write the mod. ${e.osError?.message ?? e.message}',
      );
    } finally {
      _delete(staged.staging);
    }
    _deletePrepared(id);
    // The mark was for the files that were there before.
    ModTrust.dropOwn(to);
    PlayerMods.forget();
    PlayerMods.clearErrors(id);
    PlayerMods.add(id, on: true);
  }

  /// Deletes the staging folder of [staged].
  void discard(StagedMod staged) => _delete(staged.staging);

  /// Deletes the mod [id] with its prepared textures, options and errors.
  void remove(String id) {
    final gone = '$root/$_stagingPrefix-removed-$id';
    _delete(gone);
    try {
      if (Directory('$root/$id').existsSync()) {
        renameFolder('$root/$id', gone);
      }
    } on FileSystemException catch (e) {
      throw ModRefused(
        'Lectern could not remove the mod. '
        '${e.osError?.message ?? e.message}',
      );
    }
    ModTrust.forget('$root/$id');
    PlayerMods.drop(id);
    _delete(gone);
    _deletePrepared(id);
  }

  /// Deletes the prepared textures of the mod [id] and those of a run that
  /// ended early.
  void _deletePrepared(String id) {
    for (final end in ['', '.part']) {
      _delete('$root/${PlayerMods.preparedFolder}/$id$end');
    }
  }

  /// Deletes the staging folders that an ended run left.
  void _sweep() {
    final d = Directory(root);
    if (!d.existsSync()) return;
    for (final e in listSlashed(d)) {
      if (e is Directory && baseNameOf(e.path).startsWith(_stagingPrefix)) {
        _delete(e.path);
      }
    }
  }

  static void _delete(String dir) {
    try {
      final d = Directory(dir);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // The next install deletes it.
    }
  }
}

typedef _SourceFile = ({String path, int size, int at});

/// The files of a mod before the install.
abstract interface class _Source {
  /// The word for it in a message.
  String get kind;

  /// The name of the zip without its extension or of the folder.
  String get name;
  List<_SourceFile> get files;

  Uint8List read(int at);
  void close();
}

final class _FolderSource implements _Source {
  _FolderSource(this.dir, String root) {
    if ('$root/'.startsWith('$dir/')) {
      throw const ModRefused('This folder holds the mods of Lectern itself.');
    }
    _walk(Directory(dir));
  }

  final String dir;
  final _files = <File>[];
  @override
  final files = <_SourceFile>[];

  void _walk(Directory d) {
    for (final e in d.listSync(followLinks: false)) {
      final path = slashed(e.path).substring(dir.length + 1);
      if (isStrayPath(path)) continue;
      checkModPath(path);
      switch (e) {
        case Link():
          throw ModRefused('The path $path is a link. A mod holds files.');
        case final Directory sub:
          _walk(sub);
        case final File f:
          files.add((path: path, size: f.lengthSync(), at: _files.length));
          _files.add(f);
      }
      if (_files.length > _maxFiles) throw _tooMany;
    }
  }

  @override
  String get kind => 'folder';
  @override
  String get name => baseNameOf(dir);
  @override
  Uint8List read(int at) => _files[at].readAsBytesSync();
  @override
  void close() {}
}

const _maxFiles = 100000;
const _tooMany = ModRefused('The mod holds more than $_maxFiles files.');

final class _ZipSource implements _Source {
  _ZipSource._(this.path, this._archive, this.files);

  factory _ZipSource.open(String path) {
    final List<ZipEntry> entries;
    try {
      entries = listZip(path);
    } on ZipFormatError {
      throw const ModRefused(
        'The file is not a zip archive or it is damaged. Add the zip or the '
        'folder of a mod.',
      );
    }
    if (entries.length > _maxFiles) throw _tooMany;
    final kept = <ZipEntry>[];
    for (final e in entries) {
      final folder = e.name.endsWith('/');
      checkModPath(folder ? e.name.substring(0, e.name.length - 1) : e.name);
      if (e.link) {
        throw ModRefused('The path ${e.name} is a link. A mod holds files.');
      }
      if (isStrayPath(e.name) || folder) continue;
      if (e.encrypted) {
        throw const ModRefused(
          'The zip has a password. Make it again without one.',
        );
      }
      kept.add(e);
    }
    final set = ModPathSet();
    for (final e in kept) {
      set.add(e.name);
    }
    final archive = Archive.open(path);
    final files = <_SourceFile>[];
    for (final e in kept) {
      final at = archive.find(e.name);
      // Both readers must see the same files.
      if (at == null ||
          archive.name(at) != e.name ||
          archive.size(at) != e.size) {
        archive.close();
        throw const ModRefused('The zip is damaged. Its lists do not match.');
      }
      files.add((path: e.name, size: e.size, at: at));
    }
    return _ZipSource._(path, archive, files);
  }

  final String path;
  final Archive _archive;
  @override
  final List<_SourceFile> files;

  @override
  String get kind => 'zip';
  @override
  String get name {
    final n = baseNameOf(path);
    final dot = n.lastIndexOf('.');
    return dot < 1 ? n : n.substring(0, dot);
  }

  // The archive gives exactly the bytes that its list says, and it fails
  // when the packed data holds fewer or its checksum differs.
  @override
  Uint8List read(int at) => _archive.read(at);
  @override
  void close() => _archive.close();
}
