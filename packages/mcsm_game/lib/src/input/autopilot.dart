// An input autopilot for the game's blocking interactive beats: it reads
// S1's own struggle and
// QTE state (Struggle.lua, ButtonMash.lua, QuickTimeEvent.lua keep it in agent
// properties) and posts the presses a player would — mashing, the finishing
// move, each prompted QTE key or agent. A debugging aid for fast-forward and
// tests; the game logic it drives is the shipped Lua.
import 'dart:convert';

import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction, luaNextId;

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'input.dart';
import 'input_script.dart' show agentScreenPos, aimCursorAt;
import 'pad.dart';

/// Windows virtual keys.
const _vkQ = 0x51, _vkE = 0x45, _vkW = 0x57, _vkA = 0x41, _vkS = 0x53;
const _vkD = 0x44;

/// The left mouse button's platform code (before the platform remap).
const _lmb = 0x1080;

class Autopilot {
  Autopilot(
    this.session, {
    this.mashInterval = 0.1,
    this.qteInterval = 0.25,
    this.reaction = 0.1,
    this.pad = false,
    this.patient = false,
    this.shownOnly = false,
  });

  /// Answers only what a player sees: a struggle while its mash prompt is
  /// drawn, a QTE prompt while a QTE prompt agent is (QuickTimeEvent_UI.lua's
  /// `ui_quicktimeEvent*` agents, on screen or in the world). A beat whose
  /// state asks for presses with nothing drawn is left alone, as a player
  /// would leave it (a stall the episode probe's watchdog reports).
  final bool shownOnly;

  /// Plays for someone watching (the player's live autopilot), not as fast
  /// as the prompts allow, so what a prompt interrupts is seen whole.
  /// - A QTE prompt is answered [lateMargin] before its window closes (a
  ///   success jumps the cutscene on, QTE_JumpToNextMarker); one whose
  ///   window's time stands still, [stalledWait] after it showed; one the
  ///   game's Lua keeps no times for, after [reaction] as ever.
  /// - A struggle starts [struggleLeadIn] after its prompt and fills over
  ///   [struggleTime] (see [_held]); its finishing prompt is taken
  ///   [finishWait] after it shows. Under god mode `godNoMash` keeps the
  ///   game's own mashing out of it. One inside a dialog's chore, or after
  ///   one that was not won, is played as fast as the keys go ([_limit]).
  bool patient;

  /// [patient]'s times in seconds. The finishing prompt stays up for 2 s
  /// (Struggle.lua's and StruggleQTE.lua's kDeathBlowDefaultTime), a
  /// struggle left unmashed is lost after 1.5 s at zero, and one not mashed
  /// for 0.6 s falls back to its start ("Struggle - Max Time Between
  /// Mashes"; S2's kMaxTimeBetweenMashes). [stalledWait] is the tool
  /// build's own god mode's (QuickTimeEvent.lua: Sleep(0.75), then
  /// ExecuteAction).
  static const lateMargin = 0.25, stalledWait = 0.75;
  static const struggleLeadIn = 0.5, struggleTime = 4.0, keepAlive = 0.45;
  static const finishWait = 0.5;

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
  /// `timer_catchGhast_1`), so a 0.3 s interval misses them.
  final double mashInterval, qteInterval, reaction;

  /// When each QTE agent's current prompt was first seen showing. Kept
  /// while the prompt hides again (until a press, another prompt, or a
  /// second hidden): a prompt shown again (a repeated window) is answered
  /// at once.
  final _seen = <String, (String, double)>{};

  /// When each QTE agent last showed a prompt.
  final _shownAt = <String, double>{};

  /// Presses posted so far (diagnostics, tests).
  int mashes = 0, qtePresses = 0, finishes = 0;

  final _release = <InputEvent>[];
  double _lastMash = -1e9, _lastQte = -1e9, _lastFinish = -1e9;

  /// When the running struggle and its finishing prompt were first seen
  /// (negative: none).
  double _struggleSince = -1, _finishSince = -1;

  /// The struggle's percentage when it was first seen ([patient]'s ramp
  /// starts there).
  double _struggleFrom = 0;

