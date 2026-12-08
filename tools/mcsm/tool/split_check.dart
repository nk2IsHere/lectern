// Splits every episode of a copy of a game folder into its base and its
// options' layers, as the migration to the variant layers does, and checks
// that each option reads the same files after as before, path by path by
// size and CRC-32 (usage: dart run tool/split_check.dart <game copy>
// [<report.json>]). The default option's layer is `<slice>_<option>`. It
// refuses the data folder's own game folder. Exits 1 when a view changed.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_layers.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/split_check.dart <game copy> [<report.json>]',
    );
    exit(2);
  }
  final game = slashed(Directory(args[0]).resolveSymbolicLinksSync());
  final live = Directory(gameDir());
  if (live.existsSync() && live.resolveSymbolicLinksSync() == game) {
    stderr.writeln(
      'split_check: $game is the data folder\'s game folder; '
      'give a copy (cp -cR on APFS).',
    );
    exit(2);
  }
  final d = Declarations.read(game: game);
  final report = <Map<String, Object?>>[];
  var changed = 0;
  for (final s in d.slices) {
    if (s.variants.length != 1) continue;
    final options = <SplitOption>[
      for (final o in d.optionsOf(s.variants.single))
        if (o.isDefault)
          (option: o.option, from: s.name, layer: '${s.name}_${o.option}')
        else if (Directory('$game/${o.overlayOf(s.name)}').existsSync())
          (
            option: o.option,
            from: o.overlayOf(s.name),
            layer: o.overlayOf(s.name),
          ),
    ];
    if (!Directory('$game/${s.name}').existsSync()) continue;
    final before = {
      for (final o in options) o.option: viewSums('$game/${o.from}'),
    };
    final had = {for (final o in options) o.from: _bytes('$game/${o.from}')};
    final watch = Stopwatch()..start();
    splitLayers(
      game,
      s.name,
      options,
      step: (at: null, step: 'split into its base and layers (split_check)'),
    );
    watch.stop();
    final differences = <String, List<String>>{};
    for (final o in options) {
      final diff = viewDifferences(
        before[o.option]!,
        viewSums('$game/${o.layer}'),
      );
      if (diff.isNotEmpty) differences[o.option] = diff;
    }
    changed += differences.length;
    final now = {
      s.name: _bytes('$game/${s.name}'),
      for (final o in options) o.layer: _bytes('$game/${o.layer}'),
    };
    final line = {
      'slice': s.name,
      'season': s.season,
      'options': [for (final o in options) o.option],
      'paths': {for (final o in options) o.option: before[o.option]!.length},
      'before': had,
      'after': now,
      'seconds': watch.elapsedMilliseconds / 1000,
      'differences': differences,
    };
    report.add(line);
    final b = had.values.fold(0, (a, x) => a + x);
    final a = now.values.fold(0, (a, x) => a + x);
    stdout.writeln(
      '${s.name}: ${options.length} options, ${_mb(b)} MB before, '
      '${_mb(a)} MB after (${(100 * a / b).round()} %), '
      '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
      '${differences.isEmpty ? 'every view the same' : 'views changed: $differences'}',
    );
  }
  if (args.length > 1) {
    File(
      args[1],
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
  }
  if (changed > 0) exitCode = 1;
}

int _bytes(String dir) => [
  for (final e in Directory(dir).listSync(recursive: true))
    if (e is File) e.lengthSync(),
].fold(0, (a, b) => a + b);

String _mb(int bytes) => (bytes / 1e6).toStringAsFixed(0);
