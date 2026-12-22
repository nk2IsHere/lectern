// The mods' player scripts and the input of play. They get the keys and the
// pad before Lectern and the game do, press inputs of the game and change its
// clock (docs/areas/player.md, "Player scripts").
part of 'realtime_mode.dart';

/// An input that a script holds, with the game time left.
final class _ScriptPress {
  _ScriptPress(this.input, this.left);
  final UiInput input;
  double left;
}

/// The input and the clock of one session for the player scripts.
final class _ScriptPlay implements ScriptControls {
  _ScriptPlay(this._state);
  final _PlayerAppState _state;

  /// The keys that a script or an action took on their way down, by key id,
  /// with the action. The game does not receive their way up either.
  final keys = <int, ModAction?>{};

  /// The pad's buttons of the last reading and those that a script or an
  /// action took, bit n for the code n.
  int pad = 0, padTaken = 0;

  /// The actions of the pad's buttons that are down.
  final padActions = <int, ModAction>{};

  final presses = <_ScriptPress>[];

  /// The run ahead that waits for the end of the frame.
  FastForwardTarget? ahead;

  /// The note over the game, and the timer that takes it away.
  String? note;
  Timer? _noteEnd;

  /// The game takes the input of the person.
  bool get playing =>
      ahead == null &&
      _state.mounted &&
      _state._simError == null &&
      !_state._reviewing &&
      !_state._dev.open &&
      !_state._pause.shown;

  DebugState get _clock => _state.widget.debug;

  @override
  bool press(UiInput input, double seconds) {
    if (!playing || _clock.halted) return false;
    for (final p in presses) {
      if (p.input != input) continue;
      p.left = math.max(p.left, seconds);
      return true;
    }
    if (input.kind == UiInputKind.pad) {
      if (_state.widget.pads == null) return false;
    } else {
      _post(input, true);
    }
    presses.add(_ScriptPress(input, seconds));
    return true;
  }

  void _post(UiInput input, bool down) {
    final p = postedOf(input);
    if (p == null) return;
    final s = _state.widget.session;
    s.sim.post(KeyOp(p.vk, down));
    final type = down ? 0 : 1;
    s.sim.post(
      p.mouse
          ? PostOp(
              p.code,
              type,
              x: s.view.cursor.x,
              y: s.view.cursor.y,
              pick: true,
            )
          : PostOp(p.code, type),
    );
  }

  /// Lets the inputs go whose time is over, before a frame of [dt] seconds.
  /// Each one is down for a frame at least.
  void step(double dt) {
    for (var i = presses.length - 1; i >= 0; i--) {
      final p = presses[i];
      if (p.left > 0) {
        p.left -= dt;
        continue;
      }
      presses.removeAt(i);
      if (p.input.kind != UiInputKind.pad) _post(p.input, false);
    }
  }

  /// Lets every input go.
  void letGo() {
    for (final p in presses) {
      if (p.input.kind != UiInputKind.pad) _post(p.input, false);
    }
    presses.clear();
  }

  @override
  double get speed => _clock.modSpeed;

  @override
  set speed(double v) {
    if (v == _clock.modSpeed) return;
    _clock.modSpeed = v;
    if (v == 1) return _say(null);
    _say(speedText(v));
    _noteEnd = Timer(const Duration(seconds: 2), () => _say(null));
  }

  @override
  bool get held => _clock.modHold;

  @override
  bool hold(bool on) {
    if (on == held) return true;
    if (on && !playing) return false;
    if (on) _state._letGo();
    _clock.modHold = on;
    _state.widget.session.output?.setPaused(_clock.halted);
    return true;
  }

  @override
  bool forward({required bool scene}) {
    if (!playing || _clock.halted) return false;
    ahead = FastForwardTarget.parse(scene ? 'next:scene' : 'next:choice');
    return true;
  }

  void _say(String? text) {
    _noteEnd?.cancel();
    if (note == text) return;
    note = text;
    if (_state.mounted) _state._refresh();
  }

