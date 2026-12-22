// Focus and input for the kit's controls. The keyboard works through
// Flutter's shortcuts, the mouse by hover and click and a pad through
// [UiPadNavigator]. A control is selected when it has the focus, as S2's
// cursor selects the button under it.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ui_sounds.dart';
import 'ui_theme.dart';

/// A step left (-1) or right (+1) on a toggle or a slider.
class UiAdjustIntent extends Intent {
  const UiAdjustIntent(this.step);
  final int step;
}

/// Back to the previous screen, by Escape, a pad's B or the legend's back.
class UiBackIntent extends Intent {
  const UiBackIntent();
}

/// The focused row's second action [index], such as the deletion of a
/// save. With [deletes] the index counts only the row's actions that
/// delete, by Delete and Shift with Delete, or only the others, by F and G.
/// A pad's Y and X count all of them.
class UiRowActionIntent extends Intent {
  const UiRowActionIntent(this.index, {this.deletes});
  final int index;
  final bool? deletes;
}

/// The previous (-1) or next (+1) tab, by Q and E, Page Up and Page Down or
/// a pad's shoulder buttons.
class UiTabIntent extends Intent {
  const UiTabIntent(this.step);
  final int step;
}

/// The keys of the kit's screens. The arrows and W, A, S, D move, Enter and
/// Space press, Escape and Backspace go back, Q and E switch tabs.
const uiShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
    TraversalDirection.up,
  ),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
    TraversalDirection.down,
  ),
  SingleActivator(LogicalKeyboardKey.keyW): DirectionalFocusIntent(
    TraversalDirection.up,
  ),
  SingleActivator(LogicalKeyboardKey.keyS): DirectionalFocusIntent(
    TraversalDirection.down,
  ),
  SingleActivator(LogicalKeyboardKey.arrowLeft): UiAdjustIntent(-1),
  SingleActivator(LogicalKeyboardKey.arrowRight): UiAdjustIntent(1),
  SingleActivator(LogicalKeyboardKey.keyA): UiAdjustIntent(-1),
  SingleActivator(LogicalKeyboardKey.keyD): UiAdjustIntent(1),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.escape): UiBackIntent(),
  SingleActivator(LogicalKeyboardKey.backspace): UiBackIntent(),
  SingleActivator(LogicalKeyboardKey.keyQ): UiTabIntent(-1),
  SingleActivator(LogicalKeyboardKey.keyE): UiTabIntent(1),
  SingleActivator(LogicalKeyboardKey.pageUp): UiTabIntent(-1),
  SingleActivator(LogicalKeyboardKey.pageDown): UiTabIntent(1),
  SingleActivator(LogicalKeyboardKey.delete): UiRowActionIntent(
    0,
    deletes: true,
  ),
  SingleActivator(LogicalKeyboardKey.delete, shift: true): UiRowActionIntent(
    1,
    deletes: true,
  ),
  SingleActivator(LogicalKeyboardKey.keyF): UiRowActionIntent(
    0,
    deletes: false,
  ),
  SingleActivator(LogicalKeyboardKey.keyG): UiRowActionIntent(
    1,
    deletes: false,
  ),
};

/// A screen's input root with the kit's shortcuts. [onBack] runs on
/// [UiBackIntent]. Left and right move the focus where the focused control
/// does not take them.
class UiInputScope extends StatelessWidget {
  const UiInputScope({super.key, required this.child, this.onBack});

  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: uiShortcuts,
    child: Actions(
      actions: {
        UiBackIntent: CallbackAction<UiBackIntent>(
          onInvoke: (_) {
            if (onBack == null) return null;
            UiTheme.of(context).sounds.play(UiSound.back);
            onBack!();
            return null;
          },
        ),
        UiAdjustIntent: CallbackAction<UiAdjustIntent>(
          onInvoke: (i) {
            primaryFocus?.focusInDirection(
              i.step < 0 ? TraversalDirection.left : TraversalDirection.right,
            );
            return null;
          },
        ),
      },
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: child,
      ),
    ),
  );
}

/// The buttons of a pad that the screens read, as the player gives them.
class UiPadButtons {
  const UiPadButtons({
    this.up = false,
    this.down = false,
    this.left = false,
    this.right = false,
    this.accept = false,
    this.back = false,
    this.tabLeft = false,
    this.tabRight = false,
    this.raw = 0,
  });

  final bool up, down, left, right, accept, back;

