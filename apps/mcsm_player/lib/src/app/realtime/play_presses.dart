part of 'realtime_mode.dart';

// The steps of MCSM_PLAY_PRESS ([PlayPressScript]): a mouse of the run's own
// sends its events through the binding to the game area, as the window sends
// the platform's, and keys go to the game area's key handler.

/// The press mouse's device id, far from the platform's own.
const _playPointer = 9100;

/// The contact of the press mouse's held button, null while it is up.
int? _playHeld;

extension _PlayPresses on _PlayerAppState {
  /// Presses [step] a few milliseconds after the frame, as a real mouse's
  /// events come between frames. Pressed before the frame's cursor moves and
  /// the runner's answer to their warp, a move's travel would be undone by
  /// the warp.
  // alloc-cold: a few steps of an unattended check.
  void _playPressLater(PlayPress step) =>
      Timer(const Duration(milliseconds: 4), () => _playPress(step));

  /// Presses [step] in a focused window. The game takes the input and the
  /// player sends its cursor warps, which the runner of an unattended window
  /// drops. The OS may report the unattended window as inactive between two
  /// steps.
  // alloc-cold: a few steps of an unattended check.
  void _playPress(PlayPress step) {
    if (_focus.lifecycle(AppLifecycleState.resumed)) _focusChanged();
    _keyWindow(true);
    widget.log?.call('play press: ${_playStepText(step)}');
    if (step case PlayDevice(:final pad)) {
      UiActiveInput.use(pad: pad);
      return;
    }
    if (step case PlayPadPress(
      :final input,
      :final seconds,
      :final x,
      :final y,
    )) {
      PlayPad.shared?.press(input, seconds, x: x, y: y);
      return;
    }
    final box = _sceneKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || _size == Size.zero) return;
    final binding = GestureBinding.instance;
    final viewId = View.of(context).viewId;
    switch (step) {
      case PlayMove(:final x, :final y):
        final r = _screen(_size);
        final to = box.localToGlobal(
          r.topLeft +
              Offset(
                x / uiReferenceWidth * r.width,
                y / uiReferenceHeight * r.height,
              ),
        );
        final from = _playAt;
        if (from == null) {
          binding.handlePointerEvent(
            PointerAddedEvent(
              viewId: viewId,
              kind: PointerDeviceKind.mouse,
              device: _playPointer,
              position: to,
            ),
          );
        }
        // A few events on the way, as a hand moves the mouse. A held button
        // drags.
        const steps = 4;
        var last = from ?? to;
        final t = Duration(microseconds: _clock.elapsedMicroseconds);
        final held = _playHeld;
        for (var i = 1; i <= steps; i++) {
          final p = Offset.lerp(from ?? to, to, i / steps)!;
          binding.handlePointerEvent(
            held != null
                ? PointerMoveEvent(
                    viewId: viewId,
                    kind: PointerDeviceKind.mouse,
                    device: _playPointer,
                    pointer: held,
                    buttons: kPrimaryMouseButton,
                    position: p,
                    delta: p - last,
                    timeStamp: t,
                  )
                : PointerHoverEvent(
                    viewId: viewId,
                    kind: PointerDeviceKind.mouse,
                    device: _playPointer,
                    position: p,
                    delta: p - last,
                    timeStamp: t,
                  ),
          );
          last = p;
        }
        _playAt = to;
      case PlayHold():
        final at = _playAt;
        if (at == null || _playHeld != null) return;
        final contact = _playHeld = ++_playContact;
        binding.handlePointerEvent(
          PointerDownEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _playPointer,
            pointer: contact,
            buttons: kPrimaryMouseButton,
            position: at,
          ),
        );
      case PlayRelease():
        final at = _playAt, contact = _playHeld;
        if (at == null || contact == null) return;
        _playHeld = null;
        binding.handlePointerEvent(
          PointerUpEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _playPointer,
            pointer: contact,
            position: at,
          ),
        );
      case PlayClick():
        final at = _playAt;
        if (at == null) return;
        final contact = ++_playContact;
        binding.handlePointerEvent(
          PointerDownEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _playPointer,
            pointer: contact,
            position: at,
          ),
        );
        // The release a game frame later, as a click of a hand.
        Future<void>.delayed(const Duration(milliseconds: 80), () {
          if (!mounted) return;
          binding.handlePointerEvent(
            PointerUpEvent(
              viewId: viewId,
              kind: PointerDeviceKind.mouse,
              device: _playPointer,
              pointer: contact,
              position: at,
            ),
          );
        });
      case PlayDevice() || PlayPadPress():
        break;
      case PlayKey(:final name):
        final (physical, logical) = switch (name) {
          'escape' => (PhysicalKeyboardKey.escape, LogicalKeyboardKey.escape),
          'enter' => (PhysicalKeyboardKey.enter, LogicalKeyboardKey.enter),
          'up' => (PhysicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowUp),
          'down' => (
            PhysicalKeyboardKey.arrowDown,
            LogicalKeyboardKey.arrowDown,
          ),
          'left' => (
            PhysicalKeyboardKey.arrowLeft,
            LogicalKeyboardKey.arrowLeft,
          ),
          _ => (PhysicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowRight),
        };
        final t = Duration(microseconds: _clock.elapsedMicroseconds);
        // The pause menu and the developer page take keys through the
        // focus, as a real key reaches them.
        if (_pause.shown || _dev.open) {
          for (final e in <KeyEvent>[
            KeyDownEvent(
              physicalKey: physical,
              logicalKey: logical,
              timeStamp: t,
            ),
            KeyUpEvent(
              physicalKey: physical,
              logicalKey: logical,
              timeStamp: t,
            ),
          ]) {
            HardwareKeyboard.instance.handleKeyEvent(e);
            // The focused node and then its ancestors, as the focus manager
            // hands a key on until one handles it.
            final focused = primaryFocus;
            for (final n in [?focused, ...?focused?.ancestors]) {
              final r = n.onKeyEvent?.call(n, e);
              if (r == KeyEventResult.handled ||
                  r == KeyEventResult.skipRemainingHandlers) {
                break;
              }
            }
          }
          return;
        }
        _key(
          _gameFocus,
          KeyDownEvent(
            physicalKey: physical,
            logicalKey: logical,
            timeStamp: t,
          ),
        );
        Future<void>.delayed(const Duration(milliseconds: 80), () {
          if (!mounted) return;
          _key(
            _gameFocus,
            KeyUpEvent(
              physicalKey: physical,
              logicalKey: logical,
              timeStamp: t + const Duration(milliseconds: 80),
            ),
          );
        });
    }
  }
}

String _playStepText(PlayPress step) => switch (step) {
  PlayMove(:final x, :final y) => 'move $x $y',
  PlayClick() => 'click',
  PlayHold() => 'hold',
  PlayRelease() => 'release',
  PlayKey(:final name) => 'key $name',
  PlayDevice(:final pad) => pad ? 'device pad' : 'device keys',
  PlayPadPress(:final input, :final seconds) => 'pad $input $seconds',
};
