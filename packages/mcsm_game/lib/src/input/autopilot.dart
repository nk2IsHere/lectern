// An input autopilot for the game's blocking interactive beats
// (research/2026-10-13/REPORT-sp4f-montage.md): it reads S1's own struggle and
// QTE state (Struggle.lua, ButtonMash.lua, QuickTimeEvent.lua keep it in agent
// properties) and posts the presses a player would — mashing, the finishing
// move, each prompted QTE key or agent. A debugging aid for fast-forward and
// tests; the game logic it drives is the shipped Lua.
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'input.dart';
import 'input_script.dart' show aimCursorAt;
import 'pad.dart';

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
    this.reaction = 0.1,
    this.pad = false,
  });

  /// Play with the game pad instead of the keyboard: A mashes, the finishing
  /// move takes the face button its prompt shows, QTE directions take the
  /// d-pad and face prompts their buttons (the game is in pad mode then,
  /// with its pad prompts). Each press holds for one frame.
  final bool pad;

  /// The pad presses of this frame (PadState bits; d-pad as 16+).
  int _padNow = 0;

  final GameSession session;

  /// Seconds between distinct mash presses (auto-repeat doesn't count) and
  /// between QTE attempts; [reaction]: the delay after a prompt first shows
  /// (its UI plays meanwhile, as for a player). S1's prompt windows can be
  /// short: Ep108 arenaWalls `amb_finishMevia` shows its "a" prompt six
  /// times for 0.08–0.27 s each, chore windows go down to 0.12 s (Ep102
  /// `timer_catchGhast_1`); the 0.3 s of SP4f missed all six (run
  /// 20261101-195923, 8710.7–8712.9 s).
  final double mashInterval, qteInterval, reaction;

  /// When each QTE agent's current prompt was first seen showing. Kept
  /// while the prompt hides again (until a press, another prompt, or a
  /// second hidden): a prompt shown again (a repeated window) is answered
  /// at once.
  final _seen = <String, (String, double)>{};

  /// When each QTE agent last showed a prompt.
  final _shown = <String, double>{};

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

  /// Pad "buttons" past the DirectInput ones: the d-pad directions.
  static const _padUp = 16, _padDown = 17, _padLeft = 18, _padRight = 19;

  void _padPress(int n) => _padNow |= 1 << n;

  void _press(int code, {GameAgent? agent, double x = 0, double y = 0}) {
    final s = session;
    if (pad && code != _lmb) {
      // Keys stand for their pad inputs (QuickTimeEvent.imap, Struggle.imap).
      switch (code) {
        case _vkQ:
          _padPress(PadState.buttonA);
        case _vkW:
          _padPress(_padUp);
        case _vkS:
          _padPress(_padDown);
        case _vkA:
          _padPress(_padLeft);
        case _vkD:
          _padPress(_padRight);
        default:
          _padPress(PadState.buttonB);
      }
      return;
    }
    if (code != _lmb) s.controls.keysDown.add(code);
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
    if (pad) {
      // Last frame's pad presses let go.
      _padNow = 0;
      s.controls.pad = PadState.idle;
    }
    try {
      _beforeTick();
    } finally {
      if (pad && _padNow != 0) {
        bool d(int n) => _padNow & 1 << n != 0;
        s.controls.pad = PadState(
          buttons: _padNow & 0xffff,
          pov: PadState.povOf(
            up: d(_padUp),
            down: d(_padDown),
            left: d(_padLeft),
            right: d(_padRight),
          ),
        );
      }
    }
  }

  void _beforeTick() {
    final s = session;
    // The autopilot plays as a player at the keyboard: the input gate stays
    // open while it runs. The frame step drops every queued event and merges
    // no newly activated map while the window has no focus (0x5746a0), so
    // with the window in the background its presses were lost: Ep108
    // arenaSpleef `amb_dodgeMeatBomb` (run 20261101-195923 dump 4, the window
    // unfocused 557.5–561.6 s) took its three A presses and failed the QTE,
    // QuickTimeEvent.imap still pending. The route records the open gate.
    s.controls.focused = true;
    for (final e in _release) {
      s.controls.keysDown.remove(e.code);
      s.post(e);
    }
    _release.clear();
    if (_placed != null && s.controls.hostCursor == _placed) {
      s.controls.hostCursor = null;
    }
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
    // In pad mode the prompt is a random one of B, X, Y.
    final padFinish = pad
        ? [
            for (final (b, n) in [
              ('B', PadState.buttonB),
              ('X', PadState.buttonX),
              ('Y', PadState.buttonY),
            ])
              if (s.scenes.findAgent('ui_struggle_buttonFinish$b') case final f?
                  when f.alive && !f.hidden && _value(f, _visible) != false)
                n,
          ]
        : const <int>[];
    if ((finishShown || padFinish.isNotEmpty) &&
        t - _lastFinish >= qteInterval) {
      _lastFinish = t;
      finishes++;
      pad ? _padPress(padFinish.first) : _press(_vkE);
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
        if (t - (_shown[a.name] ?? -1e9) > 1) _seen.remove(a.name);
        continue;
      }
      _shown[a.name] = t;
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
          s.controls.hostCursor = _placed = p;
        }
        return;
      }
      _lastQte = t;
      _seen.remove(a.name);
      qtePresses++;
      final padButton = pad ? _padButtonFor(action.toLowerCase()) : null;
      if (padButton != null) {
        _padPress(padButton);
      } else if (key != null) {
        _press(key);
      } else if (target != null) {
        // Selected: the click (QTE_LeftMouse → QTE_Trigger).
        _press(
          _lmb,
          agent: target,
          x: s.controls.cursor.x,
          y: s.controls.cursor.y,
        );
      }
      return;
    }
  }

  /// QuickTimeEvent.imap's pad side: the face buttons by name, directions on
  /// the d-pad (QTE_MoveUp …).
  static int? _padButtonFor(String action) => switch (action) {
    'a' => PadState.buttonA,
    'b' => PadState.buttonB,
    'x' => PadState.buttonX,
    'y' => PadState.buttonY,
    'up' => _padUp,
    'down' => _padDown,
    'left' => _padLeft,
    'right' => _padRight,
    _ => null,
  };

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