  /// Every button pressed, bit n for the button whose pad code is n.
  final int raw;

  /// The shoulder buttons, which switch tabs.
  final bool tabLeft, tabRight;
}

/// Turns a pad's buttons into the screens' intents on the focused control.
/// A direction moves or adjusts, accept presses and back goes back. A held
/// direction repeats after [repeatDelay], then each [repeatEvery].
class UiPadNavigator {
  UiPadNavigator({
    this.repeatDelay = const Duration(milliseconds: 400),
    this.repeatEvery = const Duration(milliseconds: 120),
  });

  final Duration repeatDelay, repeatEvery;

  /// The pad codes of X and Y in [UiPadButtons.raw].
  static const padX = 2, padY = 3;
  UiPadButtons _last = const UiPadButtons();

  /// Takes the code of each button newly pressed in place of the screens'
  /// intents while it is set, such as a remapping row that waits for its
  /// new button.
  static void Function(int code)? capture;
  Duration _held = Duration.zero;
  Duration _next = Duration.zero;

  /// Takes the buttons of a frame that is [dt] after the last.
  void update(UiPadButtons b, Duration dt) {
    if (capture case final c?) {
      final pressed = b.raw & ~_last.raw;
      _last = b;
      if (pressed != 0) c(pressed.bitLength - 1);
      return;
    }
    final dir = b.up
        ? 0
        : b.down
        ? 1
        : b.left
        ? 2
        : b.right
        ? 3
        : -1;
    final lastDir = _last.up
        ? 0
        : _last.down
        ? 1
        : _last.left
        ? 2
        : _last.right
        ? 3
        : -1;
    var fire = false;
    if (dir != lastDir) {
      _held = Duration.zero;
      _next = repeatDelay;
      fire = dir >= 0;
    } else if (dir >= 0) {
      _held += dt;
      if (_held >= _next) {
        _next += repeatEvery;
        fire = true;
      }
    }
    if (fire) _direction(dir);
    if (b.accept && !_last.accept) _invoke(const ActivateIntent());
    if (b.back && !_last.back) _invoke(const UiBackIntent());
    if (b.tabLeft && !_last.tabLeft) _invoke(const UiTabIntent(-1));
    if (b.tabRight && !_last.tabRight) _invoke(const UiTabIntent(1));
    final pressed = b.raw & ~_last.raw;
    if (pressed & 1 << padY != 0) _invoke(const UiRowActionIntent(0));
    if (pressed & 1 << padX != 0) _invoke(const UiRowActionIntent(1));
    _last = b;
  }

  void _direction(int dir) => switch (dir) {
    0 => _invoke(const DirectionalFocusIntent(TraversalDirection.up)),
    1 => _invoke(const DirectionalFocusIntent(TraversalDirection.down)),
    2 => _invoke(const UiAdjustIntent(-1)),
    _ => _invoke(const UiAdjustIntent(1)),
  };

  void _invoke(Intent intent) {
    final ctx = primaryFocus?.context;
    if (ctx == null) return;
    // A screen's own action for a direction comes first, as for the keys.
    if (intent is DirectionalFocusIntent &&
        Actions.maybeFind<DirectionalFocusIntent>(ctx) == null) {
      primaryFocus!.focusInDirection(intent.direction);
      return;
    }
    Actions.maybeInvoke(ctx, intent);
  }
}

/// A focusable control. The builder gets whether it has the focus, and
/// [stateBuilder] in its place also whether it is held down by the mouse or
/// was pressed by a key a moment ago. The mouse over it takes the focus, a
/// click or [ActivateIntent] calls [onPressed] and [UiAdjustIntent] calls
/// [onAdjust]. Moving the focus here
/// plays the select sound. A control that is not [enabled] takes no focus,
/// neither by the keys nor by the mouse. A click on it plays the locked
/// sound.
class UiControl extends StatefulWidget {
  const UiControl({
    super.key,
    this.builder,
    this.stateBuilder,
    this.onPressed,
    this.onAdjust,
    this.autofocus = false,
    this.enabled = true,
    this.pressSound = UiSound.press,
    this.onSelected,
    this.focusNode,
    this.hoverFocus = true,
    this.mouseCursor = SystemMouseCursors.basic,
  });

  /// The platform's pointer over the control.
  final MouseCursor mouseCursor;

  /// The mouse over the control gives it the focus. Without it the mouse
  /// only highlights the control and a click selects it.
  final bool hoverFocus;

