import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'session/session.dart';

/// The default text style of the player's game layers. The debug texts and
/// the UI layer have no Material above them, and without a style of their
/// own Flutter draws them with a yellow double underline.
const sceneTextStyle = TextStyle(
  color: Color(0xFFFFFFFF),
  fontSize: 12,
  decoration: TextDecoration.none,
);

/// Composes a capture's frames as the real-time player shows them. The
/// renderer's picture and the overlay are drawn under the UI layer of the
/// session's shown UI model, in a widget tree of its own of [width] x
/// [height] logical pixels at a pixel ratio of 1.
final class CaptureUi {
  CaptureUi(this.session, this.width, this.height, {required this.log});

  final Session session;
  final int width, height;
  final void Function(String) log;

  final _pipeline = PipelineOwner();
  final _build = BuildOwner(focusManager: FocusManager());
  RenderView? _view;
  RenderObjectToWidgetElement<RenderBox>? _root;

  /// The rounds of texture reads a frame waits for at most. A screen's
  /// texture starts its read at its first build, and the read of a text's
  /// image at its first layout.
  static const _rounds = 16;

  /// Draws [shot] over the whole frame, the overlay over it and the UI
  /// layer in [screen] over both. The textures that the screens start to
  /// read are loaded before the frame is drawn. A captured frame does not
  /// depend on the time a read takes.
  // alloc-cold: a captured frame, a few per run.
  Future<ui.Image> compose(ui.Image? shot, ui.Rect screen) async {
    await session.cursorRead();
    final mods = session.modScreens.value;
    final tree = Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: sceneTextStyle,
        // The layer rebuilds for each frame and not on a ticker.
        child: TickerMode(
          enabled: false,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _ShotPainter(session, shot, screen),
              // The cursor over the screens, as in real time.
              foregroundPainter: _CursorPainter(session, screen),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (final (id, ui) in session.view.shownUis)
                    UiLayer(
                      ui: ui,
                      owner: id,
                      kit: session.uiKit,
                      screenOf: (_) => screen,
                      post: (_) {},
                      linearBlend: session.linearUiBlend,
                      clock: () => session.view.shownClock,
                    ),
                  for (final (_, ui) in session.view.shownUis)
                    ModScreenLayer(
                      screens: mods,
                      ui: ui,
                      kit: session.uiKit,
                      screenOf: (_) => screen,
                      post: (_) {},
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final assets = session.uiKit.value.assets;
    for (var round = 0; ; round++) {
      _pump(tree);
      if (!assets.reads.reading &&
          !mods.reads.reading &&
          !UiScreens.reads.any((r) => r.reading)) {
        break;
      }
      if (round == _rounds) {
        log('capture: the UI textures still load after $_rounds rounds');
        break;
      }
      await Future.wait([
        assets.reads.idle(),
        mods.reads.idle(),
        for (final r in UiScreens.reads) r.idle(),
      ]);
      // The widgets that wait for a read rebuild in its callbacks.
      await Future<void>.delayed(Duration.zero);
    }
    // The boundary is the tree's first render object. A global key would
    // look in the app's own build owner.
    return (_view!.child! as RenderRepaintBoundary).toImage();
  }

  void _pump(Widget tree) {
    final view = _view ??= _newView();
    _root = RenderObjectToWidgetAdapter<RenderBox>(
      container: view,
      child: tree,
    ).attachToRenderTree(_build, _root);
    _build
      ..buildScope(_root!)
      ..finalizeTree();
    _pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
  }

  RenderView _newView() {
    final size = BoxConstraints.tight(
      ui.Size(width.toDouble(), height.toDouble()),
    );
    final v = RenderView(
      view: ui.PlatformDispatcher.instance.views.first,
      configuration: ViewConfiguration(
        logicalConstraints: size,
        physicalConstraints: size,
      ),
    );
    _pipeline.rootNode = v;
    v.prepareInitialFrame();
    return v;
  }

  /// Unmounts the tree. Call before the session closes.
  void dispose() {
    if (_root == null) return;
    _root = RenderObjectToWidgetAdapter<RenderBox>(
      container: _view!,
    ).attachToRenderTree(_build, _root);
    _build
      ..buildScope(_root!)
      ..finalizeTree();
    _pipeline.dispose();
  }
}

/// The renderer's picture scaled to the frame, then the overlay in the
/// game's screen.
class _ShotPainter extends CustomPainter {
  _ShotPainter(this.session, this.shot, this.screen);

  final Session session;
  final ui.Image? shot;
  final ui.Rect screen;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Offset.zero & size;
    canvas.drawRect(frame, Paint()..color = const Color(0xFF000000));
    if (shot case final i?) {
      canvas.drawImageRect(
        i,
        ui.Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
        frame,
        Paint(),
      );
    }
    session.drawOverlay(canvas, screen);
  }

  @override
  bool shouldRepaint(_ShotPainter old) => true;
}

/// The game's cursor over the UI layer while the UI mod draws scenes in the
/// renderer's place (`Session.drawCursorOverUi`).
class _CursorPainter extends CustomPainter {
  _CursorPainter(this.session, this.screen);

  final Session session;
  final ui.Rect screen;

  @override
  void paint(Canvas canvas, Size size) =>
      session.drawCursorOverUi(canvas, screen, capture: true);

  @override
  bool shouldRepaint(_CursorPainter old) => true;
}
