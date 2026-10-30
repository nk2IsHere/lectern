// The player's snapshot shadow process (mcsm_game
// lib/src/snapshot_shadow.dart): its stdin is one JSON line of
// configuration, then the run's recording line by line as it is made; its
// stdout is log lines. It ends when stdin does.
// Built into a bundle with its native assets by
// apps/mcsm_player/tool/build_shadow.sh (`dart build cli`).
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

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
  // Off the playing game's cores (macOS: utility QoS).
  final qos = _setQos;
  await runSnapshotShadow(
    config,
    rest.stream,
    log: (m) => stdout.writeln(m),
    frame: qos == null ? null : () => qos(0x11, 0),
  );
  await stdout.flush();
  exit(0);
}

final int Function(int, int)? _setQos = () {
  if (!Platform.isMacOS) return null;
  try {
    return DynamicLibrary.process()
        .lookupFunction<Int32 Function(Uint32, Int32), int Function(int, int)>(
          'pthread_set_qos_class_self_np',
        );
  } on Object {
    return null;
  }
}();
