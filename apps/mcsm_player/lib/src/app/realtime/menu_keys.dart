part of 'realtime_mode.dart';

// The UI's own keys in play ([UiKeyMaps]), which a screen of the UI takes
// before the game: Q and E switch the settings' tabs, and the game's keys of
// the menus move the focus to the pause menu's Developer entry and the
// player's rows of the settings pages ([UiPlayerRows]) and change those rows.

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
    if (e.item == UiDeveloperEntry.item) return _developerEvent(e.action);
    if (e.item == UiPlayerRows.item) {
      final took = UiPlayerRows.answer(
        e.action,
        e.value is String ? e.value! as String : null,
        s.uiKit.value.sounds,
      );
      widget.log?.call('player row: ${e.action} ${e.value ?? ''}');
      return took;
    }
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

  /// The pad of the frame for the Developer entry and its page and the
  /// player's rows of the settings pages. Returns the state that the game
  /// receives. It is idle while the page shows and lacks the buttons that
  /// the entry or a row took.
  PadState _menuPad(PadReading r, PadState p) {
    final (x, y) = r.leftStick;
    final up = r.pressed(PadButton.dpadUp) || y > 0.5,
        down = r.pressed(PadButton.dpadDown) || y < -0.5,
        left = r.pressed(PadButton.dpadLeft) || x < -0.5,
        right = r.pressed(PadButton.dpadRight) || x > 0.5;
    final press = r.pressed(PadButton.a);
    final d = _dev;
    final start = r.pressed(PadButton.start);
    if (_pause.shown && !d.open && start && !_pause.start) _pauseStart();
    _pause.start = start;
    if (d.open || _pause.shown) {
      d.pad.update(
        UiPadButtons(
          up: up,
          down: down,
          left: left,
          right: right,
          accept: press,
          back: r.pressed(PadButton.b),
          tabLeft: r.pressed(PadButton.leftShoulder),
          tabRight: r.pressed(PadButton.rightShoulder),
          raw: padButtonsOf(r),
        ),
        const Duration(milliseconds: 16),
      );
      d.held(up, down, left, right, press);
      return PadState.idle;
    }
    var took = false;
    if (up && !d.up) took |= _postUiKey(UiKey.up);
    if (down && !d.down) took |= _postUiKey(UiKey.down);
    if (left && !d.left) took |= _postUiKey(UiKey.left);
    if (right && !d.right) took |= _postUiKey(UiKey.right);
    if (press && !d.press) took |= _postUiKey(UiKey.press);
    d.held(up, down, left, right, press);
    if (!took && !UiDeveloperEntry.focused && UiPlayerRows.focused == null) {
      return p;
    }
    // The game keeps its selection under the entry or the row.
    return PadState(
      buttons: p.buttons & ~1,
      lx: PadState.axisCentre,
      ly: PadState.axisCentre,
      pov: PadState.povCentred,
      rx: p.rx,
      ry: p.ry,
      z: p.z,
      xbox: p.xbox,
    );
  }
}
