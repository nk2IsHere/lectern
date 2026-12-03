part of 'realtime_mode.dart';

// The developer page that the pause menu's Developer entry opens. It holds
// the F1 panel's tools that fit a paused game in the menus' look over the
// dimmed game. The keys, a pad and the mouse move its focus.

/// The developer page's state.
final class _DeveloperMenu {
  bool open = false;
  int tab = 0;

  /// The route a restart replays, as the F1 panel's route choice.
  String? route;

  /// A pad's buttons move the page's focus while it shows.
  final pad = UiPadNavigator();

  /// The pad's buttons of the last read, for the entry's presses.
  bool down = false, up = false, press = false;

  /// The pad as it is and as the game received it last.
  PadState base = PadState.idle, posted = PadState.idle;
}

extension _DeveloperPage on _PlayerAppState {
  void _openDeveloper() {
    _panelSet(() {
      _dev.open = true;
      UiDeveloperEntry.pageOpen = true;
    });
    _showOsCursor();
  }

  void _closeDeveloper() {
    _panelSet(() {
      _dev.open = false;
      UiDeveloperEntry.pageOpen = false;
    });
    _showOsCursor();
    _gameFocus.requestFocus();
  }

  /// Answers an event of the Developer entry, which the game never
  /// receives. Returns true.
  bool _developerEvent(String action) {
    switch (action) {
      case 'focus':
        UiDeveloperEntry.focused = true;
      case 'blur':
        UiDeveloperEntry.focused = false;
      case 'open':
        _openDeveloper();
    }
    return true;
  }

