part of 'realtime_mode.dart';

// The pause menu in play, shown while the UI mod's screen `pause` is open.
// It holds the list, Settings over the main menu's tabs and the popups of
// Main Menu and Exit Game, over the dimmed game. The game's own Lua takes
// its actions.

/// The pause menu's state.
final class _PauseMenu {
  /// The screen `pause` was open in the last frame.
  bool shown = false;

  /// Resume Game was pressed, and the menu fades out while the game closes
  /// it.
  bool closing = false;

  bool settings = false;
  int tab = 0;

  /// The list's button that has the focus, as Settings returns to it.
  int focus = 0;

  /// The popup that shows, `mainMenu`, `exit` or `start`.
  String? popup;

  /// Runs after OK in the popup `start`, which a mod's script asks for. The
  /// menu opens for it while [askWait] frames are left.
  void Function()? onStart;
  int askWait = 0;

  /// The screen of a player script that the menu opens for, and whether the
  /// game goes on once that screen closes.
  String? openAt;
  bool direct = false;

  /// The mod's screen that the player picked in the list, by its name in the
  /// UI model, and whether it is open. The game's Lua opens it a few frames
  /// after the press.
  String? modScreen;
  bool modOpen = false;

  /// The screen of a player script in the list's place, by its name in the
  /// scripts' UI model.
  String? scriptScreen;

  /// The frames that the menu has waited for [modScreen].
  int modWait = 0;

  /// A pad's Start of the last read, followed while the menu is closed
  /// too.
  bool start = false;

  /// The id of the UI mod's extension that has the screen.
  String id = 'ui';

  /// The game's hide chore in milliseconds, which the menu fades out over.
  int fade = 600;

  PlaySettings? host;

  /// The UI model that holds the menu's screen.
  UiReplica? replica(Session s) {
    for (final (i, ui) in s.view.shownUis) {
      if (i == id) return ui;
    }
    return null;
  }

  /// The focus of each of the list's buttons, which the list gives back
  /// after a popup.
  final nodes = <FocusNode>[];

  FocusNode node(int i) {
    while (nodes.length <= i) {
      nodes.add(FocusNode(debugLabel: 'pause ${nodes.length}'));
    }
    return nodes[i];
  }

  void dispose() {
    for (final n in nodes) {
      n.dispose();
    }
    host?.dispose();
  }

  void reset() {
    closing = false;
    settings = false;
    tab = 0;
    focus = 0;
    popup = null;
    direct = false;
    noMod();
  }

  void noMod() {
    modScreen = null;
    scriptScreen = null;
    modOpen = false;
    modWait = 0;
  }
}

extension _PausePage on _PlayerAppState {
  /// The open screen `pause` of [s] with its extension's id, or null.
  (String, UiScreen)? _pauseScreen(Session s) {
    for (final (id, ui) in s.view.shownUis) {
      if (ui.screens['pause'] case final p? when p.open) return (id, p);
    }
    return null;
  }

  /// The game's screen about the player's mods, or null without mods.
  UiScreen? _modsScreen(Session s) {
    for (final (_, ui) in s.view.shownUis) {
      if (ui.screens[modsScreen] case final p?) return p;
    }
    return null;
  }

  /// Follows the screen `pause` of the frame. The menu shows as the screen
  /// opens and the game gets the keys back as it closes.
  void _watchPause(Session s) {
    final open = _pauseScreen(s);
    final p = _pause;
    if (p.askWait > 0 && open == null && --p.askWait == 0) {
      p.onStart = p.openAt = null;
    }
    if ((open != null) == p.shown) return _watchModScreen(s);
    if (open == null) _closeModScreen();
    _panelSet(() {
      p.shown = open != null;
      if (open case (final id, final screen)) {
        p
          ..reset()
          ..id = id
          ..fade = switch (screen.items['menu']?.values['fade']) {
            final double s => (s * 1000).round(),
            _ => 600,
          };
        final h = p.host ??= PlaySettings(
          post: (e) => s.sim.post(ExtensionOp(p.id, e)),
          changed: () => _panelSet(() {}),
        );
        h.read(screen);
        h.settingsChanges.apply();
        if (p.askWait > 0 && p.openAt == null) p.popup = 'start';
        p.askWait = 0;
      }
    });
    if (!p.shown) _scriptScreens?.feedPause('', null);
    if (p.shown) _openWanted(s);
    widget.log?.call('pause menu: ${p.shown ? 'open' : 'closed'}');
    _showOsCursor();
    if (!p.shown) _gameFocus.requestFocus();
  }

