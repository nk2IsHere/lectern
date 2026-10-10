import '../archive/tta4.dart';
import '../errors.dart';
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
    this.failedArchives,
    this._index,
  );

  /// Mounts every archive of [install] in search order. With [tolerant], an
  /// archive that cannot be opened is recorded in [failedArchives] and skipped
  /// instead of failing the whole mount.
  ///
  /// [enabledSets] limits the non-constant sets that are mounted (null: all).
  /// With [includeUnregistered] false, archives that no descriptor names are left
  /// unmounted, as in an episode boot; by default they are mounted last.
  static GameVfs mount(
    GameInstall install, {
    Set<String>? enabledSets,
    bool tolerant = false,
    bool includeUnregistered = true,
  }) {
    final failed = <String, String>{};
    MountedArchive? open(String path, ArchiveSet? set, int rank) {
      try {
        return MountedArchive(path, set, install.openArchive(path), rank);
      } on TelltaleFormatError catch (e) {
        if (!tolerant) rethrow;
        failed[baseName(path)] = e.toString();
        return null;
      }
    }

    final registered = [
      for (final p in install.resdescPaths())
        ...readResdesc(
          install.readFile(p),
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
      final m = open(path, set, mounts.length);
      if (m != null) mounts.add(m);
    }
    for (final entry in onDisk.entries) {
      if (includeUnregistered && !referenced.contains(entry.key)) {
        mountedNames.add(entry.key);
        final m = open(entry.value, null, mounts.length);
        if (m != null) mounts.add(m);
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
      failed,
      index,
    );
  }

  final List<ArchiveSet> sets;
  final List<MountedArchive> mounts;
  final List<String> missingArchives;
  final List<String> unmountedArchives;

  /// Archive file name → error, for archives a tolerant mount could not open.
  final Map<String, String> failedArchives;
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