  /// The UI's own key of [key]. Q and E switch tabs. With the Developer entry
  /// shown the game's up, down and confirm keys go to it first.
  UiKey? _uiKeyOf(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyQ) return UiKey.tabLeft;
    if (key == LogicalKeyboardKey.keyE) return UiKey.tabRight;
    if (!UiDeveloperEntry.shown) return null;
    final game = widget.bindings?.gameInput(UiInput.key(key.keyId));
    return switch (LogicalKeyboardKey.findKeyByKeyId(game?.code ?? key.keyId)) {
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.keyS => UiKey.down,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.keyW => UiKey.up,
      LogicalKeyboardKey.enter || LogicalKeyboardKey.space => UiKey.press,
      _ => null,
    };
  }

  /// The pad of the frame for the Developer entry and its page. Returns the
  /// state that the game receives. It is idle while the page shows and
  /// lacks the buttons that the entry took.
  PadState _developerPad(PadReading r, PadState p) {
    final (_, y) = r.leftStick;
    final up = r.pressed(PadButton.dpadUp),
        down = r.pressed(PadButton.dpadDown);
    final press = r.pressed(PadButton.a);
    if (_dev.open) {
      _dev.pad.update(
        UiPadButtons(
          up: up || y > 0.5,
          down: down || y < -0.5,
          left: r.pressed(PadButton.dpadLeft),
          right: r.pressed(PadButton.dpadRight),
          accept: press,
          back: r.pressed(PadButton.b),
          tabLeft: r.pressed(PadButton.leftShoulder),
          tabRight: r.pressed(PadButton.rightShoulder),
          raw: padButtonsOf(r),
        ),
        const Duration(milliseconds: 16),
      );
      _dev.up = up;
      _dev.down = down;
      _dev.press = press;
      return PadState.idle;
    }
    var took = false;
    if (down && !_dev.down) took |= _postUiKey(UiKey.down);
    if (up && !_dev.up) took |= _postUiKey(UiKey.up);
    if (press && !_dev.press) took |= _postUiKey(UiKey.press);
    _dev.up = up;
    _dev.down = down;
    _dev.press = press;
    if (!took && !UiDeveloperEntry.focused) return p;
    // The game keeps its selection under the entry.
    return PadState(
      buttons: p.buttons & ~1,
      lx: p.lx,
      ly: PadState.axisCentre,
      pov: PadState.povCentred,
      rx: p.rx,
      ry: p.ry,
      z: p.z,
      xbox: p.xbox,
    );
  }

  /// Resumes the game from its pause menu by its own way back, Escape.
  void _resumeGame() {
    const escape = 0x1B;
    widget.session.sim
      ..post(const KeyOp(escape, true))
      ..post(const PostOp(escape, 0))
      ..post(const KeyOp(escape, false))
      ..post(const PostOp(escape, 1));
  }

  /// The page over the game's screen [screen].
  Widget _developerView(Session s, Rect screen) => Positioned.fromRect(
    rect: screen,
    child: FocusScope(
      autofocus: true,
      child: UiTheme(
        kit: s.uiKit.value,
        child: UiView(
          child: UiSettingsScreen(
            UiSettingsPage(
              path: [UiDeveloperEntry.header, UiDeveloperEntry.label],
              tabs: [_runTab(s), _skipTab(), _savesTab(), _graphicsTab(s)],
              tab: _dev.tab,
              onTab: (i) => _panelSet(() => _dev.tab = i),
              onBack: _closeDeveloper,
            ),
          ),
        ),
      ),
    ),
  );

  static const _speeds = [0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0];

  /// The step of [_speeds] nearest [speed].
  static int _speedIndex(double speed) {
    var best = 0;
    for (var i = 1; i < _speeds.length; i++) {
      if ((_speeds[i] - speed).abs() < (_speeds[best] - speed).abs()) best = i;
    }
    return best;
  }

  List<String> get _routes => [
    if (widget.golden != null) 'golden',
    'this run',
    'none',
  ];

  String get _route => _dev.route ?? _routes.first;

  UiSetting _routeRow(String id) => UiSettingChoice(
    id,
    'Route',
    values: [for (final r in _routes) routeLabel(r)],
    index: _routes.indexOf(_route),
    onChanged: (i) => _panelSet(() => _dev.route = _routes[i]),
    description:
        'The recorded input that a restart plays back. Golden is the '
        'episode\'s reference recording. This Run is your input so far. '
        'None starts without any recorded input.',
  );

  UiSettingsTab _runTab(Session s) {
    final d = widget.debug;
    return UiSettingsTab('run', 'Run', [
      UiSettingCheck(
        'hold',
        'Hold the Game',
        value: d.paused,
        onChanged: _setPaused,
        description:
            'Freezes the game once this menu closes. Turn it off to let the '
            'game run again.',
      ),
      UiSettingButton(
        'step',
        'Step',
        action: 'Step',
        onPressed: () => _panelSet(d.step),
        disabled: d.paused ? null : 'Turn on Hold the Game to step.',
        description: 'Moves the game on by one frame.',
      ),
      UiSettingSlider(
        'speed',
        'Speed',
        value: _speedIndex(d.speed) / (_speeds.length - 1),
        step: 1 / (_speeds.length - 1),
        text: '${d.speed < 1 ? d.speed : d.speed.round()}×',
        onChanged: (v) => _panelSet(
          () => d.speed = _speeds[(v * (_speeds.length - 1)).round()],
        ),
        description:
            'The game\'s speed, from 0.1× to 8×. Sound always plays at '
            'normal speed.',
      ),
      UiSettingCheck(
        'autopilot',
        'Autopilot',
        value: s.autopilotLive,
        onChanged: (on) => _panelSet(() => s.autopilotLive = on),
        description:
            'Plays the quick time events and struggles for you. It also '
            'continues past the end of an episode.',
      ),
      UiSettingCheck(
        'god',
        'God Mode',
        value: s.godMode,
        onChanged: (on) => _panelSet(() {
          s.godMode = on;
          // A failed QTE kills too. The autopilot plays them.
          if (on) s.autopilotLive = true;
        }),
        description:
            'You take no damage in combat and lose no stamina. Also turns on '
            'Autopilot.',
      ),
      const UiSettingHeading('restartHeading', 'Restart'),
      _routeRow('route'),
      UiSettingButton(
        'restart',
        'Restart Episode',
        action: 'Restart',
        onPressed: () {
          _closeDeveloper();
          _restart('t:0', _route);
        },
        description:
            'Starts the episode again and plays back the input chosen in '
            'Route.',
      ),
      if (!s.menuRun)
        UiSettingButton(
          'launcher',
          'Developer Launcher',
          action: 'Open',
          onPressed: () {
            _closeDeveloper();
            widget.onLauncher?.call();
          },
          description: 'Leaves the episode and opens the developer launcher.',
        ),
    ]);
  }

  /// The slice's cutscene and environment chores under their scenes'
  /// headings, as the F1 panel ranks them first.
  UiSettingsTab _skipTab() {
    final rows = <UiSetting>[_routeRow('skipRoute')];
    final groups = <String, List<String>>{};
    for (final c in _chores) {
      final cut = c.indexOf('_cs_');
      if (cut > 0) {
        (groups[c.substring(0, cut)] ??= []).add(c);
      } else if (c.startsWith('env_')) {
        (groups['Environment'] ??= []).add(c);
      }
    }
    final scenes = groups.keys.toList()..sort();
    for (final scene in scenes) {
      rows.add(UiSettingHeading('scene:$scene', scene));
      for (final c in groups[scene]!..sort()) {
        final at = c.indexOf('_cs_');
        rows.add(
          UiSettingButton(
            'chore:$c',
            at > 0 ? c.substring(at + 1) : c,
            action: '',
            onPressed: () {
              _closeDeveloper();
              _resumeGame();
              _skip('chore:$c');
            },
            description:
                '$c\n\nPlays the game fast from now until this animation '
                'starts. Restart At starts the episode again and plays it '
                'fast up to this animation with the input chosen in Route.',
            actions: [
              UiRowAction('Restart At', () {
                _closeDeveloper();
                _restart('chore:$c', _route);
              }),
            ],
          ),
        );
      }
    }
    return UiSettingsTab('skip', 'Skip', rows);
  }

  UiSettingsTab _savesTab() => UiSettingsTab('saves', 'Saves', [
    UiSettingButton(
      'saveHere',
      'Debug Save',
      action: 'Save Here',
      onPressed: _saveHere,
      description: _lastSave == null
          ? 'Saves this moment of the game together with your input so far.'
          : 'Saves this moment of the game together with your input so '
                'far.\n\nLast saved to $_lastSave',
    ),
    UiSettingButton(
      'checkpoint',
      'Last Checkpoint',
      action: 'Continue',
      onPressed: () {
        _closeDeveloper();
        _continue(null);
      },
      description: 'Continues from the game\'s latest checkpoint.',
    ),
    const UiSettingHeading('debugSaves', 'Debug Saves'),
    for (final d in _recentSaves().take(20))
      UiSettingButton(
        'debug:${d.label}',
        d.label,
        action: 'Frame ${d.frame}',
        plain: true,
        onPressed: () {
          _closeDeveloper();
          _loadDebug(d);
        },
        description:
            'Loads this debug save. The episode starts again and plays back '
            'the saved input up to the saved moment.',
      ),
    const UiSettingHeading('gameSaves', 'Game Saves'),
    for (final (name, detail) in _gameSaves())
      UiSettingButton(
        'game:$name',
        name,
        action: 'Continue',
        onPressed: () {
          _closeDeveloper();
          _continue(name);
        },
        description: detail,
      ),
  ]);

  UiSettingsTab _graphicsTab(Session s) {
    final rq = s.renderQuality;
    return UiSettingsTab('graphics', 'Graphics', [
      UiSettingChoice(
        'renderQuality',
        'Render Quality',
        values: [for (var v = 9; v >= 1; v--) '$v'],
        index: 9 - rq.pref.clamp(1, 9),
        onChanged: (i) => _panelSet(() => s.renderQualityPref = 9 - i),
        description:
            'The game\'s own quality setting, which its menus do not show. '
            '7 to 9 draw at the higher level and 1 to 6 at the lower one. In '
            'use now: ${rq.level == 0 ? 'higher' : 'lower'}.',
      ),
      if (s.renderer != null)
        for (final g in graphicsOptions)
          UiSettingChoice(
            g.key,
            g.label,
            values: [for (final (_, label) in g.choices) label],
            index: switch (g.choices.indexWhere(
              (c) => c.$1 == s.graphicsPref(g.key),
            )) {
              final i when i >= 0 => i,
              _ => 0,
            },
            onChanged: (i) =>
                _panelSet(() => s.setGraphicsPref(g.key, g.choices[i].$1)),
            description:
                'Takes effect from the next frame. Its settings key is '
                '${g.key}.',
          ),
    ]);
  }
}
