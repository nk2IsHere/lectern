// Input into the real-time mode: the debug keys, the window's size and
// screen, the cursor and its pointer warp, and pointer events.
part of 'realtime_mode.dart';

/// The runners' pointer warp (macOS MainFlutterWindow.swift, Linux
/// my_application.cc, Windows flutter_window.cpp), and on macOS the OS
/// cursor's hiding over the game area ([OsCursorHider]).
const _cursorChannel = MethodChannel('mcsm/cursor');

/// The macOS runner's key window: it sends `key(bool)` on each change and
/// answers `isKey` (MainFlutterWindow.swift).
const _windowChannel = MethodChannel('mcsm/window');

/// Mouse-look's pointer lock on a Wayland display of Linux, one for the
/// process. The Linux runner answers `wayland` on `mcsm/cursor` with the
/// display and the window's surface (my_application.cc).
final _waylandLook = Platform.isLinux ? WaylandMouseLookHost() : null;

extension _PlayerInput on _PlayerAppState {
  InputBindings get _bindings => widget.bindings ?? PlayerApp._defaultBindings;

  /// The developer tools' keys as the player bound them (F1 the panel, F3
  /// the log, F2 the free camera, F4 the look's editor, F5 a debug save, F6 the frame recorder, F7 the review, F12 a
  /// dump, P holds the game and [ steps it). They act only with developer
  /// keys and never reach the game. While a field of the panel has the
  /// keyboard, a key that types a character is left to the field.
  bool _debugKey(KeyEvent e, {required bool game}) {
    final k = debugKeyOf(_bindings, e.logicalKey);
    // A panel's text field keeps what it types. The panel's other parts leave
    // the keys to the tools.
    final typing =
        !game &&
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null;
    // The review has its own keys, of which Escape closes it.
    if (k == null && !typing && !_reviewing) {
      if (_free.on) _free.key(e);
      if (_tool.view != null && _tool.key(e)) return true;
    }
    if (k == null || (typing && typesCharacter(e.logicalKey))) return false;
    final repeat = k == DebugKey.step && e is KeyRepeatEvent;
    if (e is! KeyDownEvent && !repeat) return true;
    if (!widget.session.developerKeys) return true;
    switch (k) {
      case DebugKey.panel:
        _panelSet(() => _panel = !_panel);
        if (_panel) _tool.close();
        if (_panel) _letGo();
        widget.debug.measureLag(_panel);
      case DebugKey.log:
        _panelSet(() => _showLog = !_showLog);
      case DebugKey.free:
        _free.toggle();
      case DebugKey.look:
        _tool.toggle();
      case DebugKey.dump:
        _dump();
      case DebugKey.save:
        _saveHere();
      case DebugKey.recordFrames:
        _recordFrames();
      case DebugKey.review:
        _reviewing ? _closeReview() : _openReview();
      case DebugKey.hold:
        _setPaused(!widget.debug.paused);
      case DebugKey.step:
        if (widget.debug.paused) _panelSet(widget.debug.step);
    }
    return true;
  }

  /// Lua moved the cursor (CursorSetPos, the reticle's re-centring every
  /// frame). Held by mouse-look ([MouseLook], macOS), the pointer stays put
  /// and only the game's cursor moves. Otherwise, as the exe's SetCursorPos,
  /// the OS pointer is warped there while the game holds it, so it never
  /// pins at the window edge. Unfocused or
  /// with the F1 panel open, the drawn cursor jumps and follows the pointer
  /// from there. Either way the pointer's travel since the frame's read
  /// counts from the new place ([PointerTravel]). (The sim reports each
  /// move with its frame.)
  void _cursorSet(double x, double y) {
    _lookScale.set(x, y);
    if (_look.held) {
      // Mouse-look: the pointer stays held; the travel since the frame's
      // read counts from the new place.
      _look.cursor.set(x, y);
      return;
    }
    final id = _travel.set(x, y);
    if (!warpsPointer(windowFocused: _windowFocused, panelOpen: _aside) ||
        _size == Size.zero) {
      return;
    }
    final at = viewPoint(x, y, _screen(_size));
    _trace?.note({
      'warp': [x, y],
      'view': [at.dx, at.dy],
    });
    final warp = _cursorChannel.invokeMethod<List<Object?>>('warp', [
      at.dx,
      at.dy,
    ]);
    if (!Platform.isMacOS) {
      // The Windows and Linux runners can't say when the pointer jumped:
      // events count from the target from now on.
      _travel.warped(id, tx: at.dx, ty: at.dy);
      _warpEcho.warped(at.dx, at.dy);
      return;
    }
    // The macOS runner answers with when the pointer jumped and from where
    // ([uptime µs, x, y], the pointer events' clock); unattended, nothing.
    warp.then((r) {
      double? n(int i) =>
          r != null && r.length > i ? (r[i] as num?)?.toDouble() : null;
      _travel.warped(
        id,
        tx: at.dx,
        ty: at.dy,
        time: n(0)?.round(),
        fromX: n(1),
        fromY: n(2),
      );
      _trace?.note({'warped': r});
    });
  }

