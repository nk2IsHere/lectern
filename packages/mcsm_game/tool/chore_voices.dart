// Chore voices: a chore's voice-line resources as they play (its master
// cut): each block's chore-time window, the resource length and flags, the
// line id, voice file and text.
//
//   dart run tool/chore_voices.dart <slice dir> <chore file>... [--all]
// (--all also lists every resource of the played chore with its blocks).
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';

void main(List<String> args) {
  final slice = SliceIndex(args.first);
  for (final name in args.skip(1).where((a) => !a.startsWith("--"))) {
    final file = slice.chore(name);
    if (file == null) {
      stdout.writeln('$name: not in the slice');
      continue;
    }
    final (d, _) = file.masterCut;
    stdout.writeln('$name (plays ${d.name}, length ${d.length})');
    final rows = <(double, String)>[];
    for (final r in d.resources) {
      if (args.contains('--all')) {
        stdout.writeln(
          '  - ${r.kind} ${r.name ?? r.file ?? r.nameCrc} flags 0x'
          '${r.flags.toRadixString(16)} ${r.blocks.map((b) => '${b.$1.toStringAsFixed(3)}-${b.$2.toStringAsFixed(3)}').join(' ')}',
        );
      }
      if (r.kind != ResourceKind.languageRes) continue;
      final line = slice.line(r.nameCrc);
      for (final (s, e) in r.blocks) {
        rows.add((
          s,
          '  ${s.toStringAsFixed(3)}–${e.toStringAsFixed(3)} '
              '(${(e - s).toStringAsFixed(3)}) res ${r.resLength.toStringAsFixed(3)} '
              'flags 0x${r.flags.toRadixString(16)} '
              'line ${line?.id} voice ${line?.voice} '
              '${line?.speaker}: ${line?.text}',
        ));
      }
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, s) in rows) {
      stdout.writeln(s);
    }
  }
}
