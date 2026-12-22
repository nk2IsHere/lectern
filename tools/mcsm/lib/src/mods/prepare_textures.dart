// Makes the textures of a player's mod ready for the GPU, each in the form
// of the game's texture that it replaces.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../work_pool.dart';
import 'original_texture.dart';
import 'pack_picture.dart';

/// One file of a mod with the places of its prepared forms under the mod's
/// prepared folder and the textures that they replace.
typedef _Job = ({ModTexture source, List<(String, OriginalTexture)> targets});

/// The count of the files that [prepareTextures] made and the files that it
/// left out, each with its reason.
typedef PreparedRun = ({int made, Map<String, String> left});

/// Prepares the textures of [m] for the game folder [game] on [workers]
/// isolates. The prepared folder is put in place whole once every texture
/// is done, and the author's files stay as they are. A run that ended early
/// leaves its finished textures, which the next run for the same files keeps.
/// [progress] gets the count of the textures done, the count of all and the
/// file in work.
Future<PreparedRun> prepareTextures(
  PlayerMod m,
  String game, {
  int? workers,
  void Function(int done, int all, String rel)? progress,
}) async {
  final stamp = ModTextures.stampOf(m, game);
  final left = <String, String>{};
  final jobs = _jobsOf(m, game, left);
  final to = m.prepared, part = '$to.part';
  final begun = File('$part/begun');
  if (!begun.existsSync() || begun.readAsStringSync() != stamp) {
    _delete(part);
    Directory(part).createSync(recursive: true);
    begun.writeAsStringSync(stamp);
  }
  final width = min(workers ?? defaultThreads(), max(1, jobs.length));
  final threads = max(1, Platform.numberOfProcessors ~/ width);
  final pool = await WorkPool.start(
    null,
    _work,
    workers: width > 1 ? width : 0,
  );
  var made = 0;
  try {
    await pool.run(
      jobs.length,
      (i) => PoolJob('prepare', const [], (
        path: jobs[i].source.file.path,
        threads: threads,
        targets: [for (final (rel, t) in jobs[i].targets) ('$part/$rel', t)],
      )),
      (i, out, error, stack) {
        final rel = jobs[i].source.rel;
        if (error != null) Error.throwWithStackTrace(error, stack!);
        if (out!.value case final String reason) {
          left[rel] = reason;
        } else {
          made++;
        }
        progress?.call(i + 1, jobs.length, rel);
      },
    );
    File('$part/${ModTextures.record}').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({'stamp': stamp, 'left': left}),
    );
    _writeForms(part);
    begun.deleteSync();
    await pool.close();
    _delete(to);
    renameFolder(part, to);
  } catch (_) {
    await pool.close();
    _delete(part);
    rethrow;
  }
  return (made: made, left: left);
}

/// Writes [ModTextures.forms] beside each `textures/` under [dir].
void _writeForms(String dir) {
  final forms = <String, Map<String, List<int>>>{};
  for (final f in Directory(dir).listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.ktx2')) continue;
    final open = f.openSync();
    final ByteData head;
    try {
      head = ByteData.sublistView(open.readSync(44));
    } finally {
      open.closeSync();
    }
    // The KTX2 header: vkFormat at 12, the width at 20, the height at 24 and
    // the count of the levels at 40.
    int at(int offset) => head.getUint32(offset, Endian.little);
    final name = baseNameOf(slashed(f.path));
    (forms[f.parent.parent.path] ??= {})[name.substring(0, name.length - 5)] = [
      at(20),
      at(24),
      at(12),
      at(40),
    ];
  }
  for (final MapEntry(key: folder, value: textures) in forms.entries) {
    File(
      '$folder/${ModTextures.forms}',
    ).writeAsStringSync(jsonEncode(textures));
  }
}

void _delete(String dir) {
  final d = Directory(dir);
  if (d.existsSync()) d.deleteSync(recursive: true);
}

const Map<String, PoolWork> _work = {'prepare': _prepare};

/// Writes the prepared forms of one picture. The output's value is the
/// reason for a picture that is left out.
PoolOutput _prepare(PoolContext c, PoolJob job) {
  final (
    :path,
    :threads,
    :targets,
  ) = job.args!
      as ({String path, int threads, List<(String, OriginalTexture)> targets});
  // An earlier run made them.
  if (targets.every((t) => File(t.$1).existsSync())) {
    return PoolOutput(const []);
  }
  try {
    final picture = PackPicture.read(path, threads: threads);
    final files = [for (final (to, t) in targets) (to, picture.replacing(t))];
    for (final (to, bytes) in files) {
      final half = '$to.half';
      File(half)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes)
        ..renameSync(to);
    }
    return PoolOutput(const []);
  } on PictureRefused catch (e) {
    return PoolOutput(const [], e.reason);
  }
}

/// The jobs for the textures of [m]. A texture that several overlays of the
/// game hold in different forms gets a file for each form, in the folder of
/// the overlay's name, which wins over the mod's own for that overlay.
List<_Job> _jobsOf(PlayerMod m, String game, Map<String, String> left) {
  final stems = <String, Map<String, (String, GameFile)>>{};
  Map<String, (String, GameFile)> texturesOf(String overlay) =>
      stems[overlay] ??= {
        for (final e in overlayEntries('$game/$overlay', 'textures'))
          if ((e.file, baseNameOf(e.rel)) case (
            final f?,
            final n,
          ) when n.endsWith('.ktx2'))
            n.substring(0, n.length - 5).toLowerCase(): (
              n.substring(0, n.length - 5),
              f,
            ),
      };
  final overlays = <String, ({List<String> on, List<String> beneath})>{};
  ({List<String> on, List<String> beneath}) overlaysOf(String name) =>
      overlays[name] ??= ModTextures.overlaysOf(game, name);

  final sources = ModTextures.of(m);
  // A folder for an episode comes before the one for its season, and the
  // mod's own is last.
  int rank(ModTexture t) =>
      t.scope.isEmpty ? 1 << 20 : overlaysOf(t.scope).on.length;
  final order = [
    for (final (i, t) in sources.indexed) (rank(t), i, t),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));

  final covered = <(String, String)>{};
  final jobs = <_Job>[];
  for (final (_, _, source) in order) {
    final stem = source.stem.toLowerCase();
    final targets = <String, OriginalTexture>{};
    var known = false;
    // The first texture found gives the mod's own file.
    void take(String overlay, (String, GameFile) held) {
      final t = OriginalTexture.read(held.$1, held.$2);
      if (targets.isNotEmpty && targets.values.first.key == t.key) return;
      final at = targets.isEmpty ? source.scope : overlay;
      final folder = at.isEmpty ? 'textures' : '$at/textures';
      targets['$folder/${held.$1}.ktx2'] ??= t;
    }

    for (final d in source.scope.isEmpty ? m.dependencies : [source.scope]) {
      final (:on, :beneath) = overlaysOf(d);
      var own = false;
      for (final overlay in on) {
        final held = texturesOf(overlay)[stem];
        if (held == null) continue;
        own = true;
        if (covered.add((overlay, stem))) take(overlay, held);
      }
      if (!own) {
        final held = beneath
            .map((overlay) => texturesOf(overlay)[stem])
            .nonNulls
            .firstOrNull;
        if (held != null) take(d, held);
        own = held != null;
      }
      known |= own;
    }
    if (targets.isNotEmpty) {
      jobs.add((
        source: source,
        targets: [for (final e in targets.entries) (e.key, e.value)],
      ));
    } else if (!known) {
      left[source.rel] = 'The game has no texture of this name.';
    }
  }
  return jobs;
}
