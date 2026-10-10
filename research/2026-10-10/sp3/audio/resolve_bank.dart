// Resolve one FMOD bank's events to JSON (same shape as the slice's events.json), without
// writing samples. SP3 audio research, 2026-10-10.
//
// usage (from the repo root, so the workspace package_config resolves fmod_bank):
//   dart run research/2026-10-10/sp3/audio/resolve_bank.dart <strings.bank> <bank> <out.json>
// Game-derived output: keep <out.json> off-repo.
import 'dart:convert';
import 'dart:io';

import 'package:fmod_bank/fmod_bank.dart';

void main(List<String> args) {
  final strings = FevBank.parse(File(args[0]).readAsBytesSync()).strings;
  final bytes = File(args[1]).readAsBytesSync();
  final fsb = FevBank.parse(bytes).fsb;
  final model = BankModel.parse(bytes);
  final r = resolveEvents(
    model,
    pathOf: strings?.pathOf,
    samples: fsb?.samples ?? const [],
    sampleFile: (i) => null,
  );
  File(args[2]).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'events': r.events,
      'problems': r.problems,
      'model': model.toJson(),
    }),
  );
  stdout.writeln('${args[1]}: ${r.events.length} events, ${r.problems.length} problems');
}
