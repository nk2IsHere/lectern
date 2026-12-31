// The way from a widget of a mod's screen back to the screen that holds it.
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import 'mod_pan_zoom.dart';
import 'mod_pointer.dart';
import 'mod_screens.dart';

/// The screen that the widgets below belong to.
class ModScope extends InheritedWidget {
  const ModScope({
    super.key,
    required this.screens,
    required this.screen,
    required this.keys,
    required this.stop,
    required super.child,
  });

  final ModScreens screens;
  final ModScreen screen;

  /// Whether the screen takes the keys and a pad. Any other screen takes the
  /// pointer alone.
  final bool keys;

  /// Stops the screen with a reason. It draws nothing from the same frame
  /// on.
  final void Function(String reason) stop;

  static ModScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModScope>();

  static ModScope of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(ModScope old) =>
      old.keys != keys || old.screen != screen;
}

/// Puts the reason of a widget's failure into its mod's errors. Flutter and
/// rfw put an error widget in the place of a widget that failed to build.
abstract final class ModScreenErrors {
  static bool _installed = false;

  /// Replaces the error widget of this isolate. In a mod's screen it draws
  /// nothing and stops the screen. Elsewhere it is the one from before.
  static void install() {
    if (_installed) return;
    _installed = true;
    final before = ErrorWidget.builder;
    ErrorWidget.builder = (details) => _ModError(details, before);
  }
}

class _ModError extends StatelessWidget {
  const _ModError(this.details, this.before);

  final FlutterErrorDetails details;
  final ErrorWidgetBuilder before;

  @override
  Widget build(BuildContext context) {
    // Not a dependency: the widget may stand in for one that fails while the
    // tree is torn down.
    final scope = context.getInheritedWidgetOfExactType<ModScope>();
    if (scope == null) return before(details);
    scope.stop(details.exceptionAsString());
    return const _Nothing();
  }
}

/// A widget without a render object. Some mistakes throw for each render object
/// that comes to their place, such as a `Positioned` outside of a `Stack`. A
/// render object here would throw again and Flutter would never end.
class _Nothing extends Widget {
  const _Nothing();

  @override
  Element createElement() => _NothingElement(this);
}

class _NothingElement extends Element {
  _NothingElement(super.widget);

  @override
  bool get debugDoingBuild => false;
}

/// A focusable control of a mod's screen over [UiControl]. [look] gets
/// whether the control is selected, or under the pointer on a screen without
/// keys, and whether it is held down. Taking the focus by the keys or a pad
/// brings it into view.
class ModControl extends StatelessWidget {
  const ModControl({
    super.key,
    required this.look,
    this.onPress,
    this.onStep,
    this.onSelect,
    this.enabled = true,
    this.autofocus = false,
  });

  final Widget Function(BuildContext context, bool lit, bool pressed) look;
  final VoidCallback? onPress, onSelect;
  final void Function(int step)? onStep;
  final bool enabled, autofocus;

  @override
  Widget build(BuildContext context) {
    final keys = ModScope.of(context).keys;
    return ModPointerArea.control(
      child: UiControl(
        hoverFocus: keys,
        // Over the game the game draws its own cursor.
        mouseCursor: keys ? SystemMouseCursors.basic : MouseCursor.defer,
        autofocus: keys && autofocus,
        enabled: enabled,
        onPressed: onPress,
        onAdjust: onStep,
        onSelected: () {
          if (!UiControl.focusedByPointer) ModPanZoom.reveal(context);
          onSelect?.call();
        },
        stateBuilder: (context, selected, pressed) =>
            look(context, selected || (!keys && UiHover.of(context)), pressed),
      ),
    );
  }
}
