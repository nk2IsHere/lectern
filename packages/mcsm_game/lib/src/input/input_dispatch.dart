// Input dispatch at frame step 6 and InputMapper::HandleEvent (see
// formats/telltale/engine-api/input.md, "Dispatch").
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart' show luaString;
import '../scenes/scenes.dart' show GameAgent;
import '../session/session.dart';
import 'input.dart';

/// Frame step 6 (only when dt > 0): the pad poll, the cursor resample, the
/// gate, the pending merge (a targeted roll-on per merged map), the rollover
/// pick, then every queued event head → tail over the active maps.
///
/// Nothing runs while no Lua state is open: in the exe a ResetGame's
/// teardown and its script's reset share a frame, so no dispatch falls
/// between them (bootEpisode tears down before its first frame, standing for
/// the rest of the menu's frame). The queue waits; maps still pending merge
/// at the first dispatch after the reset, their handlers looked up in the
/// new state (see formats/telltale/engine-api/input.md, "Across a Lua
/// reset").
void dispatchInput(GameSession s) {
  if (s.luaClosed) return;
  final input = s.input;
  final c = s.controls;
  // Step 1: the pad poll, before the cursor resample and the
  // gate (a closed gate drops what it posts, its last values still move on).
  if (c.pad case final pad?) c.padPoll.poll(s, pad);
  final host = c.hostCursor;
  if (host != null) c.cursor = host;
  if (!c.focused) {
    input.queue.clear();
    return;
  }
  bool live(GameAgent? a) => a != null && a.alive;
  for (final m in input.mergePending()) {
    final r = c.rollover;
    if (live(r)) {
      input.queue.add(
        InputEvent(
          0x320,
          0,
          x: c.cursor.x,
          y: c.cursor.y,
          agent: r,
          targets: {m},
        ),
      );
    }
  }
  final hit = s.pick(c.cursor.x, c.cursor.y);
  final r = c.rollover;
  if (hit != null && !identical(hit, r)) {
    if (live(r)) {
      s.enqueue(InputEvent(0x320, 1, x: c.cursor.x, y: c.cursor.y, agent: r));
    }
    c.rollover = hit;
    s.enqueue(InputEvent(0x320, 0, x: c.cursor.x, y: c.cursor.y, agent: hit));
  } else if (hit == null && r != null) {
    if (live(r)) {
      s.enqueue(InputEvent(0x320, 1, x: c.cursor.x, y: c.cursor.y, agent: r));
    }
    c.rollover = null;
  }
  // The count is re-read per event: events posted by handlers run now.
  for (var i = 0; i < input.queue.length; i++) {
    final e = input.queue[i];
    // The mapper notes the event's code as pressed or released before the
    // maps see it (formats/s2/bindings.md, "Input").
    if (s.runtime.engine.rules.mapperNotesPressed) {
      input.notePressed(e.code, e.type, e.x, e.y);
    }
    var at = input.active.isEmpty ? null : input.active.first;
    while (at != null) {
      _handle(s, at, e);
      final idx = input.active.indexOf(at);
      // A map deactivated during its own walk nulls `next`.
      if (idx < 0 || idx + 1 >= input.active.length) break;
      at = input.active[idx + 1];
    }
  }
  input.queue.clear();
}

/// `InputMapper::HandleEvent`: each mapping matching code and type, in
/// order, runs its handler as a new thread resumed now with the event table.
void _handle(GameSession s, String map, InputEvent e) {
  final input = s.input;
  if (!input.isActive(map)) return;
  if (e.targets case final t? when !t.contains(map)) return;
  final vm = s.lua.vm;
  for (final m in [...input.mappings(map)]) {
    if (m.code != e.code || m.type != e.type) continue;
    final a = e.agent != null && e.agent!.alive ? e.agent : null;
    if (m.cached == null) {
      final name = a == null
          ? m.handler
          : m.handler.replaceAll('<AGENT>', a.name);
      final v = vm.globals.get(name);
      if (v != null && v is! LuaFunction) {
        s.log('ScriptOutput: input handler $name is not a function');
      }
      m.cached = v;
    }
    final fn = m.cached;
    if (fn is LuaFunction) {
      final t = LuaTable()
        ..set('code', e.code.toDouble())
        ..set('type', e.type.toDouble())
        ..set('x', f32(e.x))
        ..set('y', f32(e.y))
        ..set(
          'controller',
          (m.controller != -1 ? m.controller : e.controller).toDouble(),
        )
        ..set('agent', a == null ? null : s.lua.agentTable(a))
        ..set('agentName', luaString(a?.name ?? ''));
      s.lua.sm.start(fn, [t]);
    }
    if (!input.isActive(map)) break;
  }
}
