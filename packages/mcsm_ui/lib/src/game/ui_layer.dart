// The game's UI screens over the 3D view, drawn from the UI model that the
// game's UI mod fills (the Flutter UI design in docs/superpowers/specs).
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../theme/ui_theme.dart';
import 'notification_screen.dart';

/// Makes the widget of one open screen, placed in a [UiView] with [UiAt].
typedef UiScreenBuilder = Widget Function(UiScreenContext c);

/// The input of a screen's widget with its screen of the UI model and the
/// way back for input.
final class UiScreenContext {
  const UiScreenContext(this.screen, this.post);

  final UiScreen screen;

  /// Sends an input of the screen to the game ([UiEvent]).
  final void Function(UiEvent e) post;

  /// The value of [key] of [item], or null.
  Object? value(String item, String key) => screen.items[item]?.values[key];

  double number(String item, String key, [double fallback = 0]) =>
      switch (value(item, key)) {
        final double d => d,
        _ => fallback,
      };

  bool flag(String item, String key) => value(item, key) == true;

  String text(String item, String key) => switch (value(item, key)) {
    final String s => s,
    _ => '',
  };
}

/// The screens by the names the UI mod opens them with.
final Map<String, UiScreenBuilder> uiScreens = {
  'notification': notificationScreen,
};

/// The game's UI over the 3D view with each open screen of [ui] that has a
/// builder, in a [UiView] of the game's screen ([screenOf] of the layer's
/// size, the same rectangle the 3D view fills) with the theme [kit].
/// Rebuilds when a frame changed the model or the kit changed.
class UiLayer extends StatefulWidget {
  const UiLayer({
    super.key,
    required this.ui,
    required this.kit,
    required this.screenOf,
    required this.post,
  });

  final UiReplica ui;
  final ValueListenable<UiKit> kit;
  final Rect Function(Size size) screenOf;
  final void Function(UiEvent e) post;

  @override
  State<UiLayer> createState() => _UiLayerState();
}

class _UiLayerState extends State<UiLayer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  int _seen = -1;

  @override
  void initState() {
    super.initState();
    // The replica changes between frames. A frame that applied a delta
    // rebuilds the layer and the others cost a compare.
    _ticker = createTicker((_) {
      if (widget.ui.version != _seen) setState(() {});
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _seen = widget.ui.version;
    // A layer of its own. The 3D view repaints every frame and the screens
    // only when the model or the kit change.
    return RepaintBoundary(
      child: ValueListenableBuilder<UiKit>(
        valueListenable: widget.kit,
        builder: (context, kit, _) => LayoutBuilder(
          builder: (context, c) => Stack(
            children: [
              Positioned.fromRect(
                rect: widget.screenOf(c.biggest),
                child: UiTheme(
                  kit: kit,
                  child: UiView(
                    child: Stack(
                      children: [
                        for (final s in widget.ui.screens.values)
                          if (s.open)
                            if (uiScreens[s.name] case final build?)
                              Positioned.fill(
                                child: build(UiScreenContext(s, widget.post)),
                              ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
