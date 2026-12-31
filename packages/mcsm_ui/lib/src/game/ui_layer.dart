// The game's UI screens over the 3D view, drawn from a UI model that an
// extension of the game fills (the Flutter UI design in
// docs/superpowers/specs). The screens are the ones that build-time mods
// register.
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../theme/ui_assets.dart' show ReadCount;
import '../theme/ui_theme.dart';
import 'ui_stand_ins.dart';
import 'ui_units.dart';

/// A listenable that a screen's builder fires to repaint the painters of a
/// widget that it keeps from an earlier build.
final class UiTick extends ChangeNotifier {
  void tick() => notifyListeners();
}

/// Gives NaN, the clock of a host without a game clock.
double noGameClock() => double.nan;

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
    this.clock = noGameClock,
    this.standIn = false,
  });

  final UiScreen screen;

  /// Whether a mod's screen stands in for the part of this one that a mod can
  /// replace ([UiReplaceable.parts]).
  final bool standIn;

  /// The game's screen of the layer, local to a screen's widget.
  final UiUnits units;

  /// The S2 season's overlay folder that the kit reads, null without one.
  final String? season;

  /// Whether the game's renderer blends the UI in linear light
  /// ([UiLayer.linearBlend]).
  final bool linearBlend;

  /// Sends an input of the screen to the game ([UiEvent]).
  final void Function(UiEvent e) post;

  /// Gives the game clock in seconds of the frame whose model the screen
  /// shows, NaN where the host gives none ([UiLayer.clock]).
  final double Function() clock;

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

/// The screens that a [UiLayer] draws, registered by the build-time mods
/// in the UI isolate.
abstract final class UiScreens {
  /// The screens by the names the UI model opens them with, in their
  /// drawing order where their scenes give no priority.
  static final builders = <String, UiScreenBuilder>{};

  /// The textures that the screens draw, for a session's kit to load.
  static final textures = <String>[];

  /// The reads of the screens' own assets, which a captured frame waits
  /// for.
  static final reads = <ReadCount>[];

  /// Counts the screens that came and went while the game runs.
  static int version = 0;

  /// Takes the screen [name] away, as the mod that draws it ended.
  static void unregister(String name) {
    if (builders.remove(name) != null) version++;
  }

  /// Adds [screens] in their order, the [textures] they draw and the
  /// [reads] of their own assets. A screen of a name that is registered
  /// already keeps its builder and place.
  static void register(
    Map<String, UiScreenBuilder> screens, {
    List<String> textures = const [],
    List<ReadCount> reads = const [],
  }) {
    for (final MapEntry(:key, :value) in screens.entries) {
      builders.putIfAbsent(key, () => value);
    }
    version++;
    for (final t in textures) {
      if (!UiScreens.textures.contains(t)) UiScreens.textures.add(t);
    }
    for (final r in reads) {
      if (!UiScreens.reads.contains(r)) UiScreens.reads.add(r);
    }
  }
}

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
    this.clock = noGameClock,
    this.standIns,
    this.owner = '',
  });

  final UiReplica ui;

  /// The extension whose model [ui] is. A mod registers its screens with its id
  /// and a dot before their names, and its own model has the names alone.
  final String owner;

  /// The screens that others stand in for, which the layer leaves out.
  final UiStandIns? standIns;

  /// Gives the game clock in seconds of the frame whose model [ui] holds,
  /// for a screen that moves on the game's clock between the model's
  /// changes.
  final double Function() clock;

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
  int _seen = -1, _seenStandIns = 0, _seenScreens = 0;

  @override
  void initState() {
    super.initState();
    // The replica changes between frames. A frame that applied a delta
    // rebuilds the layer and the others cost a compare.
    _ticker = createTicker((_) {
      if (widget.ui.version != _seen ||
          (widget.standIns?.version ?? 0) != _seenStandIns ||
          UiScreens.version != _seenScreens) {
        setState(() {});
      }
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
  /// screen before it in [UiScreens.builders].
  List<(String, UiScreen)> _ordered() {
    final out = <(double, int, String, UiScreen)>[];
    var last = double.negativeInfinity;
    var i = 0;
    for (final name in UiScreens.builders.keys) {
      final s = widget.ui.screens[name] ?? _own(name);
      i++;
      if (s == null || !s.open) continue;
      if (widget.standIns?.has(name) ?? false) continue;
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

  /// The screen of the owner's model that has a mod's screen [name] without the
  /// owner's id.
  UiScreen? _own(String name) {
    final from = widget.owner.length;
    return from > 0 &&
            name.length > from &&
            name.codeUnitAt(from) == 0x2e &&
            name.startsWith(widget.owner)
        // alloc: a screen of a mod that is a program
        ? widget.ui.screens[name.substring(from + 1)]
        : null;
  }

  /// The widget of each screen as last built, with the screen object and
  /// its [UiScreen.version] that it was built from. A delta changes a
  /// replica's screen in place and raises its version. An unchanged screen
  /// keeps its widget, which Flutter does not build again.
  final _built = <String, (UiScreen, int, Widget)>{};
  Size _builtSize = Size.zero;
  UiKit? _builtKit;
  UiReplica? _builtUi;
  bool _builtLinear = false;

  /// Drops the widgets built for another view size, kit, replica or blend.
  /// The callbacks of a new [UiLayer] of the same replica act the same.
  void _keepBuilt(Size size, UiKit kit) {
    if (size == _builtSize &&
        identical(kit, _builtKit) &&
        identical(widget.ui, _builtUi) &&
        widget.linearBlend == _builtLinear) {
      return;
    }
    _built.clear();
    _builtSize = size;
    _builtKit = kit;
    _builtUi = widget.ui;
    _builtLinear = widget.linearBlend;
  }

  UiScreenContext _context(String name, UiScreen s, UiUnits units, UiKit kit) =>
      UiScreenContext(
        s,
        widget.post,
        units: units,
        season: kit.assets.root,
        linearBlend: widget.linearBlend,
        clock: widget.clock,
        standIn: widget.standIns?.touches(name) ?? false,
      );

  /// Lets the screens that others stand in for read their art.
  void _prepare(UiUnits units, UiKit kit) {
    final standIns = widget.standIns;
    if (standIns == null) return;
    for (final name in standIns.whole) {
      final s = widget.ui.screens[name];
      if (s == null || !s.open) continue;
      UiReplaceables.of(
        name,
      )?.prepare?.call(name, _context(name, s, units, kit));
    }
  }

  Widget _screen(String name, UiScreen s, UiUnits units, UiKit kit) {
    final had = _built[name];
    if (had != null && identical(had.$1, s) && had.$2 == s.version) {
      return had.$3;
    }
    final w = Positioned.fill(
      child: UiScreens.builders[name]!(_context(name, s, units, kit)),
    );
    _built[name] = (s, s.version, w);
    return w;
  }

  @override
  Widget build(BuildContext context) {
    _seen = widget.ui.version;
    final standIns = widget.standIns?.version ?? 0;
    if (_seenStandIns != standIns) {
      _seenStandIns = standIns;
      _built.clear();
    }
    if (_seenScreens != UiScreens.version) {
      _seenScreens = UiScreens.version;
      _built.clear();
    }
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
                        _keepBuilt(view.biggest, kit);
                        final units = UiUnits(Offset.zero & view.biggest);
                        _prepare(units, kit);
                        return Stack(
                          children: [
                            for (final (name, s) in _ordered())
                              _screen(name, s, units, kit),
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
