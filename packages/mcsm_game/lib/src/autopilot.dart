// An input autopilot for the game's blocking interactive beats
// (research/2026-10-13/REPORT-sp4f-montage.md): it reads S1's own struggle and
// QTE state (Struggle.lua, ButtonMash.lua, QuickTimeEvent.lua keep it in agent
// properties) and posts the presses a player would — mashing, the finishing
// move, each prompted QTE key or agent. A debugging aid for fast-forward and
// tests; the game logic it drives is the shipped Lua.
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;

import 'input.dart';
import 'input_script.dart' show aimCursorAt;
import 'lua/objects.dart' show symbolOfLua;
import 'scenes.dart';
import 'session.dart';

/// Windows virtual keys.
const _vkQ = 0x51, _vkE = 0x45, _vkW = 0x57, _vkA = 0x41, _vkS = 0x53;
const _vkD = 0x44;

/// The left mouse button's platform code (0x56faa0 remap).
const _lmb = 0x1080;

class Autopilot {
  Autopilot(
    this.session, {
    this.mashInterval = 0.1,
    this.qteInterval = 0.25,
    this.reaction = 0.3,
  });

  final GameSession session;

  /// Seconds between distinct mash presses (auto-repeat doesn't count) and
  /// between QTE attempts; [reaction]: the delay after a prompt first shows
  /// (its UI plays meanwhile, as for a player).
  final double mashInterval, qteInterval, reaction;

  /// When each QTE agent's current prompt was first seen showing.
  final _seen = <String, (String, double)>{};

  /// Presses posted so far (diagnostics, tests).
  int mashes = 0, qtePresses = 0, finishes = 0;

  final _release = <InputEvent>[];
  double _lastMash = -1e9, _lastQte = -1e9, _lastFinish = -1e9;

  late final _mashEnabled = symbolOfLua('Button Mash - Enabled');
  late final _complete = symbolOfLua('Struggle - Complete');
  late final _showing = symbolOfLua('QTE - Showing Next Prompt');
  late final _index = symbolOfLua('QTE Prompt - Current Index (Read Only)');
  late final _alt = symbolOfLua('QTE - UI Enable Alt Keyboard Keys');
  late final _visible = symbolOfLua('Runtime: Visible');

  Object? _value(GameAgent a, int key) => session.propsOf(a).get(key)?.value;

  Iterable<GameAgent> get _agents sync* {
    for (final sc in session.scenes.active) {
      for (final a in sc.agents) {
        if (a.alive) yield a;
      }
    }
  }

  void _press(int code, {GameAgent? agent, double x = 0, double y = 0}) {
    final s = session;
    if (code != _lmb) s.keysDown.add(code);
    s.post(InputEvent(code, 0, x: x, y: y, agent: agent));
    _release.add(InputEvent(code, 1, x: x, y: y, agent: agent));
  }

  /// The host cursor the autopilot last placed (held for one dispatch, as
  /// the input script's aim).
  ({double x, double y})? _placed;

  /// The agent the game's reticle has selected (Reticle.lua's
  /// `Reticle_GetSelectedAgent`, which QTE_Trigger reads).
  GameAgent? _reticleSelected() {
    final lua = session.lua;
    final fn = lua.vm.globals.get('Reticle_GetSelectedAgent');
    if (fn is! LuaFunction) return null;
    final r = lua.sm.pcallMain(fn, const []);
    return r.isEmpty ? null : lua.toAgent(r.first);
  }

  /// Before each tick: last frame's releases, then this frame's presses.
  void beforeTick() {
    final s = session;
    for (final e in _release) {
      s.keysDown.remove(e.code);
      s.post(e);
    }
    _release.clear();
    if (_placed != null && s.hostCursor == _placed) s.hostCursor = null;
    _placed = null;
    final t = s.runtime.time;
    var struggling = false;
    for (final a in _agents) {
      // A struggle in progress (Struggle_Enter … Finish/Exit).
      if (_value(a, _mashEnabled) == true && _value(a, _complete) != true) {
        struggling = true;
      }
    }
    // The finishing move's prompt (ui_struggle_mashFinish*: buttonFinishX/Y/B
    // shown) takes E (Struggle_OnDeathBlowB; any death-blow key with the
    // cursor).
    final finish = s.scenes.findAgent('ui_struggle_buttonFinishX');
    final finishShown =
        finish != null &&
        finish.alive &&
        !finish.hidden &&
        _value(finish, _visible) != false;
    if (finishShown && t - _lastFinish >= qteInterval) {
      _lastFinish = t;
      finishes++;
      _press(_vkE);
      return;
    }
    if (struggling && !finishShown && t - _lastMash >= mashInterval) {
      _lastMash = t;
      mashes++;
      _press(_vkQ);
    }
    if (t - _lastQte < qteInterval) return;
    for (final a in _agents) {
      if (_value(a, _showing) != true) {
        _seen.remove(a.name);
        continue;
      }
      final i = switch (_value(a, _index)) {
        final num n when n >= 1 => n.toInt(),
        _ => 1,
      };
      final prompt = switch (_value(a, symbolOfLua('QTE Prompt - $i'))) {
        final String p when p.isNotEmpty => p,
        _ => null,
      };
      if (prompt == null) continue;
      final first = _seen[a.name];
      if (first == null || first.$1 != '$i:$prompt') {
        _seen[a.name] = ('$i:$prompt', t);
        continue;
      }
      if (t - first.$2 < reaction) continue;
      final alt = _value(a, _alt) == true;
      // Prompts can list alternatives ("a|b" style); the first one is taken.
      final action = prompt.split(RegExp(r'[|,;]')).first.trim();
      final key = _keyFor(action.toLowerCase(), alt);
      final target = key == null ? s.scenes.findAgent(action) : null;
      if (target != null && !identical(_reticleSelected(), target)) {
        // An agent prompt (QTE_Trigger acts on the reticle's selection):
        // the mouse onto the agent first, as a player aims, until the
        // game's reticle selects it.
        if (aimCursorAt(s, target.name) case final p?) {
          s.hostCursor = _placed = p;
        }
        return;
      }
      _lastQte = t;
      _seen.remove(a.name);
      qtePresses++;
      if (key != null) {
        _press(key);
      } else if (target != null) {
        // Selected: the click (QTE_LeftMouse → QTE_Trigger).
        _press(_lmb, agent: target, x: s.cursor.x, y: s.cursor.y);
      }
      return;
    }
  }

  /// QuickTimeEvent.imap on PC (REPORT-sp4f-montage Q2): W/A/S/D take
  /// up/left/down/right and, without alt keys, y/x/a/b; with alt keys x/y
  /// match only Q and a/b only E.
  static int? _keyFor(String action, bool alt) => switch (action) {
    'up' => _vkW,
    'down' => _vkS,
    'left' => _vkA,
    'right' => _vkD,
    'q' => _vkQ,
    'e' => _vkE,
    'x' || 'y' when alt => _vkQ,
    'a' || 'b' when alt => _vkE,
    'y' => _vkW,
    'x' => _vkA,
    'a' => _vkS,
    'b' => _vkD,
    _ => null,
  };
}
