part of 'probe_run.dart';

/// --person's state: the use under way and the device input it holds.
class _Person {
  /// The agent the reticle is being moved onto, and since when.
  String? target;
  var aimSince = 0.0;

  /// The last press or click, and the next peek direction to try.
  var lastAct = -1e9;
  var dir = 0;

  /// The direction the view was last turned to.
  String? last;

  /// A peek seen still (no transition) since this time.
  double? stillSince;

  /// Held keys and buttons: (release time, VK, posted code).
  final held = <(double, int, int)>[];

  /// Uses made per agent (the least-used is aimed at first).
  final used = <String, int>{};
}

const _peekKeys = {'Up': 0x57, 'Down': 0x53, 'Left': 0x41, 'Right': 0x44};
const _opposite = {
  'Up': 'Down',
  'Down': 'Up',
  'Left': 'Right',
  'Right': 'Left',
};

/// The mouse's travel per frame while aiming (a quarter of the screen in
/// about a quarter second at 30 frames a second).
const _aimStep = 0.03;

extension _ProbePerson on ProbeRun {
  /// --person: the moments --human leaves to direct calls, played with a
  /// mouse and keyboard only: the device events a player's window posts
  /// (pointer travel with its move event, the left button as 0x1080 with
  /// the agent under the cursor, keys as their VKs, each held in
  /// `keysDown` while down), so the recorded route replays in the player.
  /// A peek (Peek.lua): with an agent to use in view, the reticle is moved
  /// onto it and clicked; otherwise each shown direction's key (W, S, A,
  /// D) is pressed in turn once the view has been still for a second.
  void _personStep() {
    final p = person;
    p.held.removeWhere((h) {
      if (t < h.$1) return false;
      s.controls.keysDown.remove(h.$2);
      final c = s.controls.cursor;
      s.post(
        InputEvent(
          h.$3,
          1,
          x: c.x,
          y: c.y,
          agent: h.$3 == 0x1080 ? s.pick(c.x, c.y) : null,
        ),
      );
      return true;
    });
    if (p.held.isNotEmpty) return;
    final r = lua(
      'local m = Game_GetMode() if m == nil then return "" end '
      'local u = {} for _, a in ipairs(ReticleSelection_GetUseables() or {}) '
      'do if a.dot and a.dot.valid then u[#u + 1] = AgentGetName(a) end end '
      'local d = {} if m == eModePeek then '
      'for _, k in ipairs({"Up", "Down", "Left", "Right"}) do '
      'if AgentGetProperty("logic_peek", "Peek - Chore " .. k) then '
      'd[#d + 1] = k end end end '
      'local sel = Reticle_GetSelectedAgent() '
      'return m.name .. "|" .. tostring(m == eModePeek and Peek_IsTransitioning()) '
      '.. "|" .. tostring(m == eModePeek and Peek_IsPeeking()) '
      '.. "|" .. table.concat(d, ",") .. "|" .. table.concat(u, ",") .. "|" '
      '.. (sel and AgentGetName(sel) or "") .. "|" '
      '.. tostring(Reticle_IsPointerHidden())',
    );
    final f = r.isEmpty ? const <String>[] : '${r.first}'.split('|');
    if (f.length < 7 || f[0] != 'Peek') {
      p
        ..target = null
        ..stillSince = null;
      return;
    }
    final moving = f[1] == 'true', away = f[2] == 'true';
    final dirs = f[3].isEmpty ? const <String>[] : f[3].split(',');
    final useables = f[4].isEmpty ? const <String>[] : f[4].split(',');
    final selected = f[5];
    final hidden = f[6] == 'true';
    if (moving) {
      p.stillSince = null;
      return;
    }
    final still = p.stillSince ??= t;
    // An agent to use in view: the reticle onto it, then a click.
    final onScreen = [
      for (final u in useables)
        if (agentScreenPos(s, u) case final q?
            when q.$1 > 0 && q.$1 < 1 && q.$2 > 0 && q.$2 < 1)
          u,
    ];
    if (onScreen.isNotEmpty && !hidden) {
      onScreen.sort((a, b) => (p.used[a] ?? 0).compareTo(p.used[b] ?? 0));
      final target = p.target != null && onScreen.contains(p.target)
          ? p.target!
          : onScreen.first;
      if (target != p.target) {
        p
          ..target = target
          ..aimSince = t;
        marks.add('${t.toStringAsFixed(2)} person: aim at $target');
      }
      if (selected == target && t - p.lastAct > 0.5) {
        p.used[target] = (p.used[target] ?? 0) + 1;
        marks.add('${t.toStringAsFixed(2)} person: click $target');
        _personClick();
        return;
      }
      _personAim(target);
      return;
    }
    // Nothing to use: after a second still, back to the middle with the
    // opposite key, else the next shown direction's key.
    if (dirs.isEmpty || t - still < 1.0 || t - p.lastAct < 1.0) return;
    final String d;
    if (away && p.last != null) {
      d = _opposite[p.last]!;
    } else {
      d = p.last = dirs[p.dir++ % dirs.length];
    }
    marks.add('${t.toStringAsFixed(2)} person: peek key $d');
    _personPress(_peekKeys[d]!, 0.15);
  }

  void _personPress(int vk, double hold) {
    final p = person;
    s.controls.keysDown.add(vk);
    s.post(InputEvent(vk, 0));
    p.held.add((t + hold, vk, vk));
    p.lastAct = t;
  }

  /// The left button down at the cursor, up 0.1 s later (VK_LBUTTON held).
  void _personClick() {
    final p = person;
    final c = s.controls.cursor;
    s.controls.keysDown.add(1);
    s.post(InputEvent(0x1080, 0, x: c.x, y: c.y, agent: s.pick(c.x, c.y)));
    p.held.add((t + 0.1, 1, 0x1080));
    p.lastAct = t;
  }

  /// One frame of mouse travel toward [agent]: the host cursor moved by at
  /// most [_aimStep] toward the travel that puts the game's reticle on it,
  /// with the move event the window posts.
  void _personAim(String agent) {
    final to = aimCursorAt(s, agent);
    if (to == null) return;
    final c = s.controls.cursor;
    final dx = (to.x - c.x).clamp(-_aimStep, _aimStep);
    final dy = (to.y - c.y).clamp(-_aimStep, _aimStep);
    if (dx.abs() < 1e-4 && dy.abs() < 1e-4) return;
    final x = c.x + dx, y = c.y + dy;
    s.controls.hostCursor = (x: x, y: y);
    s.post(InputEvent(0x310, 0, x: x, y: y));
  }
}