  /// The struggling agent; whether its struggle runs in a timed chore, and
  /// whether the last struggle was not won.
  GameAgent? _struggler;
  bool _timed = false, _lost = false;

  /// Each QTE agent's window time left at the last look ([patient]).
  final _left = <String, double>{};

  late final _mashEnabled = symbolOfLua('Button Mash - Enabled');
  late final _percent = symbolOfLua('Button Mash - Current Percentage');
  late final _complete = symbolOfLua('Struggle - Complete');
  late final _won = symbolOfLua('Struggle - Won');
  late final _showing = symbolOfLua('QTE - Showing Next Prompt');
  late final _index = symbolOfLua('QTE Prompt - Current Index (Read Only)');
  late final _alt = symbolOfLua('QTE - UI Enable Alt Keyboard Keys');
  late final _onSuccess = symbolOfLua('QTE - On Success Execute Script');
  late final _selectable = symbolOfLua('Game Selectable');
  late final _visible = symbolOfLua('Runtime: Visible');

  // S2's StruggleQTE.lua.
  late final _struggle2 = symbolOfLua('Struggle - Enabled');
  late final _paused2 = symbolOfLua('Struggle - Paused');
  late final _type2 = symbolOfLua('Struggle - Type');
  late final _percent2 = symbolOfLua('Struggle - Current Percentage');
  late final _mesh = symbolOfLua('D3D Mesh');

  /// A ScriptEnum:StruggleType value of "Button" (the default).
  static bool _isButton(Object? type) => switch (type) {
    {'mCurValue': final String kind} => kind == 'Button',
    final String kind => kind == 'Button',
    _ => true,
  };

  bool _shown(GameAgent? a) =>
      a != null && a.alive && !a.hidden && _value(a, _visible) != false;

  /// S2's finishing prompt (StruggleQTE.lua's SetDeathBlowPrompt restores
  /// it, on screen or in the world).
  GameAgent? _finish2() {
    for (final n in const [
      'ui_quicktimeEvent_struggleMashFinish',
      'ui_quicktimeEventInworld_struggleMashFinish',
    ]) {
      final a = session.scenes.findAgent(n);
      if (_shown(a)) return a;
    }
    return null;
  }

  /// The pad button S2's finishing prompt shows (GetPromptMesh's meshes).
  int _padFinish2(GameAgent finish) {
    final mesh = '${_value(finish, _mesh)}'.toLowerCase();
    return mesh.contains('facebuttonright')
        ? PadState.buttonB
        : mesh.contains('facebuttonleft')
        ? PadState.buttonX
        : mesh.contains('facebuttonup')
        ? PadState.buttonY
        : PadState.buttonA;
  }

  LuaContext? _lua;
  Object? _leftFn, _limitFn;

  void _load() {
    final lua = session.lua;
    if (identical(_lua, lua)) return;
    _lua = lua;
    final fns = lua.sm.pcallMain(
      lua.vm.load(utf8.encode(_chunk), '=autopilot'),
      const [],
    );
    _leftFn = fns.firstOrNull;
    _limitFn = fns.length > 1 ? fns[1] : null;
  }

  /// The time left in the dialog chore a struggle of [age] seconds runs in:
  /// a playing chore of the current, ambient or a background dialog that
  /// started with the struggle; null without one. The escape's swim
  /// struggle is lost when its 5 s `…_struggle_swimUpAndAway` ends, and its
  /// scrubbed chore needs over 2 s after the percentage is full. (A looped
  /// chore reads as one too, Lua can't ask: that struggle is only played
  /// faster than it had to be.)
  double? _limit(double age) => _quiet(() {
    _load();
    return switch (session.lua.sm.pcallMain(_limitFn, [age]).firstOrNull) {
      final num n => n.toDouble(),
      _ => null,
    };
  });

  /// The time left in [a]'s prompt window, from the QTE script's own table
  /// of its chore's "QTE - Showing Next Prompt" keys (`agent.promptKeys`,
  /// read on `agent.actionController`'s time as its timed buttons read
  /// it); null when the script keeps none for this prompt.
  double? _windowLeft(GameAgent a) => _quiet(() {
    _load();
    return switch (session.lua.sm.pcallMain(_leftFn, [a.name]).firstOrNull) {
      final num n => n.toDouble(),
      _ => null,
    };
  });