  /// Before each frame: the game reads the cursor as the pointer's latest
  /// event leaves it. Events handled while the last frame ran were placed
  /// before its re-centring reached the anchor, so the cursor is posted
  /// again from the current one.
  void _sampleCursor() {
    if (_look.held) {
      _travel.sample();
      if (_size == Size.zero) return;
      _look.read(_travelArea(), _pixelRatio);
      final c = _look.cursor;
      if (c.sample()) {
        _postCursor((c.x, c.y));
        _trace?.note({
          'look': [c.sumX, c.sumY],
        });
      }
      return;
    }
    if (!_travel.sample() || _outside || _size == Size.zero) return;
    final c = _travel.cursor(_travelArea(), _pixelRatio);
    if (c == null) return;
    _postCursor(c, map: true);
  }

  /// Posts the game's cursor [c] from any platform's pointer, with the
  /// player's mouse sensitivity while the game turns by the mouse's travel
  /// ([scalesLook]). [map] moves it into the hidden control under a screen's
  /// drawn one ([_toGame]). Returns the cursor as posted.
  (double, double) _postCursor((double, double) c, {bool map = false}) {
    final v = widget.session.view;
    final look =
        _look.held ||
        scalesLook(
          hidden: v.cursorHidden,
          recentred: v.cursorSets.isNotEmpty,
          platformPointer: _uiPointer,
        );
    final s = _lookScale.apply(c, widget.session.renderPrefs, look: look);
    final g = map ? _toGame(s) : s;
    widget.session.sim.post(HostCursorOp(g.$1, g.$2));
    return g;
  }

  /// The cursor [c] as the game receives it under the UI's screens
  /// ([UiPointerMaps]): a screen that draws a control away from its hidden
  /// agent moves the cursor into that agent. The player draws the cursor at
  /// [c].
  (double, double) _toGame((double, double) c) {
    final s = widget.session;
    if (UiPointerMaps.maps.isEmpty || _size == Size.zero) return c;
    final q = UiPointerMaps.map(
      s.view.shownUis,
      _screen(_size).size,
      Offset(c.$1, c.$2),
      standIns: _scriptScreens?.standIns,
    );
    final moved = q.dx != c.$1 || q.dy != c.$2;
    s.uiCursor = moved ? (x: c.$1, y: c.$2) : null;
    return moved ? (q.dx, q.dy) : c;
  }

  /// After a frame the game stepped, before its cursor moves are applied:
  /// mouse-look holds the pointer while the game hides its cursor and
  /// re-centres it ([holdsPointer]), at the place it set, and lets go
  /// otherwise.
  void _holdPointer() {
    final v = widget.session.view;
    final sets = v.cursorSets;
    final want = holdsPointer(
      hidden: v.cursorHidden,
      recentred: sets.isNotEmpty,
      focused: _windowFocused,
      panelOpen: _aside,
      reviewing: _reviewing,
    );
    if (want == _look.held || _size == Size.zero) return;
    if (!want) {
      _letGo();
      return;
    }
    final (x, y) = sets.last;
    final at = viewPoint(x, y, _screen(_size));
    if (_look.hold(at.dx, at.dy, x, y)) {
      _trace?.note({
        'hold': [x, y],
      });
    }
  }

  /// Gives the Wayland host the display and the window's surface, asked
  /// again at each change of the window's size. An X11 display and an
  /// unattended run answer null and keep the warps.
  void _askWaylandTarget() {
    final h = _waylandLook;
    if (h == null || widget.backdrop) return;
    _cursorChannel
        .invokeMethod<List<Object?>>('wayland')
        .then((r) {
          if (r case [final int display, final int surface]) {
            h.target(display, surface);
          }
        })
        .catchError((_) {});
  }

  /// Mouse-look lets go of the pointer where the game's cursor is (the
  /// cursor shows, the panel or the review opens, focus is lost, the view
  /// goes away, the game pauses or stops); the pointer's next event re-bases the travel, as a
  /// re-entry does.
  void _letGo() {
    if (!_look.held) return;
    final c = widget.session.view.cursor;
    final at = _size == Size.zero
        ? Offset(_look.holdX, _look.holdY)
        : viewPoint(c.x, c.y, _screen(_size));
    _look.letGo(at.dx, at.dy);
    _outside = true;
    _trace?.note({
      'letGo': [c.x, c.y],
    });
  }

