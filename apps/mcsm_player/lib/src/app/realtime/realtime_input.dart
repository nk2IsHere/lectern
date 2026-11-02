// Input into the real-time mode: the debug keys, the window's size and
// screen, the cursor and its pointer warp, and pointer events.
part of 'realtime_mode.dart';

/// The runners' pointer warp (macOS MainFlutterWindow.swift, Linux
/// my_application.cc, Windows flutter_window.cpp), and on macOS the OS
/// cursor's hiding over the game area ([OsCursorHider]).
const _cursorChannel = MethodChannel('mcsm/cursor');

extension _PlayerInput on _PlayerAppState {
  /// F1 (panel), F5 (debug save), F6 (frame recorder) and F12 (dump)
  /// belong to the player (debug tools spec R10).
  bool _debugKey(KeyEvent e) {
    final k = debugKeyOf(e.logicalKey);
    if (k == null) return false;
    if (e is! KeyDownEvent) return true;
    switch (k) {
      case DebugKey.panel:
        _panelSet(() => _panel = !_panel);
        widget.debug.measureLag(_panel);
      case DebugKey.dump:
        _dump();
      case DebugKey.save:
        _saveHere();
      case DebugKey.recordFrames:
        _recordFrames();
      case DebugKey.review:
        _reviewing ? _closeReview() : _openReview();
    }
    return true;
  }

  /// Lua moved the cursor (CursorSetPos, the reticle's re-centring every
  /// frame): as the exe's SetCursorPos, the OS pointer is warped there while
  /// the game holds it, so it never pins at the window edge. Unfocused or
  /// with the F1 panel open, the drawn cursor jumps and follows the pointer
  /// from there. (The sim reports each move with its frame.)
  void _cursorSet(double x, double y) {
    if (warpsPointer(windowFocused: _windowFocused, panelOpen: _panel) &&
        _size != Size.zero) {
      final at = viewPoint(x, y, _screen(_size));
      _cursorChannel.invokeMethod('warp', [at.dx, at.dy]);
      _trace?.note({
        'warp': [x, y],
        'view': [at.dx, at.dy],
      });
      _point = (x, y);
      _offset = (0, 0);
      return;
    }
    final p = _point;
    if (p != null) _offset = (x - p.$1, y - p.$2);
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
    widget.session.sim.post(WindowOp(d.$1, d.$2));
  }

  (double, double)? _cursorAt(Offset p) {
    final q = renderAreaPoint(p, _screen(_size));
    if (q == null) {
      _outside = true;
      return null;
    }
    if (_outside) {
      // Back in the render area: no jump, no look input.
      final g = widget.session.view;
      _offset = reentryOffset(
        gameCursor: (g.cursor.x, g.cursor.y),
        entry: q,
        cursorHidden: g.cursorHidden,
      );
      _outside = false;
    }
    _point = q;
    _offset = cursorOffset(
      _offset,
      warping: warpsPointer(windowFocused: _windowFocused, panelOpen: _panel),
      cursorHidden: widget.session.view.cursorHidden,
    );
    final x = (q.$1 + _offset.$1).clamp(0.0, 1.0);
    final y = (q.$2 + _offset.$2).clamp(0.0, 1.0);
    widget.session.sim.post(HostCursorOp(x, y));
    return (x, y);
  }

  void _pointer(PointerEvent e) {
    final sim = widget.session.sim;
    final at = _cursorAt(e.localPosition);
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
    if (e is PointerMoveEvent || e is PointerHoverEvent) {
      sim.post(PostOp(0x310, 0, x: x, y: y));
    }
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
}