  /// Runs [f], the autopilot's own Lua, leaving the ids the game's next
  /// Lua objects get (its tables' pointer hashes) as they were: a replay of
  /// the route runs no autopilot, only the input it posted.
  T _quiet<T>(T Function() f) {
    final next = luaNextId;
    try {
      return f();
    } finally {
      luaNextId = next;
    }
  }

  static const _chunk = '''
    return function(name)
      local a = AgentFind(name)
      local c = a and a.actionController
      if not c or not a.promptKeys then return end
      local now = ControllerGetTime(c)
      for _, key in ipairs(a.promptKeys) do
        if key[3] == false and key[2] > now then return key[2] - now end
      end
      return ControllerGetLength(c) - now
    end, function(age)
      local left
      local look = function(id)
        local c = id and DlgGetCurPlaybackController(id)
        if not c or not ControllerIsPlaying(c) then return end
        local t = ControllerGetTime(c)
        if t <= age + 0.5 then
          local l = ControllerGetLength(c) - t
          if not left or l < left then left = l end
        end
      end
      look(Dialog_GetCurrentID())
      look(Dialog_GetAmbient())
      for _, id in ipairs(Dialog_GetBackground() or {}) do look(id) end
      return left
    end
  ''';

  /// [patient]: whether the struggle at [percent] takes no press now. Its
  /// chore is scrubbed by the percentage, so mashed flat out it races by:
  /// a press whenever the percentage is under a ramp of [struggleTime],
  /// and one every [keepAlive] seconds at the least.
  bool _held(double t, double? percent) {
    final since = t - _struggleSince - struggleLeadIn;
    if (since < 0) return true;
    if (percent == null || t - _lastMash >= keepAlive) return false;
    final ramp = _struggleFrom + since * (1 - _struggleFrom) / struggleTime;
    return percent >= ramp;
  }

  /// [patient]: whether [a]'s prompt, shown for [waited] seconds, is left
  /// up a while longer.
  bool _early(GameAgent a, double waited) {
    final left = _windowLeft(a);
    if (left == null) return false;
    final last = _left[a.name];
    _left[a.name] = left;
    final runs = last == null || left < last - 1e-6;
    return runs ? left > lateMargin : waited < stalledWait;
  }

  Object? _value(GameAgent a, int key) => session.propsOf(a).get(key)?.value;

  /// Whether a QTE or struggle prompt is drawn now.
  bool get promptDrawn => _promptDrawn('');

  /// Whether the agent with the lower-case name [n] is a prompt of a QTE or a
  /// struggle. S2's prompts start with `ui_quicktimeevent`. S1's are
  /// QuickTimeEvent_UI.lua's arrows and buttons, `ui_action_arrow*` and
  /// `ui_action_prompt*` on the screen and `ui_actioninworld_*_arrow` and
  /// `*_icon` in the world. Their parents stay shown with no prompt.
  static bool isPrompt(String n) =>
      n.startsWith('ui_quicktimeevent') ||
      (n.startsWith('ui_action_arrow') || n.startsWith('ui_action_prompt')) &&
          !n.endsWith('parent') ||
      n.startsWith('ui_actioninworld_') &&
          (n.endsWith('_arrow') || n.endsWith('_icon'));

  /// True when a prompt agent of a shown scene is drawn and its lower-case
  /// name holds [part] ([shownOnly]).
  bool _promptDrawn(String part) {
    for (final sc in session.scenes.active) {
      if (sc.hidden) continue;
      for (final a in sc.agents) {
        final n = a.name.toLowerCase();
        if (isPrompt(n) && n.contains(part) && _shown(a)) return true;
      }
    }
    return false;
  }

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

  /// Clicks through an episode's end too ([_end]): the player's live
  /// autopilot, so that a run of the main menu goes on unattended from one
  /// episode into the next. The episode probe clicks these itself.
  bool episodeEnds = false;

  /// [episodeEnds]: the seconds an end's button is up before its click, as
  /// a player reads it first, and the seconds between two looks for one.
  static const endWait = 1.5, endLook = 0.5;