  /// The control's node, for a screen that moves the focus itself. The
  /// control makes its own when null.
  final FocusNode? focusNode;

  final Widget Function(BuildContext context, bool selected)? builder;
  final Widget Function(BuildContext context, bool selected, bool pressed)?
  stateBuilder;
  final VoidCallback? onPressed;

  /// Called when the control takes the focus.
  final VoidCallback? onSelected;
  final void Function(int step)? onAdjust;
  final bool autofocus, enabled;
  final UiSound pressSound;

  /// True while [onSelected] runs for a focus that the pointer moved. A
  /// list scrolls a control into view only for the keys and a pad.
  static bool focusedByPointer = false;
  static bool _byPointer = false;

  @override
  State<UiControl> createState() => _UiControlState();
}

class _UiControlState extends State<UiControl> {
  late final _own = widget.focusNode == null ? FocusNode() : null;
  FocusNode get _node => widget.focusNode ?? _own!;
  bool _selected = false;
  bool _down = false;

  /// The mouse is over a control that takes no focus by hover.
  bool _hover = false;
  Timer? _flash;

  @override
  void initState() {
    super.initState();
    _node
      ..canRequestFocus = widget.enabled
      ..skipTraversal = !widget.enabled;
  }

  @override
  void didUpdateWidget(UiControl old) {
    super.didUpdateWidget(old);
    _node
      ..canRequestFocus = widget.enabled
      ..skipTraversal = !widget.enabled;
  }

  @override
  void dispose() {
    _flash?.cancel();
    _own?.dispose();
    super.dispose();
  }

  void _setDown(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  /// Shows the pressed look for a moment after a key's press.
  void _flashDown() {
    _setDown(true);
    _flash?.cancel();
    _flash = Timer(const Duration(milliseconds: 110), () => _setDown(false));
  }

  void _press() {
    UiTheme.of(
      context,
    ).sounds.play(widget.enabled ? widget.pressSound : UiSound.locked);
    if (widget.enabled) widget.onPressed?.call();
  }

  /// Gives the control the focus when the pointer moves over it. A list
  /// that scrolls under a still pointer moves no focus. A hover without
  /// travel gives no focus either.
  void _pointerMoved(PointerHoverEvent e) {
    if (!widget.hoverFocus || !widget.enabled || _node.hasFocus) return;
    if (e.delta == Offset.zero) return;
    UiControl._byPointer = true;
    _node.requestFocus();
    // The focus changes in the next focus update, after this event.
    scheduleMicrotask(() => UiControl._byPointer = false);
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    focusNode: _node,
    autofocus: widget.autofocus && widget.enabled,
    mouseCursor: widget.mouseCursor,
    onShowHoverHighlight: (h) {
      if (!widget.hoverFocus && h != _hover) setState(() => _hover = h);
    },
    onFocusChange: (f) {
      if (f && !_selected) {
        UiTheme.of(context).sounds.play(UiSound.select);
        UiControl.focusedByPointer = UiControl._byPointer;
        widget.onSelected?.call();
        UiControl.focusedByPointer = false;
      }
      setState(() => _selected = f);
    },
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          if (widget.enabled) _flashDown();
          _press();
          return null;
        },
      ),
      if (widget.onAdjust case final adjust?)
        UiAdjustIntent: CallbackAction<UiAdjustIntent>(
          onInvoke: (i) {
            adjust(i.step);
            return null;
          },
        ),
    },
    // The pointer's own down shows the press at once, where a tap's down in
    // a scrolling list comes only with its up.
    child: Listener(
      onPointerHover: _pointerMoved,
      onPointerDown: (_) => _setDown(widget.enabled),
      onPointerUp: (_) => _setDown(false),
      onPointerCancel: (_) => _setDown(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _press,
        // The builders get a context under the hover, which UiHover.of
        // reads.
        child: UiHover(
          hover: _hover,
          child: Builder(
            builder: (context) =>
                widget.stateBuilder?.call(context, _selected, _down) ??
                widget.builder!(context, _selected),
          ),
        ),
      ),
    ),
  );
}

/// Tells a control's look that the mouse is over it while the control takes
/// no focus by hover.
class UiHover extends InheritedWidget {
  const UiHover({super.key, required this.hover, required super.child});

  final bool hover;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiHover>()?.hover ?? false;

  @override
  bool updateShouldNotify(UiHover old) => old.hover != hover;
}
