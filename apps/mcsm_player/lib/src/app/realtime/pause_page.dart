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

  /// The popup that shows, `mainMenu` or `exit`.
  String? popup;

  /// A pad's Start of the last read, followed while the menu is closed
  /// too.
  bool start = false;

  /// The id of the UI mod's extension that has the screen.
  String id = 'ui';

  /// The game's hide chore in milliseconds, which the menu fades out over.
  int fade = 600;

  PlaySettings? host;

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
    if ((open != null) == p.shown) return;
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
      }
    });
    widget.log?.call('pause menu: ${p.shown ? 'open' : 'closed'}');
    _showOsCursor();
    if (!p.shown) _gameFocus.requestFocus();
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
        : _pauseList(s, h);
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

  Widget _pauseList(Session s, PlaySettings h) {
    final p = _pause;
    final items = <(String, VoidCallback)>[
      (h.text('label_resumegame', 'Resume Game'), _resumeFromPause),
      if (h.base != null)
        (
          h.text('label_settings', 'Settings'),
          () {
            widget.log?.call('pause menu: settings');
            _panelSet(() => p.settings = true);
          },
        ),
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
    final rowH = UiSkin.listButtonSize.height;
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
          for (final (i, (label, onPressed)) in items.indexed)
            UiAt(
              left: _pauseLeft,
              top: _pauseTop + i * rowH,
              child: UiControl(
                focusNode: p.node(i),
                autofocus: i == p.focus.clamp(0, items.length - 1),
                onSelected: () => p.focus = i,
                onPressed: onPressed,
                stateBuilder: (context, selected, pressed) => UiListButtonLook(
                  label: label,
                  selected: selected,
                  pressed: pressed,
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

  Widget _pausePopup(PlaySettings h, String which) {
    final main = which == 'mainMenu';
    void cancel() {
      final p = _pause;
      _panelSet(() => p.popup = null);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => p.node(p.focus).requestFocus(),
      );
    }

    return FocusScope(
      autofocus: true,
      child: UiPopup(
        header: main
            ? h.text('popup_mainmenu_header', 'Main Menu')
            : h.text('popup_quit_header', 'Exit Game'),
        message: main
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

/// The shade over the game under the menu.
const _pauseShade = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      colors: [Color(0xD0000000), Color(0x90000000)],
      stops: [0.2, 0.7],
    ),
  ),
);
