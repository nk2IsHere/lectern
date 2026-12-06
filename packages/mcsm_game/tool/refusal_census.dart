/// Lists every draw of an S2 overlay's scenes that no effect draws: each
/// scene of the slice's manifest listed whole as the slice gives it
/// (SliceFrameSource, every agent with meshes, hidden ones and the UI
/// scenes' too) through the warm-up the player runs (EffectPasses.warmScene
/// with the FX_PostColor draws), with sliceProgramCensus counting the
/// refused draws by pass type, CRC and reason. Prints one line per class
/// and a total per overlay (`-v`: the draws listed per scene), and with `--out=<file>` writes the classes as
/// tab-separated rows. Exits 1 when a draw is refused.
/// ```
/// dart run tool/refusal_census.dart <overlay dir>... [--out=<file>] [-v]
/// ```
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

void main(List<String> args) {
  final dirs = [
    for (final a in args)
      if (!a.startsWith('-')) resolveSlice(a),
  ];
  final outFile = [
    for (final a in args)
      if (a.startsWith('--out=')) a.substring(6),
  ].firstOrNull;
  if (dirs.isEmpty) {
    stdout.writeln('usage: refusal_census.dart <overlay dir>... [--out=<f>]');
    exit(2);
  }
  final rows = <String>[];
  var total = 0;
  for (final dir in dirs) {
    if (sliceSeasonName(dir) != 's2') {
      stdout.writeln('$dir: not S2, its builder takes no effect choice');
      continue;
    }
    final census = sceneRefusals(dir);
    final name = dir.substring(dir.lastIndexOf('/') + 1);
    var n = 0;
    for (final MapEntry(:key, :value) in census.classes.entries) {
      n += value.$1;
      rows.add('$name\t$key\t${value.$1}\t${value.$2}');
      stdout.writeln('$name\t$key\t${value.$1}\t${value.$2}');
    }
    if (args.contains('-v')) {
      for (final MapEntry(:key, :value) in census.scenes.entries) {
        stdout.writeln('$name\t$key\t$value draws');
      }
    }
    final draws = census.scenes.values.fold(0, (a, b) => a + b);
    stdout.writeln(
      '$name: ${census.scenes.length} scenes, $draws draws listed, '
      '$n refused',
    );
    total += n;
  }
  if (outFile != null) File(outFile).writeAsStringSync('${rows.join('\n')}\n');
  exit(total == 0 ? 0 : 1);
}
