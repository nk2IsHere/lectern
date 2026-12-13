part of 'realtime_mode.dart';

// The UI's own keys in play ([UiKeyMaps]), which a screen of the UI takes
// before the game, and a pad on the pause menu and the developer page.

extension _MenuKeys on _PlayerAppState {
  /// Posts the key event [e] to a screen of the UI that takes it. Returns
  /// whether one took it. The game receives neither the way down nor the
  /// way up of a key that a screen took. A held left or right key steps a
  /// player's row again on each repeat, as the game's keys step its
  /// sliders.
  bool _uiKey(KeyEvent e) {
    if (e is KeyUpEvent) return _uiKeys.remove(e.logicalKey);
    if (e is KeyRepeatEvent && _uiKeys.contains(e.logicalKey)) {
      if (_uiKeyOf(e.logicalKey) case final k?
          when k == UiKey.left || k == UiKey.right) {
        _postUiKey(k);
      }
      return true;
    }
    if (e is! KeyDownEvent) return _uiKeys.contains(e.logicalKey);
    final key = _uiKeyOf(e.logicalKey);
    if (key == null || !_postUiKey(key)) return false;
    _uiKeys.add(e.logicalKey);
    return true;
  }

  /// Posts the input that an open screen gives for [key]. Returns whether
  /// one took it.
  bool _postUiKey(UiKey key) {
    if (UiKeyMaps.maps.isEmpty) return false;
    final s = widget.session;
    final hit = UiKeyMaps.map(s.view.shownUis, key);
    if (hit == null) return false;
    final (_, e) = hit;
    _frameLog?.note('ui key ${key.name}');
    s.sim.post(ExtensionOp(hit.$1, e));
    return true;
  }

  /// The UI's own key of [key]. Q and E switch tabs. The game's keys of the
  /// menus, by the player's bindings, go to a screen first: the arrows, W
  /// and S, Enter and Space.
  UiKey? _uiKeyOf(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyQ) return UiKey.tabLeft;
    if (key == LogicalKeyboardKey.keyE) return UiKey.tabRight;
    final game = widget.bindings?.gameInput(UiInput.key(key.keyId));
    return switch (LogicalKeyboardKey.findKeyByKeyId(game?.code ?? key.keyId)) {
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.keyS => UiKey.down,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.keyW => UiKey.up,
      LogicalKeyboardKey.arrowLeft => UiKey.left,
      LogicalKeyboardKey.arrowRight => UiKey.right,
      LogicalKeyboardKey.enter || LogicalKeyboardKey.space => UiKey.press,
      _ => null,
    };
  }

  /// The pad of the frame for the pause menu and the developer page, which
  /// take its buttons. Returns the idle state that the game receives
  /// meanwhile. A pad's Start answers the pause menu as [_pauseStart].
  PadState _menuPad(PadReading r) {
    final (x, y) = r.leftStick;
    final d = _dev;
    final start = r.pressed(PadButton.start);
    if (_pause.shown && !d.open && start && !_pause.start) _pauseStart();
    _pause.start = start;
    d.pad.update(
      UiPadButtons(
        up: r.pressed(PadButton.dpadUp) || y > 0.5,
        down: r.pressed(PadButton.dpadDown) || y < -0.5,
        left: r.pressed(PadButton.dpadLeft) || x < -0.5,
        right: r.pressed(PadButton.dpadRight) || x > 0.5,
        accept: r.pressed(PadButton.a),
        back: r.pressed(PadButton.b),
        tabLeft: r.pressed(PadButton.leftShoulder),
        tabRight: r.pressed(PadButton.rightShoulder),
        raw: padButtonsOf(r),
      ),
      const Duration(milliseconds: 16),
    );
    return PadState.idle;
  }
}
