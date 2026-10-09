import 'dart:io';

import '../archive/tta4.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';
import '../io/game_install.dart';
import 'resdesc.dart';
import 'search_order.dart';

class MountedArchive {
  MountedArchive(this.path, this.set, this.archive, this.rank);
  final String path;
  final ArchiveSet? set;
  final Tta4Archive archive;

  /// Position in the search order; 0 = highest precedence.
  final int rank;
  String get fileName => baseName(path);
}

class FileCopy {
  FileCopy(this.mount, this.entry);
  final MountedArchive mount;
  final Tta4Entry entry;
  String get name => entry.name;
  ByteSource open() => mount.archive.open(entry);
}

/// One season's archives mounted in the game's search order.
class GameVfs {
  GameVfs._(
    this.sets,
    this.mounts,
    this.missingArchives,
    this.unmountedArchives,
    this._index,
  );

  static GameVfs mount(GameInstall install, {Set<String>? enabledSets}) {
    final registered = [
      for (final p in install.resdescPaths())
        ...readResdesc(
          File(p).readAsBytesSync(),
          install.cipher,
          descriptor: baseName(p),
        ),
    ];
    final sets = dedupeSets(registered);
    final onDisk = {
      for (final p in install.archivePaths()) baseName(p).toLowerCase(): p,
    };
    // Every archive any descriptor names, including superseded duplicates:
    // those are unmounted, not unregistered.
    final referenced = {
      for (final s in registered) ...s.archives.map((a) => a.toLowerCase()),
    };
    final order = resolveSearchOrder(sets, enabledSets: enabledSets);
    final mounts = <MountedArchive>[];
    final missing = <String>[];
    final mountedNames = <String>{};
    for (final (set, archive) in order) {
      final path = onDisk[archive.toLowerCase()];
      if (path == null) {
        missing.add(archive);
        continue;
      }
      if (!mountedNames.add(archive.toLowerCase())) continue;
      mounts.add(
        MountedArchive(path, set, install.openArchive(path), mounts.length),
      );
    }
    for (final entry in onDisk.entries) {
      if (!referenced.contains(entry.key)) {
        mounts.add(
          MountedArchive(
            entry.value,
            null,
            install.openArchive(entry.value),
            mounts.length,
          ),
        );
        mountedNames.add(entry.key);
      }
    }
    final unmounted = [
      for (final e in onDisk.entries)
        if (!mountedNames.contains(e.key)) baseName(e.value),
    ];
    final index = <int, List<FileCopy>>{};
    for (final m in mounts) {
      for (final e in m.archive.entries) {
        index.putIfAbsent(e.nameCrc, () => []).add(FileCopy(m, e));
      }
    }
    return GameVfs._(
      sets,
      List.unmodifiable(mounts),
      missing,
      unmounted,
      index,
    );
  }

  final List<ArchiveSet> sets;
  final List<MountedArchive> mounts;
  final List<String> missingArchives;
  final List<String> unmountedArchives;
  final Map<int, List<FileCopy>> _index;

  List<FileCopy> copies(String name) => _index[crc64OfName(name)] ?? const [];
  FileCopy? resolve(String name) => copies(name).firstOrNull;
  Iterable<List<FileCopy>> allCopies() => _index.values;

  void close() {
    for (final m in mounts) {
      m.archive.close();
    }
  }
}
