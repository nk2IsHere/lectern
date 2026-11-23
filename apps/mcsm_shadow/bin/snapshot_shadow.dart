// The player's snapshot shadow process (mcsm_game
// lib/src/snapshot_shadow.dart): its stdin is one JSON line of
// configuration, then the run's recording line by line as it is made; its
// stdout is log lines. It ends when stdin does.
// Built into a bundle with its native assets by
// apps/mcsm_player/tool/build_shadow.sh (`dart build cli`).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show lowerThreadQos;

Future<void> main() async {
  final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
  final it = StreamIterator(lines);
  if (!await it.moveNext()) return;
  final config = jsonDecode(it.current) as Map<String, Object?>;
  final rest = StreamController<String>();
  () async {
    while (await it.moveNext()) {
      rest.add(it.current);
    }
    await rest.close();
  }();
  // Off the playing game's cores: each replayed frame's thread in the
  // background role (prismarine_jobs; Dart may move the isolate between threads),
  // never restored: the whole process is background work.
  await runSnapshotShadow(
    config,
    rest.stream,
    log: (m) => stdout.writeln(m),
    frame: lowerThreadQos,
  );
  await stdout.flush();
  exit(0);
}
