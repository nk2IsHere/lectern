// The game's UI screens over the 3D view, drawn from the UI model that the
// game's UI mod fills (the Flutter UI design in docs/superpowers/specs).
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../play/dialog_box_screen.dart';
import '../play/dialog_screen.dart';
import '../play/hud_screen.dart';
import '../play/menu_screen.dart';
import '../play/notification_scene_screen.dart';
import '../play/play_screens.dart';
import '../play/reticle_screen.dart';
import '../play/subtitle_screen.dart';
import '../present/present_screens.dart';
import '../theme/ui_theme.dart';
import 'notification_screen.dart';
import 'ui_units.dart';

/// Makes the widget of one open screen, placed in a [UiView] with [UiAt].
typedef UiScreenBuilder = Widget Function(UiScreenContext c);

/// The input of a screen's widget with its screen of the UI model, the
/// game's screen in UI units, the S2 season's folder and the way back for
/// input.
final class UiScreenContext {
  const UiScreenContext(
    this.screen,
    this.post, {
    this.units = const UiUnits(Rect.fromLTWH(0, 0, 1920, 1080)),
    this.season,
    this.linearBlend = false,
  });

  final UiScreen screen;

  /// The game's screen of the layer, local to a screen's widget.
  final UiUnits units;

  /// The S2 season's overlay folder that the kit reads, null without one.
  final String? season;

  /// Whether the game's renderer blends the UI in linear light
  /// ([UiLayer.linearBlend]).
  final bool linearBlend;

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

/// The screens by the names the UI mod opens them with, in their drawing
/// order where their scenes give no priority.
final Map<String, UiScreenBuilder> uiScreens = {
  // By the priority of the scenes they draw: the presentation scenes below
  // the rest, ui_main 20, ui_subtitle 70, ui_menuPause 100, ui_overlay 150,
  // ui_dialogBox 300 (130 in S1) [LOCAL S2 UI.lua, Subtitle.lua,
  // Menu_Pause.lua, DialogBox.lua]; the popups of the menus draw by
  // their own priorities within the screen `menu`.
  'present': presentScreen,
  'reticle': reticleScreen,
  'notification': notificationScreen,
  'ui_notification': notificationScreenOfScene,
  'dialog': dialogScreen,
  'subtitle': subtitleScreen,
  'menu': menuScreen,
  'hud': hudScreen,
  'dialogBox': dialogBoxScreen,
  ...playScreens,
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
    this.linearBlend = false,
  });

  final UiReplica ui;

  /// Whether the game's renderer blends its UI scenes in linear light, so
  /// that a screen's black fills darken as they do there (`darkenAlpha`).
  final bool linearBlend;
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

  /// The open screens in their drawing order: by the priority of the scene
  /// they draw, the highest bound on any of their agents, which the game
  /// may change (Ep201's subtitles draw over the paused text, other
  /// episodes' under it). A screen without one keeps its place after the
  /// screen before it in [uiScreens].
  List<(String, UiScreen)> _ordered() {
    final out = <(double, int, String, UiScreen)>[];
    var last = double.negativeInfinity;
    var i = 0;
    for (final name in uiScreens.keys) {
      final s = widget.ui.screens[name];
      i++;
      if (s == null || !s.open) continue;
      var p = double.negativeInfinity;
      for (final item in s.items.values) {
        if (item.values['priority'] case final double v when v > p) p = v;
      }
      if (p == double.negativeInfinity) p = last;
      last = p;
      out.add((p, i, name, s));
    }
    out.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
    return [for (final (_, _, name, s) in out) (name, s)];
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
                    child: LayoutBuilder(
                      builder: (context, view) {
                        final units = UiUnits(Offset.zero & view.biggest);
                        return Stack(
                          children: [
                            for (final (name, s) in _ordered())
                              Positioned.fill(
                                child: uiScreens[name]!(
                                  UiScreenContext(
                                    s,
                                    widget.post,
                                    units: units,
                                    season: kit.assets.root,
                                    linearBlend: widget.linearBlend,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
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
