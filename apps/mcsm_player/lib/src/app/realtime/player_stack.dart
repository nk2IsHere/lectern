part of 'realtime_mode.dart';

// The real-time mode's widgets: the 3D view's layer with its messages, the
// game area that takes input, and the stack with the speed badge and the
// review over the game.
extension _PlayerStack on _PlayerAppState {
  Widget _sceneLayer(Session s) {
    return Directionality(
      textDirection: TextDirection.ltr,
      // The debug texts (the F3 event strip, the hints) sit under no Material:
      // without a default style Flutter draws them with its fallback style,
      // the yellow double underline.
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 12,
          decoration: TextDecoration.none,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              // The scene repaints every frame; its own layer keeps the rest
              // (the F1 panel) from repainting with it.
              child: RepaintBoundary(
                key: _sceneKey,
                child: CustomPaint(
                  painter: _ScenePainter(
                    paintFrame: s.renderer!.paint,
                    held: !s.presenting,
                    afterRender: s.drawOverlay,
                    viewportOf: _screen,
                    onTiming: _section,
                    onRendered: (paced) {
                      if (_frames.recording) {
                        _frames.painted(
                          paced: paced,
                          source: s.renderer?.runner.presented,
                        );
                      }
                      // A new frame for the review's history: not a repeat
                      // (paced, held), nor while paused or reviewing.
                      final keep =
                          !paced &&
                          s.presenting &&
                          !widget.debug.paused &&
                          !_reviewing;
                      final meta = keep
                          ? HistoryMeta(
                              frame: s.view.frame,
                              time: s.runtime.time,
                              wall: _clock.elapsedMicroseconds / 1e6,
                              scene: s.view.bottomScene,
                              render: _renderFacts(s),
                            )
                          : null;
                      if (_history.painted(meta)) {
                        _history.add(s.renderer?.runner.presented, meta!);
                      }
                    },
                  ),
                  // The game's UI screens over the 3D view, in the same
                  // screen and boundary: a dump's screenshot holds them.
                  child: UiLayer(
                    ui: s.view.shownUi,
                    kit: s.uiKit,
                    screenOf: _screen,
                    post: (e) => s.sim.post(UiOp(e)),
                  ),
                ),
              ),
            ),
            if (_simError case final e?)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'The game stopped:\n$e',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFF8080),
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            if (s.view.sliceEnded case final scene?)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'End of slice\nThe game opens $scene next, '
                    'which isn\'t in this slice.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 22,
                    ),
                  ),
                ),
              ),
            if (_showLog) _logOverlay(s),
          ],
        ),
      ),
    );
  }

  Widget _gameArea(Session s, Widget scene) {
    return Focus(
      focusNode: _gameFocus,
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.none,
        onExit: (_) {
          _outside = true;
          _osCursor.over = false;
          s.sim.post(const PostOp(0x310, 1));
        },
        // Out of the game area: the next in-area event re-bases the drawn
        // cursor (PointerTravel.reenter).
        onEnter: (_) {
          _outside = true;
          _osCursor.over = true;
        },
        child: Listener(
          onPointerDown: (e) {
            // A click on the game takes the keyboard back from the panel.
            if (!_gameFocus.hasFocus) _gameFocus.requestFocus();
            _pointer(e);
          },
          onPointerUp: _pointer,
          onPointerMove: _pointer,
          onPointerHover: _pointer,
          onPointerSignal: _pointer,
          onPointerPanZoomStart: _pointer,
          onPointerPanZoomUpdate: _pointer,
          onPointerPanZoomEnd: _pointer,
          child: LayoutBuilder(
            builder: (context, c) {
              _size = c.biggest;
              _windowSize(_size);
              return scene;
            },
          ),
        ),
      ),
    );
  }

  Widget _playerStack(Widget game) {
    return Stack(
      children: [
        Positioned.fill(child: game),
        // A speed other than 1× never goes unnoticed.
        if (widget.debug.speed != 1)
          Positioned(
            left: 8,
            top: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: const Color(0xAA000000),
                child: Text(
                  'speed ${widget.debug.speed.toStringAsFixed(widget.debug.speed == widget.debug.speed.roundToDouble() ? 0 : 1)}×',
                  // The stack has no Material above it: without a decoration
                  // of its own the text takes Flutter's fallback style, a
                  // yellow double underline.
                  style: const TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 13,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        if (_reviewing)
          Positioned.fill(
            child: ReviewView(
              history: _history,
              openedAt: _reviewOpenedAt,
              onSave: _saveIssue,
              onClose: _closeReview,
              autoSave: _reviewSaves,
              autoSaveNote: 'review self-test (--review-at …:save)',
              emptyText: 'no frames kept (--history=0?)',
            ),
          ),
      ],
    );
  }
}