  /// When the end's button was first seen up (negative: none), last looked
  /// for and last clicked.
  double _endSince = -1, _endLooked = -1e9, _endClicked = -1e9;

  late final _command = symbolOfLua('Button - Command');

  /// [episodeEnds]: an episode's end waits for a click on a button. S1's
  /// shows the splash popup of the offline stats notice, as
  /// PlatformIsConnectedToInternet is false, and takes its first button,
  /// which the keyboard has no key for [SRC Menu_EndEpisode.lua,
  /// WidgetInputHandler.imap]. S2's end stats take their call-to-action
  /// button once it continues and the closing credits have ended [SRC
  /// Menu_Stats.lua Menu_Stats_UpdateActionButtons,
  /// Menu_Stats_EndEpisodeContinue]. Returns whether it clicked.
  bool _end(double t) {
    if (t - _endLooked < endLook) return false;
    _endLooked = t;
    final button = _endButton();
    if (button == null) {
      _endSince = -1;
      return false;
    }
    if (_endSince < 0) _endSince = t;
    if (t - _endSince < endWait || t - _endClicked < 3) return false;
    final p = agentScreenPos(session, button.name);
    if (p == null) return false;
    _endClicked = t;
    session.controls.hostCursor = _placed = (x: p.$1, y: p.$2);
    _press(_lmb, agent: session.pick(p.$1, p.$2), x: p.$1, y: p.$2);
    return true;
  }

  /// The button an episode's end waits on (see [_end]), if one is up.
  GameAgent? _endButton() {
    final s = session;
    final popup = s.scenes.findAgent('ui_popupSplash_popupOption1_button');
    if (_shown(popup) && !popup!.scene.hidden) return popup;
    final cta = s.scenes.findAgent('ui_stats_buttonCTA');
    if (!_shown(cta) || cta!.scene.hidden) return null;
    if (_value(cta, _command) != 'Menu_Stats_EndEpisodeContinue()') {
      return null;
    }
    return _creditsPlaying() ? null : cta;
  }

  /// S2's `Credits_IsPlaying`.
  bool _creditsPlaying() => _quiet(() {
    final lua = session.lua;
    final fn = lua.vm.globals.get('Credits_IsPlaying');
    if (fn is! LuaFunction) return false;
    final r = lua.sm.pcallMain(fn, const []);
    return r.isNotEmpty && r.first == true;
  });

  /// Whether QuickTimeEvent.lua has locked [a]'s actions (a won prompt).
  bool _locked(GameAgent a) =>
      // An agent without its table yet has no lock; making the table here
      // would give it an id a replay gives it later, or never.
      session.lua.objects.cache.tableOf(a)?.get('bActionLocked') == true;

