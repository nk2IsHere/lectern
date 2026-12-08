// `mcsm game import` takes in overlays from another computer, a whole game
// folder or single overlays (the overlay import design in
// docs/superpowers/specs). An overlay is rebased over this folder's season
// (game_rebase.dart). A season that this folder lacks comes in whole with
// its overlays as they are.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_foreign.dart';
import 'game_metadata.dart';
import 'game_rebase.dart' show recoverSwaps;

/// The overlays that [importOverlays] took in, those kept as they were and
/// those left out.
typedef ImportRun = ({
  List<String> taken,
  List<String> kept,
  List<String> left,
});

/// Takes the overlays of [from] (game folders or overlay folders) into the
/// game folder [game]. An overlay of the same name stays unless [replace].
/// [progress] gets `import <i>/<n> <name>` for each, then `<name> copying`
/// or `<name> rebuilding`, and `<season> copying` before a season that
/// comes in whole. [taken] runs after each overlay that is put in place,
/// before its line `<name>: taken in`.
Future<ImportRun> importOverlays(
  String game,
  List<String> from, {
  bool replace = false,
  String? commit,
  required StringSink out,
  void Function(String)? progress,
  Future<void> Function(String name)? taken,
}) async {
  Directory(game).createSync(recursive: true);
  for (final n in recoverSwaps(game)) {
    out.writeln('$n: put back after a stopped swap');
  }
  final work = <(String, String, String)>[]; // name, overlay, its folder
  for (final f in from.map(slashed)) {
    if (File('$f/${SliceOverlays.metadataFile}').existsSync()) {
      work.add((baseNameOf(f), f, folderOf(f)));
      continue;
    }
    // By name, an episode's overlay before its female Jesse's.
    final dirs = listSlashed(Directory(f)).whereType<Directory>().toList()
      ..sort((x, y) => x.path.compareTo(y.path));
    for (final d in dirs) {
      final name = baseNameOf(d.path);
      if (name.contains('.') || !SliceOverlays.playable(d.path)) continue;
      work.add((name, d.path, f));
    }
    // The pointers to mods (`ui.yml`) that this folder lacks, such as in a
    // new one. A relative path reads from the running release or checkout.
    for (final p in listSlashed(Directory(f)).whereType<File>()) {
      final name = baseNameOf(p.path);
      if (!name.endsWith('.yml') || File('$game/$name').existsSync()) continue;
      p.copySync('$game/$name');
      out.writeln('$name: copied');
    }
  }
  final took = <String>[], kept = <String>[], left = <String>[];
  Future<void> done(String name) async {
    await taken?.call(name);
    out.writeln('$name: taken in');
    took.add(name);
  }

  // The seasons copied whole, each to the folder that it came from.
  final copied = <String, String>{};
  for (final (i, (name, src, home)) in work.indexed) {
    progress?.call('import ${i + 1}/${work.length} $name');
    final meta = overlayMetadata(src);
    if (overlayFormat(meta) > gameFormat) {
      out.writeln(
        '$name: made by a newer version of the tools (format '
        '${overlayFormat(meta)}); left out',
      );
      left.add(name);
      continue;
    }
    if (Directory('$game/$name').existsSync() && !replace) {
      out.writeln('$name: this game folder has it; kept (--replace takes it)');
      kept.add(name);
      continue;
    }
    final deps = SliceOverlays.dependenciesOf(meta);
    // A season that this folder lacks comes in whole from beside the
    // overlay, which then reads what it read there, as do the overlays
    // taken in over it after.
    final missing = [
      for (final d in deps)
        if (!Directory('$game/$d').existsSync()) d,
    ];
    if (!missing.every((d) => Directory('$home/$d').existsSync())) {
      out.writeln(
        '$name: ${missing.join(', ')} is neither in this game folder nor '
        'beside it; left out',
      );
      left.add(name);
      continue;
    }
    for (final d in missing) {
      progress?.call('$d copying');
      _copyOverlay('$home/$d', game, d);
      copied[d] = home;
      out.writeln('$d: copied whole');
    }
    if (deps.isNotEmpty && deps.every((d) => copied[d] == home)) {
      progress?.call('$name copying');
      _copyOverlay(src, game, name);
      out.writeln('$name: copied whole over ${deps.join(', ')}');
      await done(name);
      continue;
    }
    progress?.call('$name rebuilding');
    var rebuilt = false;
    try {
      rebuilt = rebuildForeign(
        game,
        name,
        src: src,
        sources: [home],
        commit: commit,
        out: out,
      );
      if (!rebuilt) out.writeln('$name: left out');
    } on Object catch (e) {
      out.writeln('$name: the import stopped ($e); left out');
    }
    if (rebuilt) {
      await done(name);
    } else {
      left.add(name);
    }
  }
  return (taken: took, kept: kept, left: left);
}

/// Copies the overlay folder [src] into [game] as [name]. It goes into
/// `<name>.import` first, as APFS clones on macOS and copies elsewhere with
/// its `metadata.yml` last, and is then renamed into place over the old one.
void _copyOverlay(String src, String game, String name) {
  const metadata = SliceOverlays.metadataFile;
  final part = '$game/$name.import';
  if (Directory(part).existsSync()) Directory(part).deleteSync(recursive: true);
  final files = [
    for (final e in listSlashed(Directory(src), recursive: true))
      if (e is File && e.path.substring(src.length + 1) != metadata)
        e.path.substring(src.length + 1),
    metadata,
  ];
  for (final rel in files) {
    File('$part/$rel').parent.createSync(recursive: true);
    linkFile('$src/$rel', '$part/$rel', writable: true);
  }
  final target = '$game/$name';
  if (Directory(target).existsSync()) {
    Directory(target).renameSync('$target.old');
    Directory(part).renameSync(target);
    Directory('$target.old').deleteSync(recursive: true);
  } else {
    Directory(part).renameSync(target);
  }
  SliceOverlays.forget(target);
}
