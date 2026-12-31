// The screens of the player's mods over the game: the layer of the open ones
// and the one that the pause menu opened.
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:rfw/rfw.dart' show AnimationDefaults, RemoteWidget;

import '../theme/ui_focus.dart';
import '../theme/ui_theme.dart';
import 'mod_list.dart';
import 'mod_pan_zoom.dart' show ModPanZoomState;
import 'mod_scope.dart';
import 'mod_screen_data.dart';
import 'mod_screen_watch.dart';
import 'mod_screens.dart';

/// The open screens of [screens] over the game's own, in the game's screen
/// [screenOf] of the layer's size. They take the pointer alone. The screen
/// [except], which the pause menu shows itself, is left out.
class ModScreenLayer extends StatefulWidget {
  const ModScreenLayer({
    super.key,
    required this.screens,
    required this.ui,
    required this.kit,
    required this.screenOf,
    required this.post,
    this.except,
    this.pointer,
  });

  final ModScreens screens;
  final UiReplica ui;
  final ValueListenable<UiKit> kit;
  final Rect Function(Size size) screenOf;
  final void Function(UiEvent e) post;
  final String? except;

  /// Whether the player has a pointer, always when null. The screens take
  /// none while the game hides its cursor.
  final bool Function()? pointer;

  @override
  State<ModScreenLayer> createState() => _ModScreenLayerState();
}

