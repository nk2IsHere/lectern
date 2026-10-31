// Runs a harness-like session on the port headless, to put the same Lua to
// the port that tools/oracle/harness.dart puts to the exe: a debug-menu entry
// entered as the shipped menu enters it, then steps in order.
//
// dart run tool/lua_probe.dart <slice> <Script> [<command>] <step>…
//   --lua=<chunk | @file>   run on the main state; prints what it returns
//   --wait=<expr>[:<max s>] tick (1/30 s) until the expression is truthy
//   --step=<n>              tick n frames
//   --autopilot             answer QTEs and struggles from now on
//   --key=<vk>:down|up      a key through the engine's input path (as the
//                           harness's `input <key> down|up`; e.g. 0x57:down)
//   --freewalk              no-op marker (kept for symmetry with scripts)
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final s = GameSession(
    pos[0],
    log: (m) {
      if (Platform.environment['LUA_PROBE_LOG'] == '1') print('log: $m');
    },
    timeSeed: fixedTimeSeed,
  );
  s.bootDebugEntry(
    s.slice.episodeSet ?? 'Minecraft101',
    pos[1],
    pos.length > 2 ? pos[2] : null,
  );
  s.focused = true;
  Autopilot? pilot;
  void tick() {
    pilot?.beforeTick();
    s.tick(1 / 30);
  }

  String code(String v) =>
      v.startsWith('@') ? File(v.substring(1)).readAsStringSync() : v;
  // DoString's values come back as text (luaL_tolstring).
  bool truthy(List<String> r) =>
      r.isNotEmpty && r.first != 'nil' && r.first != 'false';
  for (final a in args.where((a) => a.startsWith('--'))) {
    final eq = a.indexOf('=');
    final k = eq < 0 ? a.substring(2) : a.substring(2, eq);
    final v = eq < 0 ? '' : a.substring(eq + 1);
    switch (k) {
      case 'autopilot':
        pilot = Autopilot(s);
      case 'key':
        final c = v.lastIndexOf(':');
        final vk = int.parse(v.substring(0, c));
        s.post(InputEvent(vk, v.substring(c + 1) == 'up' ? 1 : 0));
        print('> key $v');
      case 'step':
        for (var i = 0; i < int.parse(v); i++) {
          tick();
        }
        print('> step $v  t=${s.clock.toStringAsFixed(3)}');
      case 'wait':
        final c = v.lastIndexOf(':');
        final hasMax = c > 0 && double.tryParse(v.substring(c + 1)) != null;
        final expr = hasMax ? v.substring(0, c) : v;
        final max = hasMax ? double.parse(v.substring(c + 1)) : 600.0;
        final t0 = s.clock;
        var ok = false;
        while (s.clock - t0 < max) {
          if (truthy(s.lua.sm.doString('return $expr'))) {
            ok = true;
            break;
          }
          tick();
        }
        print(
          '> wait ${ok ? 'ok' : 'TIMEOUT'} t=${s.clock.toStringAsFixed(3)}',
        );
        if (!ok) exit(3);
      case 'lua':
        final r = s.lua.sm.doString(code(v));
        print('> lua');
        for (final x in r) {
          print(x);
        }
    }
  }
}
