/// Prints the resolved model (events.json form) of the events whose path
/// contains a text, straight from a game bank file (dev tool: look at an
/// event of an episode no slice holds yet).
///
/// usage: dart run tool/event_json.dart <bank file> <strings bank file> <text>
library;

import 'dart:convert';
import 'dart:io';

import 'package:fmod_bank/fmod_bank.dart';

void main(List<String> args) {
  final bytes = File(args[0]).readAsBytesSync();
  final strings = FevBank.parse(File(args[1]).readAsBytesSync()).strings!;
  final r = resolveEvents(
    BankModel.parse(bytes),
    pathOf: strings.pathOf,
    samples: FevBank.parse(bytes).fsb?.samples,
  );
  for (final e in r.events) {
    if ((e['path'] as String? ?? '').contains(args[2])) {
      print(const JsonEncoder.withIndent(' ').convert(e));
    }
  }
}
