part of 'realtime_mode.dart';

// The developer's free camera in play. While it flies, the keys, the mouse and
// the pad move it and the game receives none of them.
class _FreeLook {
  _FreeLook(this._app);
  final _PlayerAppState _app;
  final _cam = FreeCam();
  final _held = <LogicalKeyboardKey>{};
  final _clock = Stopwatch();
  bool on = false;

  /// The mouse's place at its last event with a button down.
  Offset? _drag;

  /// The scene that the camera flies in. A new one starts at the game's
  /// camera.
  String? _scene;

  /// What a mod asks of the drawn camera, which holds again afterwards.
  CameraShift? _mods;

  /// The help over the game, gone after a while so that it is in no
  /// screenshot.
  String? note;
  Timer? _noteEnd;

  static const _help =
      'Free camera: W A S D to move, E up, Q down, Shift faster, the wheel '
      'sets the speed. Hold a mouse button to turn. F2 or Esc ends it.';

  static final _keys = {
    LogicalKeyboardKey.keyW,
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyS,
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.keyQ,
    LogicalKeyboardKey.keyE,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  };

  void toggle() => on ? end() : _start();

  void _start() {
    final camera = _app._camera;
    if (camera == null) return;
    _cam.startAt(camera);
    _scene = _app.widget.session.view.bottomScene;
    on = true;
    _clock
      ..reset()
      ..start();
    _releaseKeys();
    _app
      .._letGo()
      .._showOsCursor();
    _say(_help);
    _send();
  }

  /// Lets go of the keys that the game holds down, whose way up it will not
  /// receive.
  void _releaseKeys() {
    for (final game in _app._keyInputs.values) {
      if (game == null) continue;
      if (postedOf(game) case final p?) {
        _app.widget.session.sim.post(KeyOp(p.vk, false));
      }
    }
    _app._keyInputs.clear();
  }

  /// Stands still, as a page over the game takes the way up of the keys.
  void rest() {
    _held.clear();
    _drag = null;
  }

  /// The place and the direction of the flight for a report, null while the
  /// game has the camera.
  String? get report {
    if (!on) return null;
    final p = _cam.pose;
    return 'free camera in $_scene: position '
        '${[for (var i = 0; i < 3; i++) p[i].toStringAsFixed(3)].join(' ')}, '
        'rotation ${[for (var i = 3; i < 7; i++) p[i].toStringAsFixed(5)].join(' ')}';
  }

  /// The place for `--free-camera`, null while the game has the camera.
  String? get place => !on
      ? null
      : [for (final v in _cam.pose.take(7)) v.toStringAsFixed(5)].join(',');

  void end() {
    if (!on) return;
    on = false;
    rest();
    _clock.stop();
    _say(null);
    _app
      .._outside = true
      .._showOsCursor();
    _app.widget.session.renderer?.setCameraShift(_mods);
  }

  void _say(String? text) {
    _noteEnd?.cancel();
    _app._panelSet(() => note = text);
    if (text == null) return;
    _noteEnd = Timer(const Duration(seconds: 6), () {
      if (_app.mounted) _say(null);
    });
  }

  /// Moves the drawn camera as a mod asks, or once the free camera ends.
  void mods(CameraShift? shift) {
    _mods = shift;
    if (!on) _app.widget.session.renderer?.setCameraShift(shift);
  }

  void _send() => _app.widget.session.renderer?.setCameraShift(
    CameraShift(free: _cam.pose),
  );

  /// Takes the key [e], also from a panel beside the game. Escape ends the
  /// flight.
  void key(KeyEvent e) {
    final k = e.logicalKey;
    if (e is KeyDownEvent && k == LogicalKeyboardKey.escape) return end();
    if (!_keys.contains(k)) return;
    e is KeyUpEvent ? _held.remove(k) : _held.add(k);
  }

  void pointer(PointerEvent e) {
    switch (e) {
      case PointerDownEvent():
        _drag = e.localPosition;
      case PointerMoveEvent():
        if (_drag case final from?) {
          final by = e.localPosition - from;
          _cam.drag(by.dx, by.dy);
          _drag = e.localPosition;
        }
      case PointerUpEvent() || PointerCancelEvent():
        _drag = null;
      case PointerScrollEvent(:final scrollDelta):
        if (scrollDelta.dy != 0) {
          _cam.wheel(scrollDelta.dy < 0 ? 1 : -1);
          _say(
            'Speed ${_cam.speed.toStringAsFixed(1)} blocks per second\n$_help',
          );
        }
    }
  }

  /// Moves the camera for a frame with the keys held and the pad [r].
  void step(PadReading? r) {
    final s = _app.widget.session;
    final dt = math.min(_clock.elapsedMicroseconds / 1e6, 0.1);
    _clock.reset();
    if (s.view.bottomScene != _scene) {
      _scene = s.view.bottomScene;
      final view = s.view.shownCamera;
      final c = view == null ? null : worldCamera(s.view, view);
      if (c != null) _cam.startAt(c);
    }
    double axis(LogicalKeyboardKey plus, LogicalKeyboardKey minus) =>
        (_held.contains(plus) ? 1.0 : 0.0) - (_held.contains(minus) ? 1 : 0);
    double dead(double v) => v.abs() < 0.15 ? 0 : v;
    final (lx, ly) = r?.leftStick ?? (0.0, 0.0);
    final (rx, ry) = r?.rightStick ?? (0.0, 0.0);
    _cam
      ..stick(dead(rx), dead(ry), dt)
      ..move(
        (
          right:
              axis(LogicalKeyboardKey.keyD, LogicalKeyboardKey.keyA) + dead(lx),
          up:
              axis(LogicalKeyboardKey.keyE, LogicalKeyboardKey.keyQ) +
              (r?.rightTrigger ?? 0) -
              (r?.leftTrigger ?? 0),
          forward:
              axis(LogicalKeyboardKey.keyW, LogicalKeyboardKey.keyS) + dead(ly),
        ),
        dt,
        fast:
            _held.contains(LogicalKeyboardKey.shiftLeft) ||
                _held.contains(LogicalKeyboardKey.shiftRight)
            ? 4
            : 1,
      );
    _send();
  }
}