  /// Follows the mod's screen that the player picked. The menu shows it in
  /// the list's place from its opening until it closes or fails.
  void _watchModScreen(Session s) {
    final p = _pause;
    if (p.scriptScreen case final own?) {
      if (s.modScreens.value.screens[own]?.problem != null) {
        _closeModScreen();
      } else if (!(_scriptScreens?.model.isOpen(own) ?? false)) {
        _panelSet(p.noMod);
        if (p.direct) _resumeFromPause();
      }
      return;
    }
    final name = p.modScreen;
    if (name == null) return;
    final open = p.replica(s)?.screens[name]?.open ?? false;
    if (s.modScreens.value.screens[name]?.problem != null) {
      _closeModScreen();
    } else if (open != p.modOpen) {
      _panelSet(() => open ? p.modOpen = true : p.noMod());
    } else if (!open && ++p.modWait > _modFrames) {
      widget.log?.call('pause menu: the mod did not open its screen $name');
      p.noMod();
    }
  }

  /// Opens the screen [name] of a mod through the model's item [entry]. A
  /// mod without that screen file leaves the list as it is.
  void _openModScreen(Session s, String entry, String name) {
    final p = _pause;
    if (p.modScreen != null) return;
    if (s.modScreens.value.screens[name]?.problem != null ||
        !s.modScreens.value.screens.containsKey(name)) {
      widget.log?.call('pause menu: the screen $name cannot be drawn');
      return;
    }
    widget.log?.call('pause menu: $name');
    _panelSet(() => p.modScreen = name);
    s.sim.post(ExtensionOp(p.id, UiEvent('player_mods', entry, 'press')));
  }

  /// Opens the screen of the row [e] of a player script.
  void _openScriptScreen(Session s, ScriptEntry e) {
    final p = _pause;
    final mine = _scriptScreens;
    if (mine == null || p.modScreen != null || p.scriptScreen != null) return;
    // The list's stand-in would show under it.
    mine.feedPause('', null);
    if (!mine.pick(e, screens: s.modScreens.value)) {
      widget.log?.call('pause menu: the screen ${e.screen} cannot be drawn');
      return _panelSet(() {});
    }
    widget.log?.call('pause menu: ${e.screen}');
    _panelSet(() => p.scriptScreen = e.screen);
  }

  /// Opens the screen that [_openPauseAt] asked for in the menu that just
  /// opened.
  void _openWanted(Session s) {
    final p = _pause, name = p.openAt;
    p.openAt = null;
    for (final e in _scriptScreens?.pauseEntries ?? const <ScriptEntry>[]) {
      if (e.screen != name || !e.run.plays) continue;
      p.direct = true;
      return _openScriptScreen(s, e);
    }
  }

  /// Opens the pause menu as the game's own key does, at the row with the
  /// screen [name] of a player script. The game goes on as that screen closes.
  bool _openPauseAt(String name) {
    final p = _pause, play = _scriptPlay;
    if (play == null || p.shown || !play.playing) return false;
    p
      ..openAt = name
      ..askWait = _askFrames;
    return play.press(UiInput.key(LogicalKeyboardKey.escape.keyId), 0.1);
  }