  /// Shows the platform's pointer while a screen of the frame shown asks
  /// for it.
  void _pointerOfScreens(Session s) {
    final shown = UiPlatformPointer.shown(s.view.shownUis);
    if (shown == _uiPointer) return;
    _uiPointer = shown;
    _showOsCursor();
    // The player clicks where the platform's pointer shows: the game's
    // cursor goes there at the next frame's read.
    if (shown) _travel.free();
  }

  TravelArea _travelArea() {
    final r = _screen(_size);
    return (left: r.left, top: r.top, width: r.width, height: r.height);
  }

  /// The game's screen in the window (screenRect): the menus fill it, the
  /// episodes keep 16:9 inside it.
  Rect _screen(Size size) {
    final v = widget.session.view;
    return screenRect(
      size,
      _pixelRatio,
      aspect: v.aspect,
      force: v.forceAspect,
    );
  }

  double get _pixelRatio =>
      WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;

  /// The window in device pixels is the game's device: a change goes to the
  /// game (its prefs' window sizes; the menus' aspect follows them).
  void _windowSize(Size size) {
    if (size.isEmpty) return;
    final d = devicePixels(size, _pixelRatio);
    if (d == _device) return;
    _device = d;
    _askWaylandTarget();
    widget.session.sim.post(WindowOp(d.$1, d.$2));
  }

  (double, double)? _cursorAt(PointerEvent e) {
    final p = e.localPosition;
    // A trackpad gesture's events keep the gesture's start position.
    final placed =
        e is! PointerPanZoomStartEvent &&
        e is! PointerPanZoomUpdateEvent &&
        e is! PointerPanZoomEndEvent;
    if (placed) {
      _travel.event(p.dx, p.dy, e.timeStamp.inMicroseconds, back: _outside);
    }
    if (_look.held) {
      // The pointer stands where the hold put it; the cursor is the mouse's
      // movement up to this event (the runner sums it before the event
      // reaches the view).
      if (_size == Size.zero) return null;
      _look.read(_travelArea(), _pixelRatio, event: true);
      final l = _look.cursor;
      return _postCursor((l.x, l.y));
    }
    if (renderAreaPoint(p, _screen(_size)) == null) {
      _outside = true;
      return null;
    }
    final v = widget.session.view;
    final hidden = v.cursorHidden;
    if (_outside) {
      // Back in the render area: in mouse-look the game's cursor keeps its
      // place, as the exe's captured pointer never travels. Otherwise it
      // goes under the pointer.
      final g = v.cursor;
      final keep = keepsCursorOnReentry(
        hidden: hidden,
        recentred: v.cursorSets.isNotEmpty,
        platformPointer: _uiPointer,
      );
      _travel.reenter(keep ? (g.x, g.y) : null);
      _outside = false;
    } else if (cursorUnderPointer(
      hidden: hidden,
      platformPointer: _uiPointer,
      warps: warpsPointer(windowFocused: _windowFocused, panelOpen: _aside),
    )) {
      _travel.free();
    }
    final t = _travel.cursor(_travelArea(), _pixelRatio);
    if (t == null) return null;
    return _postCursor(t, map: true);
  }

  /// Whether a mod's screen took [e]. The game still follows the pointer's
  /// place. A press that a screen took reaches it neither down nor up.
  bool _modTook(PointerEvent e) {
    if (!ModPointer.took(e)) return false;
    _cursorAt(e);
    return true;
  }

  /// Whether [e] moves the mouse for the game: a move or a hover that is
  /// not the OS's answer to a warp of the player's ([WarpEcho]).
  bool _movesGame(PointerEvent e) =>
      (e is PointerMoveEvent || e is PointerHoverEvent) &&
      !_warpEcho.take(e.localPosition.dx, e.localPosition.dy);