class _ModScreenLayerState extends State<ModScreenLayer>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  bool _pointer = true;

  /// Which screens the last build drew, by their place in the list.
  final _drawn = <bool>[];

  @override
  void initState() {
    super.initState();
    if (widget.screens.all.isNotEmpty) _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  bool _draws(ModScreen s) =>
      s.problem == null &&
      s.name != widget.except &&
      (widget.ui.screens[s.name]?.open ?? false);

  bool _takesPointer() => widget.pointer?.call() ?? true;

  void _tick(Duration _) {
    final all = widget.screens.all;
    var same = _pointer == _takesPointer() && _drawn.length == all.length;
    for (var i = 0; same && i < all.length; i++) {
      same = _drawn[i] == _draws(all[i]);
    }
    if (!same) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.screens.all;
    _drawn.clear();
    for (final s in all) {
      _drawn.add(_draws(s));
    }
    _pointer = _takesPointer();
    if (!_drawn.contains(true)) return const SizedBox.shrink();
    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: !_pointer,
        child: ValueListenableBuilder<UiKit>(
          valueListenable: widget.kit,
          builder: (context, kit, _) => LayoutBuilder(
            builder: (context, c) => Stack(
              children: [
                Positioned.fromRect(
                  rect: widget.screenOf(c.biggest),
                  child: UiTheme(
                    kit: kit,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        for (var i = 0; i < all.length; i++)
                          if (_drawn[i])
                            ModScreenView(
                              key: ValueKey(all[i].name),
                              screens: widget.screens,
                              screen: all[i],
                              ui: widget.ui,
                              post: widget.post,
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The mod's [screen] with its data in [ui], over the largest 16:9 view of
/// its space. Its lengths are reference pixels, 1920 by 1080 over that view.
/// With [keys] it takes the keys and a pad, and Escape or B calls [onBack].
class ModScreenView extends StatefulWidget {
  const ModScreenView({
    super.key,
    required this.screens,
    required this.screen,
    required this.ui,
    required this.post,
    this.keys = false,
    this.onBack,
  });

  final ModScreens screens;
  final ModScreen screen;
  final UiReplica ui;
  final void Function(UiEvent e) post;
  final bool keys;
  final VoidCallback? onBack;

  @override
  State<ModScreenView> createState() => _ModScreenViewState();
}

class _ModScreenViewState extends State<ModScreenView>
    with SingleTickerProviderStateMixin {
  final _data = ModScreenData();
  late final Ticker _ticker;
  final _watch = ModScreenWatch();
  UiScreen? _model;
  int _seen = -1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final m = widget.ui.screens[widget.screen.name];
    if (m != null && (m != _model || m.version != _seen)) setState(() {});
    if (widget.screen.answered &&
        _seen >= 0 &&
        !widget.screens.reads.reading &&
        _watch.isEmpty(context as Element, now, version: _seen)) {
      _stop(drawsNothing);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _stop(String reason) {
    if (widget.screen.problem != null) return;
    widget.screens.stop(widget.screen, reason);
    // The rest of the screen is not painted in this frame and leaves the
    // tree after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.screen.problem != null) return const SizedBox.shrink();
    // The widgets below that read a changed value build in this frame too.
    if (widget.ui.screens[widget.screen.name] case final m?) {
      _model = m;
      _seen = m.version;
      _data.sync(m);
    }
    Widget child = RemoteWidget(
      runtime: widget.screen.runtime,
      widget: ModScreen.root,
      data: _data.content,
      onEvent: (action, arguments) =>
          widget.post(modScreenEvent(widget.screen.name, action, arguments)),
    );
    if (widget.keys) {
      child = _ModKeys(onBack: widget.onBack, child: child);
    } else {
      child = ExcludeFocus(child: child);
    }
    return UiView(
      child: LayoutBuilder(
        builder: (context, view) {
          const size = Size(uiReferenceWidth, uiReferenceHeight);
          final scale = view.maxWidth / size.width;
          final media = MediaQuery.maybeOf(context) ?? const MediaQueryData();
          return FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(
              size: size,
              child: MediaQuery(
                data: media.copyWith(
                  devicePixelRatio:
                      (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1) *
                      scale,
                ),
                child: UiScale(
                  px: 1,
                  child: AnimationDefaults(
                    duration: Duration.zero,
                    child: ModScope(
                      screens: widget.screens,
                      screen: widget.screen,
                      keys: widget.keys,
                      stop: _stop,
                      child: _Contained(
                        failed: () => widget.screen.problem != null,
                        stop: _stop,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The keys and a pad on a mod's screen. The first control takes the focus
/// where no control asks for it. The keys move a [ModKeyView] where no
/// control is in their direction, and Q and E or a pad's shoulder buttons
/// zoom it.
class _ModKeys extends StatefulWidget {
  const _ModKeys({required this.onBack, required this.child});

  final VoidCallback? onBack;
  final Widget child;

  @override
  State<_ModKeys> createState() => _ModKeysState();
}

class _ModKeysState extends State<_ModKeys> {
  final _scope = FocusScopeNode(debugLabel: 'a screen of a mod');
  final _views = <ModKeyView>[];

  @override
  void initState() {
    super.initState();
    _focusLater();
  }

  @override
  void didUpdateWidget(_ModKeys old) {
    super.didUpdateWidget(old);
    _focusLater();
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  /// Gives the focus to a control after the frame, once the controls that
  /// ask for it have it.
  void _focusLater() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => scheduleMicrotaskAfterFocus(_focusFirst),
  );

  static void scheduleMicrotaskAfterFocus(VoidCallback f) =>
      Future.microtask(f);

  bool _focusFirst() {
    if (!mounted) return false;
    if (_scope.focusedChild case final f? when f.context != null) {
      if (!f.hasPrimaryFocus && !f.hasFocus) f.requestFocus();
      return true;
    }
    final nodes = _scope.traversalDescendants.where(
      (n) => n.context != null && n.canRequestFocus,
    );
    if (nodes.isEmpty) {
      if (!_scope.hasFocus) _scope.requestFocus();
      return false;
    }
    // The middle of a chart is the place that the mod chose to show.
    final first = !_views.any((v) => v is ModPanZoomState)
        ? ReadingOrderTraversalPolicy()
              .sortDescendants(nodes, nodes.first)
              .first
        : _nearestMiddle(nodes);
    first.requestFocus();
    return true;
  }

  FocusNode _nearestMiddle(Iterable<FocusNode> nodes) {
    final middle = _scope.rect.center;
    double far(FocusNode n) => (n.rect.center - middle).distanceSquared;
    return nodes.reduce((a, b) => far(b) < far(a) ? b : a);
  }

  void _move(TraversalDirection d) {
    final f = _scope.focusedChild;
    if (f == null) {
      if (_focusFirst()) return;
    } else if (f.focusInDirection(d)) {
      return;
    }
    for (var i = _views.length - 1; i >= 0; i--) {
      if (_views[i].pan(d)) return;
    }
  }

  @override
  Widget build(BuildContext context) => UiInputScope(
    onBack: widget.onBack,
    child: Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) {
            _move(i.direction);
            return null;
          },
        ),
        UiAdjustIntent: CallbackAction<UiAdjustIntent>(
          onInvoke: (i) {
            _move(
              i.step < 0 ? TraversalDirection.left : TraversalDirection.right,
            );
            return null;
          },
        ),
        UiTabIntent: CallbackAction<UiTabIntent>(
          onInvoke: (i) {
            for (final v in _views) {
              v.zoom(i.step < 0 ? 1 / 1.25 : 1.25);
            }
            return null;
          },
        ),
      },
      child: FocusScope(
        node: _scope,
        autofocus: true,
        child: ModViewKeys(views: _views, child: widget.child),
      ),
    ),
  );
}

/// Keeps a failure of a mod's screen inside its own box. The box has the
/// size of its space whatever its child does. A screen that failed is
/// neither painted nor hit.
class _Contained extends SingleChildRenderObjectWidget {
  const _Contained({
    required this.failed,
    required this.stop,
    required super.child,
  });

  final bool Function() failed;
  final void Function(String reason) stop;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderContained(failed, stop);

  @override
  void updateRenderObject(BuildContext context, _RenderContained r) => r
    ..failed = failed
    ..stop = stop;
}

class _RenderContained extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  _RenderContained(this.failed, this.stop);

  bool Function() failed;
  void Function(String reason) stop;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// Runs [f] and stops the screen with the first error that Flutter reports
  /// meanwhile. Layout and paint report an error and go on.
  void _guard(VoidCallback f) {
    final before = FlutterError.onError;
    String? first;
    FlutterError.onError = (d) {
      first ??= d.exceptionAsString();
      before?.call(d);
    };
    try {
      f();
    } finally {
      FlutterError.onError = before;
    }
    if (first case final reason?) stop(reason);
  }

  @override
  void performLayout() {
    if (child case final c?) {
      _guard(() => c.layout(BoxConstraints.tight(size)));
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child case final c? when !failed()) {
      _guard(() => context.paintChild(c, offset));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      !failed() && (child?.hitTest(result, position: position) ?? false);
}