  /// Closes the mod's screen and returns to the list, or to the game when the
  /// menu opened for the screen alone.
  void _closeModScreen() {
    final p = _pause;
    if (p.scriptScreen case final own?) {
      _scriptEvent(UiEvent(own, '', 'close'));
      final direct = p.direct;
      _panelSet(p.noMod);
      if (direct && p.shown) _resumeFromPause();
      return;
    }
    final name = p.modScreen;
    if (name == null) return;
    widget.session.sim.post(ExtensionOp(p.id, UiEvent(name, '', 'close')));
    _panelSet(p.noMod);
  }

  void _pausePost(String action) => widget.session.sim.post(
    ExtensionOp(_pause.id, UiEvent('pause', 'menu', action)),
  );

  void _resumeFromPause() {
    if (_pause.closing) return;
    widget.log?.call('pause menu: resume');
    _panelSet(() => _pause.closing = true);
    _pausePost('resume');
  }

  /// Answers a pad's Start. It goes back one page in Settings and resumes
  /// the game on the list, as the exes close the menu by Start.
  void _pauseStart() {
    final p = _pause;
    if (p.popup != null) return _panelSet(() => p.popup = null);
    if ((p.modScreen ?? p.scriptScreen) != null) return _closeModScreen();
    if (!p.settings) return _resumeFromPause();
    final ctx = primaryFocus?.context;
    if (ctx != null) Actions.maybeInvoke(ctx, const UiBackIntent());
  }

