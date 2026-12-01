part of 'game_menu.dart';

// The pointer's presses of an unattended run of the menu (`--menu-press`).
// The run's own mouse and trackpad send their events through the binding,
// the way the window sends the platform's events. The mouse's events name
// their kind: an event's default kind is touch, which turns the focus
// manager to touch and hides every hover look.

/// The press pointer's place in logical pixels, null before its first move.
Offset? _pointerAt;

/// The ids of the press pointer's device and of its last touch of the
/// surface; far from the platform's own.
const _pointerDevice = 9000;
var _pointerContact = 9000;

extension _PointerPresses on GameMenuState {
  /// Runs [press] when it is a pointer's: `move:<x>:<y>` moves the mouse
  /// there in reference pixels of the menu's view, in a few steps as a hand
  /// moves it; `click` presses and releases its button where it is;
  /// `wheel:<dy>` and `wheel:<dx>:<dy>` turn its wheel a notch of that many
  /// logical pixels; `pan:<dx>:<dy>` moves two fingers that far on a
  /// trackpad. The numbers are split at colons: the list of presses is
  /// split at commas. Returns whether it was one.
  Future<bool> _pointerPress(String press) async {
    final colon = press.indexOf(':');
    final name = colon < 0 ? press : press.substring(0, colon);
    if (!const {'move', 'click', 'wheel', 'pan'}.contains(name)) return false;
    final args = colon < 0
        ? const <double>[]
        : [
            for (final a in press.substring(colon + 1).split(':'))
              double.parse(a),
          ];
    final binding = GestureBinding.instance;
    final viewId = View.of(context).viewId;
    final at = _pointerAt ?? Offset.zero;
    if (_pointerAt == null) {
      binding.handlePointerEvent(
        PointerAddedEvent(
          viewId: viewId,
          kind: PointerDeviceKind.mouse,
          device: _pointerDevice,
        ),
      );
    }
    switch (name) {
      case 'move':
        final box = context.findRenderObject()! as RenderBox;
        final px = math.min(
          box.size.width / uiReferenceWidth,
          box.size.height / uiReferenceHeight,
        );
        final to = box.localToGlobal(Offset(args[0], args[1]) * px);
        const steps = 8;
        var from = at;
        for (var i = 1; i <= steps; i++) {
          final p = Offset.lerp(at, to, i / steps)!;
          binding.handlePointerEvent(
            PointerHoverEvent(
              viewId: viewId,
              kind: PointerDeviceKind.mouse,
              device: _pointerDevice,
              position: p,
              delta: p - from,
            ),
          );
          from = p;
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
        _pointerAt = to;
      case 'click':
        final contact = ++_pointerContact;
        binding.handlePointerEvent(
          PointerDownEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _pointerDevice,
            pointer: contact,
            position: at,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        binding.handlePointerEvent(
          PointerUpEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _pointerDevice,
            pointer: contact,
            position: at,
          ),
        );
        _pointerAt = at;
      case 'wheel':
        binding.handlePointerEvent(
          PointerScrollEvent(
            viewId: viewId,
            kind: PointerDeviceKind.mouse,
            device: _pointerDevice,
            position: at,
            scrollDelta: args.length == 1
                ? Offset(0, args[0])
                : Offset(args[0], args[1]),
          ),
        );
        _pointerAt = at;
      case 'pan':
        final contact = ++_pointerContact;
        final pan = Offset(args[0], args[1]);
        binding.handlePointerEvent(
          PointerPanZoomStartEvent(
            viewId: viewId,
            device: _pointerDevice,
            pointer: contact,
            position: at,
          ),
        );
        const steps = 12;
        for (var i = 1; i <= steps; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
          binding.handlePointerEvent(
            PointerPanZoomUpdateEvent(
              viewId: viewId,
              device: _pointerDevice,
              pointer: contact,
              position: at,
              pan: pan * (i / steps),
              panDelta: pan / steps.toDouble(),
            ),
          );
        }
        binding.handlePointerEvent(
          PointerPanZoomEndEvent(
            viewId: viewId,
            device: _pointerDevice,
            pointer: contact,
            position: at,
          ),
        );
        _pointerAt = at;
    }
    return true;
  }
}