  void _pointer(PointerEvent e) {
    // The developer page takes the pointer. The game's menu under it
    // receives none.
    if (_dev.open || _pause.shown) return;
    if (_free.on) return _free.pointer(e);
    if (_modTook(e)) return;
    if (widget.bindings case final b?) return _boundPointer(e, b);
    final sim = widget.session.sim;
    final at = _cursorAt(e);
    // Button state follows every event (held VKs too); events are posted
    // only inside the render area.
    final changes = e is PointerDownEvent || e is PointerUpEvent
        ? _buttons.update(e.buttons)
        : const <({int code, int type})>[];
    for (final c in changes) {
      sim.post(KeyOp(vkOfButton(c.code), c.type == 0));
    }
    if (at == null) return;
    final (x, y) = at;
    if (_movesGame(e)) sim.post(PostOp(0x310, 0, x: x, y: y));
    if (e is PointerScrollEvent) {
      final code = wheelCode(e.scrollDelta.dy);
      if (code != null) {
        // The agent is the pick under the cursor as the game stands when
        // the event reaches it.
        sim.post(PostOp(code, 1, x: x, y: y, pick: true));
      }
    }
    if (e is PointerPanZoomStartEvent || e is PointerPanZoomEndEvent) {
      _trackpad.reset();
    }
    if (e is PointerPanZoomUpdateEvent) {
      for (final code in _trackpad.update(e.localPanDelta.dy)) {
        sim.post(PostOp(code, 1, x: x, y: y, pick: true));
      }
    }
    for (final c in changes) {
      sim.post(PostOp(c.code, c.type, x: x, y: y, pick: true));
    }
  }

  /// [_pointer] with the buttons as the game's inputs that [b] binds to
  /// them. A bound key's VK goes at once, a mouse button's code inside the
  /// render area as the plain path posts it.
  void _boundPointer(PointerEvent e, InputBindings b) {
    final sim = widget.session.sim;
    _noteFight(b);
    final at = _cursorAt(e);
    final changes = e is PointerDownEvent || e is PointerUpEvent
        ? _buttons.updateButtons(e.buttons)
        : const <({UiInput input, bool down})>[];
    final posts = <({int vk, int code, bool mouse, bool down})>[];
    for (final c in changes) {
      // A release has the input of its press, also after the end of a fight.
      final game = c.down
          ? _buttonInputs[c.input] = b.gameInput(c.input)
          : _buttonInputs.containsKey(c.input)
          ? _buttonInputs.remove(c.input)
          : b.gameInput(c.input);
      if (game == null) continue;
      if (postedOf(game) case final p?) {
        posts.add((vk: p.vk, code: p.code, mouse: p.mouse, down: c.down));
        sim.post(KeyOp(p.vk, c.down));
        if (!p.mouse) sim.post(PostOp(p.code, c.down ? 0 : 1));
      }
    }
    if (at == null) return;
    final (x, y) = at;
    if (_movesGame(e)) sim.post(PostOp(0x310, 0, x: x, y: y));
    if (e is PointerScrollEvent) {
      final code = wheelCode(e.scrollDelta.dy);
      if (code != null) sim.post(PostOp(code, 1, x: x, y: y, pick: true));
    }
    if (e is PointerPanZoomStartEvent || e is PointerPanZoomEndEvent) {
      _trackpad.reset();
    }
    if (e is PointerPanZoomUpdateEvent) {
      for (final code in _trackpad.update(e.localPanDelta.dy)) {
        sim.post(PostOp(code, 1, x: x, y: y, pick: true));
      }
    }
    for (final p in posts) {
      if (p.mouse) {
        sim.post(PostOp(p.code, p.down ? 0 : 1, x: x, y: y, pick: true));
      }
    }
  }

  /// Tells [b] whether a free fight runs, whose keys are others.
  void _noteFight(InputBindings b) {
    var runs = false;
    for (final (_, ui) in widget.session.view.shownUis) {
      if (ui.isOpen(fightScreen)) runs = true;
    }
    b.fight.running = runs;
  }

  /// Posts [e] as the game's input that [b] binds to it, a key's VK or a
  /// mouse button's press at the game's cursor.
  KeyEventResult _boundKey(KeyEvent e, InputBindings b) {
    final id = e.logicalKey.keyId;
    _noteFight(b);
    final game = switch (e) {
      KeyDownEvent() => _keyInputs[id] = b.gameInput(UiInput.key(id)),
      KeyUpEvent() => _keyInputs.remove(id),
      _ => _keyInputs[id],
    };
    final p = game == null ? null : postedOf(game);
    _trace?.note({
      'key': e.logicalKey.keyLabel,
      'vk': p?.vk,
      'kind': e.runtimeType.toString(),
    });
    if (p == null) return KeyEventResult.ignored;
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    final down = e is KeyDownEvent;
    final c = widget.session.view.cursor;
    widget.session.sim
      ..post(KeyOp(p.vk, down))
      ..post(
        p.mouse
            ? PostOp(p.code, down ? 0 : 1, x: c.x, y: c.y, pick: true)
            : PostOp(p.code, down ? 0 : 1),
      );
    return KeyEventResult.handled;
  }
}