  Widget _pauseView(Session s, Rect screen) {
    final p = _pause;
    final h = p.host!;
    h.mods.screen = _modsScreen(s);
    final look = widget.menuSettings?.call();
    h
      ..base = look?.options.withRenderPrefs(s.renderPrefs, (k, v) {
        s.setRenderPref(k, v);
        UiSettingsExtensions.optionsChanged(s.renderPrefs);
        _panelSet(() {});
      })
      ..episodes = look?.catalog ?? const {}
      ..onBack = () {
        widget.log?.call('pause menu: back from settings');
        _panelSet(() => p.settings = false);
      };
    final page = p.settings && h.base != null
        ? UiSettingsScreen(
            h.page(p.tab, (i) => _panelSet(() => p.tab = i)),
            // A page of a mod keeps its focus apart from the tabs'.
            key: ValueKey(h.modShown ?? ''),
          )
        : _pauseModScreen(s) ??
              _pauseScriptScreen(s) ??
              // A menu that opened for a screen alone never shows its list.
              (p.direct && p.closing ? const SizedBox.shrink() : null) ??
              _pauseStandIn(s, h) ??
              _pauseList(s, h);
    return Positioned.fromRect(
      rect: screen,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        builder: (_, t, child) => Opacity(opacity: t, child: child),
        child: AnimatedOpacity(
          opacity: p.closing ? 0 : 1,
          duration: Duration(milliseconds: p.fade),
          child: IgnorePointer(
            ignoring: p.closing,
            child: ExcludeFocus(
              excluding: p.closing,
              child: FocusScope(
                autofocus: true,
                child: UiTheme(
                  kit: s.uiKit.value,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const IgnorePointer(child: _pauseShade),
                      ExcludeFocus(
                        excluding: p.popup != null,
                        child: UiView(child: page),
                      ),
                      if (p.popup case final which?)
                        UiView(child: _pausePopup(h, which)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The mod's screen in the list's place, or null while none is open.
  Widget? _pauseModScreen(Session s) {
    final p = _pause;
    final mods = s.modScreens.value;
    final screen = p.modOpen ? mods.screens[p.modScreen] : null;
    final ui = p.replica(s);
    if (screen == null || ui == null) return null;
    return ModScreenView(
      key: ValueKey(screen.name),
      screens: mods,
      screen: screen,
      ui: ui,
      post: (e) => s.sim.post(ExtensionOp(p.id, e)),
      keys: true,
      onBack: _closeModScreen,
    );
  }

  /// The screen of a player script in the list's place, or null while none is
  /// open.
  Widget? _pauseScriptScreen(Session s) {
    final mine = _scriptScreens;
    final mods = s.modScreens.value;
    final screen = mods.screens[_pause.scriptScreen];
    if (mine == null || screen == null) return null;
    return ModScreenView(
      key: ValueKey(screen.name),
      screens: mods,
      screen: screen,
      ui: mine.ui,
      post: _scriptEvent,
      keys: _pause.popup == null,
      onBack: _closeModScreen,
    );
  }

  /// The entries of the mods in their order, each with its item's name, its
  /// label and its screen.
  List<(String, String, String)> _modEntries(Session s) {
    final items = _pause.replica(s)?.screens['player_mods']?.items;
    return [
      if (items != null)
        for (final MapEntry(key: name, value: i) in items.entries)
          if (name.contains('#pause'))
            if ((i.values['label'], i.values['screen']) case (
              final String label,
              final String screen,
            ))
              (name, label, screen),
    ];
  }

  /// The list as the screen of a mod draws it, or null for Lectern's own. Its
  /// event `press` with an entry's item presses the entry. Escape resumes the
  /// game whatever the screen does.
  Widget? _pauseStandIn(Session s, PlaySettings h) {
    final mine = _scriptScreens;
    final mods = s.modScreens.value;
    final screen = mods.screens[mine?.pauseScreen];
    if (mine == null || screen == null || screen.problem != null) return null;
    final items = _pauseItems(s, h);
    mine.feedPause(h.text('header_pause', 'Paused'), [
      for (final (label, _) in items) label,
    ]);
    return ModScreenView(
      key: ValueKey(screen.name),
      screens: mods,
      screen: screen,
      ui: mine.ui,
      post: (e) {
        final n = e.action == 'press' && e.item.startsWith('entries#')
            ? int.tryParse(e.item.substring(8))
            : null;
        if (n != null && n >= 1 && n <= items.length) items[n - 1].$2();
        _scriptEvent(e);
      },
      keys: true,
      onBack: _resumeFromPause,
    );
  }

  /// The entries of the list, each with its label and its press.
  List<(String, VoidCallback)> _pauseItems(Session s, PlaySettings h) {
    final p = _pause;
    return [
      (h.text('label_resumegame', 'Resume Game'), _resumeFromPause),
      if (h.base != null)
        (
          h.text('label_settings', 'Settings'),
          () {
            widget.log?.call('pause menu: settings');
            _panelSet(() => p.settings = true);
          },
        ),
      for (final (entry, label, screen) in _modEntries(s))
        (label, () => _openModScreen(s, entry, screen)),
      for (final e in _scriptScreens?.pauseEntries ?? const <ScriptEntry>[])
        if (e.run.plays) (e.label, () => _openScriptScreen(s, e)),
      (
        h.text('label_mainmenu', 'Main Menu'),
        () => _panelSet(() => p.popup = 'mainMenu'),
      ),
      (
        h.text('label_exitgame', 'Exit Game'),
        () => _panelSet(() => p.popup = 'exit'),
      ),
      if (s.developerKeys) ('Developer', _openDeveloper),
    ];
  }

  Widget _pauseList(Session s, PlaySettings h) {
    final p = _pause;
    final items = _pauseItems(s, h);
    final rowH = UiSkin.listButtonSize.height;
    Widget button(int i, (String, VoidCallback) item) => UiControl(
      focusNode: p.node(i),
      autofocus: i == p.focus.clamp(0, items.length - 1),
      onSelected: () => p.focus = i,
      onPressed: item.$2,
      stateBuilder: (context, selected, pressed) => UiListButtonLook(
        label: item.$1,
        selected: selected,
        pressed: pressed,
      ),
    );
    return UiInputScope(
      onBack: _resumeFromPause,
      child: Stack(
        children: [
          // The title's left edge is the buttons' left edge.
          UiAt(
            left: _pauseLeft + 6,
            top: UiSettingsLayout.crumbTop,
            child: UiText(
              h.text('header_pause', 'Paused'),
              style: UiStyles.title,
              maxLines: 1,
            ),
          ),
          if (items.length <= _pauseRows)
            for (final (i, item) in items.indexed)
              UiAt(
                left: _pauseLeft,
                top: _pauseTop + i * rowH,
                child: button(i, item),
              )
          else
            // The keys and a pad scroll the button that they select into
            // view.
            UiAt(
              left: _pauseLeft,
              top: _pauseTop,
              child: Builder(
                builder: (context) => SizedBox(
                  height: _pauseRows * rowH * UiScale.of(context),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final (i, item) in items.indexed) button(i, item),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // A popup shows its own hint line.
          if (p.popup == null)
            UiHintLine([
              UiHint(
                'Select',
                keys: [UiInput.key(LogicalKeyboardKey.enter.keyId)],
                pad: const [UiInput.pad(0)],
                role: UiHintRole.press,
              ),
              UiHint(
                h.text('label_resumegame', 'Resume Game'),
                keys: [UiInput.key(LogicalKeyboardKey.escape.keyId)],
                pad: const [UiInput.pad(1)],
                role: UiHintRole.back,
              ),
            ]),
        ],
      ),
    );
  }

  /// Asks in the menu whether a mod may leave the episode, and opens the menu
  /// for it as the game's own key does.
  bool _askToLeave(void Function() onYes) {
    final p = _pause;
    final play = _scriptPlay;
    if (play == null || (p.shown ? p.closing : !play.playing)) return false;
    p.onStart = onYes;
    if (p.shown) {
      _panelSet(() => p.popup = 'start');
      return true;
    }
    p.askWait = _askFrames;
    return play.press(UiInput.key(LogicalKeyboardKey.escape.keyId), 0.1);
  }

  Widget _pausePopup(PlaySettings h, String which) {
    final main = which != 'exit';
    void cancel() {
      final p = _pause;
      p.onStart = null;
      _panelSet(() => p.popup = null);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => p.node(p.focus).requestFocus(),
      );
    }

    return FocusScope(
      autofocus: true,
      child: UiPopup(
        header: which == 'start'
            ? 'Start Episode'
            : main
            ? h.text('popup_mainmenu_header', 'Main Menu')
            : h.text('popup_quit_header', 'Exit Game'),
        message: which == 'start'
            ? 'A mod wants to start an episode. All unsaved progress will be '
                  'lost.'
            : main
            ? h.text(
                'popup_mainmenu_message',
                'Are you sure you want return to the Main Menu? All unsaved '
                    'progress will be lost.',
              )
            : h.text(
                'popup_quit_message',
                'Are you sure you want to quit the game and return to the '
                    'desktop? All unsaved progress will be lost.',
              ),
        buttons: [
          UiPopupButton(h.text('label_ok', 'OK'), () {
            if (which == 'start') {
              // A second press finds nothing to start.
              final start = _pause.onStart;
              _pause.onStart = null;
              return start?.call();
            }
            _panelSet(() => _pause.closing = true);
            _pausePost(main ? 'mainMenu' : 'exit');
          }),
          UiPopupButton(h.text('label_cancel', 'Cancel'), cancel),
        ],
        onBack: cancel,
        backLabel: h.text('label_cancel', 'Cancel'),
      ),
    );
  }
}

/// The list's place, as the main menu places its list.
const _pauseLeft = 135.0, _pauseTop = 190.0;

/// The most buttons that show at once above the hint line.
const _pauseRows = 8;

/// The frames that a question of a mod's script waits for the menu.
const _askFrames = 60;

/// The frames that the menu waits for a mod to open its screen.
const _modFrames = 120;

/// The shade over the game under the menu.
const _pauseShade = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      colors: [Color(0xD0000000), Color(0x90000000)],
      stops: [0.2, 0.7],
    ),
  ),
);