  /// The agent the game's reticle has selected (Reticle.lua's
  /// `Reticle_GetSelectedAgent`, which QTE_Trigger reads).
  GameAgent? _reticleSelected() => _quiet(() {
    final lua = session.lua;
    final fn = lua.vm.globals.get('Reticle_GetSelectedAgent');
    if (fn is! LuaFunction) return null;
    final r = lua.sm.pcallMain(fn, const []);
    return r.isEmpty ? null : lua.toAgent(r.first);
  });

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
    // open while it runs. With the window unfocused the dispatch drops
    // every queued event and merges no newly activated map (see
    // formats/telltale/engine-api/input.md, "The gate"), so a background
    // window would lose its presses. The route records the open gate.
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
    if (episodeEnds && _end(t)) return;
    // A struggle in progress: S1's (Struggle_Enter … Finish/Exit), S2's
    // (StruggleQTE_Enter … Finish; only its button kind takes keys).
    var struggling = false, struggling2 = false, full2 = false;
    double? percent;
    GameAgent? struggler;
    for (final a in _agents) {
      if (_value(a, _mashEnabled) == true && _value(a, _complete) != true) {
        struggling = true;
        struggler = a;
        if (_value(a, _percent) case final num n) percent = n.toDouble();
      }
      if (_value(a, _struggle2) == true &&
          _value(a, _paused2) != true &&
          _isButton(_value(a, _type2))) {
        struggling2 = true;
        struggler = a;
        // DoTheMash sets it to 1.01 past 90 %.
        if (_value(a, _percent2) case final num n) {
          percent = n.toDouble();
          full2 = n >= 1;
        }
      }
    }
    if (struggling2 && shownOnly && !_promptDrawn('struggle')) {
      struggling2 = false;
      if (!struggling) struggler = null;
    }
    if (struggling || struggling2) {
      if (_struggleSince < 0) {
        _struggleSince = t;
        _struggleFrom = percent ?? 0;
        _timed = false;
      }
      _struggler = struggler;
      // The chore that times it starts with it (a frame's slack).
      if (patient && !_timed && t - _struggleSince <= 0.3) {
        _timed = _limit(t - _struggleSince) != null;
      }
    } else {
      if (_struggler case final a?) _lost = _value(a, _won) != true;
      _struggler = null;
      _struggleSince = _finishSince = -1;
    }
    final paced = patient && (struggling || struggling2) && !_timed && !_lost;
    s.godNoMash = paced;
    // The finishing move's prompt (ui_struggle_mashFinish*: buttonFinishX/Y/B
    // shown) takes E (Struggle_OnDeathBlowB; any death-blow key with the
    // cursor).
    final finish = s.scenes.findAgent('ui_struggle_buttonFinishX');
    final finish2 = struggling2 && full2 ? _finish2() : null;
    final finishShown =
        (struggling2 ? false : _shown(finish)) || finish2 != null;
    // In pad mode the prompt is a random one of B, X, Y.
    final padFinish = !pad
        ? const <int>[]
        : finish2 != null
        ? [_padFinish2(finish2)]
        : [
            for (final (b, n) in [
              ('B', PadState.buttonB),
              ('X', PadState.buttonX),
              ('Y', PadState.buttonY),
            ])
              if (_shown(s.scenes.findAgent('ui_struggle_buttonFinish$b'))) n,
          ];
    final finishing = finishShown || padFinish.isNotEmpty;
    if (!finishing) {
      _finishSince = -1;
    } else if (_finishSince < 0) {
      _finishSince = t;
    }
    if (finishing &&
        t - _lastFinish >= qteInterval &&
        !(paced && t - _finishSince < finishWait)) {
      _lastFinish = t;
      finishes++;
      pad ? _padPress(padFinish.first) : _press(_vkE);
      return;
    }
    if ((struggling || struggling2) &&
        !finishShown &&
        t - _lastMash >= mashInterval &&
        !(paced && _held(t, percent))) {
      _lastMash = t;
      mashes++;
      _press(_vkQ);
    }
    if (t - _lastQte < qteInterval) return;
    for (final a in _agents) {
      if (_value(a, _showing) != true) {
        if (t - (_shownAt[a.name] ?? -1e9) > 1) _seen.remove(a.name);
        _left.remove(a.name);
        continue;
      }
      _shownAt[a.name] = t;
      // A prompt whose success is the player's failure (S2's shooting
      // gallery: a friendly target's QTE runs ShootingGallery_Failure) is
      // one a player leaves alone.
      if (_value(a, _onSuccess) case final String run
          when run.contains('_Failure(')) {
        continue;
      }
      // A prompt already won locks its agent's actions until the next one
      // (QuickTimeEvent.lua's bActionLocked), while the prompt stays up:
      // the next agent's (the shooting gallery's other targets) is taken.
      if (_locked(a)) continue;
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
      // A target the reticle can't select (the shooting gallery's downed
      // targets, whose prompts stay up) is not aimed at: the next prompt's
      // is.
      if (target != null && _value(target, _selectable) == false) continue;
      if (key != null && shownOnly && !_promptDrawn('')) continue;
      if (target != null && !identical(_reticleSelected(), target)) {
        // An agent prompt (QTE_Trigger acts on the reticle's selection):
        // the mouse onto the agent first, as a player aims, until the
        // game's reticle selects it.
        if (aimCursorAt(s, target.name) case final p?) {
          s.controls.hostCursor = _placed = p;
        }
        return;
      }
      if (patient && _early(a, t - first.$2)) continue;
      _lastQte = t;
      _seen.remove(a.name);
      _left.remove(a.name);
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

  /// QuickTimeEvent.imap on PC: W/A/S/D take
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
