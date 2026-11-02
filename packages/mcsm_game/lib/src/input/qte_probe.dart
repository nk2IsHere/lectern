// A probe for QuickTimeEvent.lua's slow-motion test (engine-api.md "QTE slow
// motion"): `PlayerSucks` eases the scene toward 0.9 when the frame that
// starts a QTE prompt took over 0.034 s.
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';

import '../session/session.dart';

/// With `MCSM_TRACE_QTE=1`, a [GameSession.onFrameTime] hook that writes one
/// line per `GetFrameTime` call made by PlayerSucks (a prompt's start or a
/// timed-button check): the game time, the frame's dt against the 0.034 s
/// test, the calling line and the non-UI scenes. Null otherwise.
void Function(LuaThread L)? qteProbe(
  GameSession g, [
  void Function(String line)? out,
]) {
  if (Platform.environment['MCSM_TRACE_QTE'] != '1') return null;
  final write = out ?? stdout.writeln;
  return (L) {
    final f = getStackInfo(L, 1);
    if (f?.name != 'PlayerSucks') return;
    final c = getStackInfo(L, 2);
    final scenes = [
      for (final s in g.scenes.active)
        if (s.timeScale != 1 || !s.name.startsWith('ui_')) s.name,
    ];
    write(
      'QTE t=${g.runtime.time.toStringAsFixed(3)} '
      'dt=${(g.dt * 1000).toStringAsFixed(1)}ms '
      '${g.dt > 0.034 ? 'SLOW' : 'ok'} '
      'from=${c?.name}:${c?.currentLine} frame=${g.frame} scenes=$scenes',
    );
  };
}