  void dispose() {
    _noteEnd?.cancel();
    _clock
      ..modSpeed = 1
      ..modHold = false;
  }
}

/// The text of the game's speed [v], such as `Speed 1.5×`.
String speedText(double v) =>
    'Speed ${v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

extension _PlayerScriptInput on _PlayerAppState {
  /// Gives the key event [e] to the scripts and the mods' actions. Returns
  /// whether one took the key. A key that opens the pause menu starts a
  /// stopped clock again and goes on to the game, which opens the menu.
  bool _scriptKey(KeyEvent e) {
    final play = _scriptPlay;
    if (_scripts == null || play == null) return false;
    final scripts = PlayerScripts.shared!;
    final id = e.logicalKey.keyId;
    final keys = play.keys;
    if (e is KeyRepeatEvent) return keys.containsKey(id);
    final input = UiInput.key(id);
    if (e is KeyUpEvent) {
      final took = keys.containsKey(id);
      final a = keys.remove(id);
      scripts.input(input, false);
      if (a != null) scripts.action(a, false);
      return took;
    }
    if (!play.playing) return false;
    final took = scripts.input(input, true);
    if (_bindings.opensMenu(input)) {
      play.hold(false);
      return false;
    }
    if (took) {
      keys[id] = null;
      return true;
    }
    final a = _bindings.modAction(input);
    if (a == null || !scripts.action(a, true)) return false;
    keys[id] = a;
    return true;
  }

  /// The pad's reading [r] as Lectern and the game get it, without the
  /// buttons that a script or an action took and with those that a script
  /// holds.
  PadReading _scriptPad(PadReading r) {
    final play = _scriptPlay!;
    final scripts = PlayerScripts.shared!;
    final now = padButtonsOf(r);
    for (var edges = now ^ play.pad, n = 0; edges != 0; edges >>= 1, n++) {
      if (edges & 1 == 0) continue;
      final input = UiInput.pad(n);
      if ((now >> n) & 1 == 0) {
        play.padTaken &= ~(1 << n);
        scripts.input(input, false);
        if (play.padActions.remove(n) case final a?) scripts.action(a, false);
        continue;
      }
      if (!play.playing) continue;
      final took = scripts.input(input, true);
      if (_bindings.opensMenu(input)) {
        play.hold(false);
        continue;
      }
      final a = took ? null : _bindings.modAction(input);
      if (a != null && scripts.action(a, true)) {
        play.padActions[n] = a;
      } else if (!took) {
        continue;
      }
      play.padTaken |= 1 << n;
    }
    play.pad = now;
    var held = 0;
    for (final p in play.presses) {
      if (p.input.kind == UiInputKind.pad) {
        held |= 1 << _bindings.pad[p.input.code];
      }
    }
    final taken = play.padTaken;
    if (taken == 0 && held == 0) return r;
    double trigger(int n, double v) => (held >> n) & 1 != 0
        ? 1
        : (taken >> n) & 1 != 0
        ? 0
        : v;
    return PadReading(
      connected: r.connected || held != 0,
      xbox: r.xbox,
      buttons: (r.buttons & ~taken) | (held & 0x3fff),
      leftStick: r.leftStick,
      rightStick: r.rightStick,
      leftTrigger: trigger(UiInput.padLeftTrigger, r.leftTrigger),
      rightTrigger: trigger(UiInput.padRightTrigger, r.rightTrigger),
      name: r.name,
    );
  }

  // alloc-cold: once per run ahead that a script asks for.
  /// Runs the game to [target] without drawing it.
  Future<void> _scriptAhead(FastForwardTarget target) async {
    final play = _scriptPlay!;
    play.letGo();
    _letGo();
    play._say('Skipping ahead…');
    final r = await _runTo(target);
    play.ahead = null;
    play._say(null);
    if (mounted) {
      PlayerScripts.shared?.forwarded(switch (r.why) {
        'slice end' => 'end',
        final why => why,
      });
    }
  }

  void _refresh() => _panelSet(() {});
}
