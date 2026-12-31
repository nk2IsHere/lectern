part of 'realtime_mode.dart';

// The real-time mode's widgets: the 3D view's layer with its messages, the
// game area that takes input, and the stack with the speed badge and the
// review over the game.
extension _PlayerStack on _PlayerAppState {
  Widget _sceneLayer(Session s) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: sceneTextStyle,
        child: Stack(
          children: [
            Positioned.fill(
              // The scene repaints every frame; its own layer keeps the rest
              // (the F1 panel) from repainting with it.
              child: ShotBoundary(
                key: _sceneKey,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // The player's brightness over the 3D picture alone. A
                    // registered output applies it in its own pass.
                    _scriptFilter(
                      UiBrightness(
                        value: FrameOutputs.active
                            ? 0.5
                            : brightnessOf(s.renderPrefs),
                        child: CustomPaint(
                          painter: _ScenePainter(
                            paintFrame: s.renderer!.paint,
                            held: !s.presenting,
                            afterRender: s.drawOverlay,
                            viewportOf: _screen,
                            onTiming: _section,
                            onRendered: (paced) {
                              if (!_pictured && s.presenting) {
                                _pictured = true;
                                // Called after the paint, which builds nothing.
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => widget.onFirstPicture?.call(),
                                );
                              }
                              // The previews of the game's saves sample the
                              // painted picture.
                              if (s.view.savePreviews.isNotEmpty ||
                                  _savePreviews.waiting) {
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _savePreviews.painted(s),
                                );
                              }
                              if (_frames.recording) {
                                _frames.painted(
                                  paced: paced,
                                  source: s.renderer?.runner.presented,
                                );
                                // The window's picture of the same frame, once its
                                // layers are composited.
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _recordShot(),
                                );
                              }
                              // The review's history keeps a new 3D picture, or
                              // a new game frame over a held picture such as the
                              // pause menu's when the ring takes the UI's
                              // screens. It keeps nothing while reviewing,
                              // and of a held game the one picture that the
                              // review asks for.
                              final held = _reviewShots.wantsHeld;
                              final keep =
                                  _history.enabled &&
                                  !_reviewing &&
                                  (held ||
                                      !widget.debug.paused &&
                                          (!paced && s.presenting ||
                                              _reviewShots.works &&
                                                  s.view.frame !=
                                                      _reviewShots.lastFrame));
                              final meta = keep
                                  ? HistoryMeta(
                                      frame: held
                                          ? _reviewShots.heldFrame(s.view.frame)
                                          : s.view.frame,
                                      time: s.runtime.time,
                                      wall: _clock.elapsedMicroseconds / 1e6,
                                      scene: s.view.bottomScene,
                                      render: _renderFacts(s),
                                    )
                                  : null;
                              if (meta != null &&
                                  _reviewShots.works &&
                                  !_history.frozen) {
                                // The window's picture of this frame, once the
                                // UI's screens are painted over it.
                                _reviewShots.keep(meta);
                              } else if (_history.painted(meta)) {
                                _history.add(
                                  s.renderer?.runner.presented,
                                  meta!,
                                );
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    // The game's UI screens over the 3D view, in the same
                    // screen and boundary: a dump's screenshot holds them.
                    // The cursor over them, as the exe draws it after every
                    // scene.
                    // The developer page hides the game's cursor and shows
                    // the platform's pointer.
                    if (!widget.backdrop)
                      CustomPaint(
                        foregroundPainter: _dev.open || _pause.shown
                            ? null
                            : _CursorPainter(s, _screen),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            for (final (id, ui) in s.view.shownUis)
                              // A mod's screen in the pause menu stands
                              // alone.
                              Offstage(
                                offstage:
                                    (_pause.modScreen ?? _pause.scriptScreen) !=
                                    null,
                                child: UiLayer(
                                  ui: ui,
                                  owner: id,
                                  kit: s.uiKit,
                                  screenOf: _screen,
                                  post: (e) => s.sim.post(ExtensionOp(id, e)),
                                  linearBlend: s.linearUiBlend,
                                  clock: _shownClock,
                                  standIns: _scriptScreens?.standIns,
                                ),
                              ),
                            // The screens that programs draw in the place of
                            // the game's.
                            if (_scriptScreens case final mine?)
                              Offstage(
                                offstage:
                                    (_pause.modScreen ?? _pause.scriptScreen) !=
                                    null,
                                child: UiLayer(
                                  ui: mine.ui,
                                  kit: s.uiKit,
                                  screenOf: _screen,
                                  post: _scriptEvent,
                                  linearBlend: s.linearUiBlend,
                                  clock: _shownClock,
                                ),
                              ),
                            for (final (id, ui) in s.view.shownUis)
                              ValueListenableBuilder(
                                valueListenable: s.modScreens,
                                builder: (_, mods, _) => ModScreenLayer(
                                  key: ObjectKey(mods),
                                  screens: mods,
                                  ui: ui,
                                  kit: s.uiKit,
                                  screenOf: _screen,
                                  post: (e) => s.sim.post(ExtensionOp(id, e)),
                                  except: _pause.modScreen,
                                  pointer: () => !s.view.cursorHidden,
                                ),
                              ),
                            if (_scriptScreens case final mine?)
                              ValueListenableBuilder(
                                valueListenable: s.modScreens,
                                builder: (_, mods, _) => ModScreenLayer(
                                  // A record is a new object at each build.
                                  key: ValueKey((mods, mine)),
                                  screens: mods,
                                  ui: mine.ui,
                                  kit: s.uiKit,
                                  screenOf: _screen,
                                  post: _scriptEvent,
                                  except:
                                      _pause.scriptScreen ?? mine.pauseScreen,
                                  pointer: () => !s.view.cursorHidden,
                                ),
                              ),
                            if (PlayerMods.root != null)
                              ModNotice(
                                key: ObjectKey(s),
                                slice: s.view.slice.root,
                                errors: s.modErrors,
                                uis: s.view.shownUis,
                                kit: s.uiKit,
                                screenOf: _screen,
                                linearBlend: s.linearUiBlend,
                              ),
                          ],
                        ),
                      ),
                    // The developer page over the game's screens, in the
                    // boundary that a dump's screenshot and a shot read.
                    if (_pause.shown && !_dev.open && !widget.backdrop)
                      LayoutBuilder(
                        builder: (_, box) => Stack(
                          children: [_pauseView(s, _screen(box.biggest))],
                        ),
                      ),
                    if (_dev.open && !widget.backdrop)
                      LayoutBuilder(
                        builder: (_, box) => Stack(
                          children: [_developerView(s, _screen(box.biggest))],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_simError case final e?)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'The game stopped with an error.\n$e',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFF8080),
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            if (s.view.sliceEnded case final scene? when !widget.backdrop)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'The game stops here\nIts next scene, $scene, is not '
                    'loaded.',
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

  /// Records the frame as the window shows it, the 3D view with the UI's
  /// screens and the cursor over it, cut to the game's screen and at most
  /// as wide as the recorder's picture of the 3D view.
  void _recordShot() {
    final b = _sceneKey.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary || !_frames.recording || b.size.isEmpty) {
      return;
    }
    final vp = _screen(b.size);
    if (vp.isEmpty) return;
    final scale = _frames.maxWidth / vp.width;
    final ratio = scale < 1 ? scale : 1.0;
    final full = b.toImageSync(pixelRatio: ratio);
    final w = (vp.width * ratio).round(), h = (vp.height * ratio).round();
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(
      full,
      Rect.fromLTWH(
        vp.left * ratio,
        vp.top * ratio,
        w.toDouble(),
        h.toDouble(),
      ),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint(),
    );
    final picture = rec.endRecording();
    _frames.layer('shot', picture.toImageSync(w, h));
    picture.dispose();
    full.dispose();
  }

  /// Pauses the game and opens the review over the kept frames once the
  /// frames shown before it are in the ring.
  void _openReview({bool autoSave = false}) {
    if (_reviewing || _reviewOpening) return;
    if (!_keeps) return _noRecord('review');
    if (!_history.enabled) {
      widget.log?.call('review: no frames kept (--history=0?)');
      return;
    }
    _reviewOpening = true;
    _reviewWasPaused = widget.debug.paused;
    _setPaused(true);
    _letGo();
    _free.rest();
    _reviewReady().then((_) {
      _reviewOpening = false;
      if (!mounted) return;
      if (_history.length == 0) {
        widget.log?.call('review: no frames kept (--history=0?)');
        if (!_reviewWasPaused) _setPaused(false);
        return;
      }
      _history.frozen = true;
      _osCursor.reviewing = true;
      _panelSet(() {
        _reviewing = true;
        _reviewSaves = autoSave;
        _reviewOpenedAt = widget.session.runtime.time;
      });
    });
  }

  /// Waits until the frames shown before the review are in the ring, with the
  /// one that a held game shows now.
  Future<void> _reviewReady() async {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    _reviewShots.wantsHeld = _reviewWasPaused;
    for (var i = 0; i < 30 && _reviewShots.wantsHeld && mounted; i++) {
      _panelSet(() {});
      await WidgetsBinding.instance.endOfFrame;
    }
    _reviewShots.wantsHeld = false;
    await _reviewShots.settled();
    if (mounted) await _reviewShots.takeWindow(ratio);
  }

  void _closeReview() {
    if (!_reviewing) return;
    _reviewShots.dropWindow();
    _history.frozen = false;
    _osCursor.reviewing = false;
    _panelSet(() => _reviewing = false);
    if (!_reviewWasPaused) _setPaused(false);
    _gameFocus.requestFocus();
  }

  Widget _gameArea(Session s, Widget scene) {
    return Focus(
      focusNode: _gameFocus,
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: _osPointer ? SystemMouseCursors.basic : SystemMouseCursors.none,
        onExit: (_) {
          _outside = true;
          _overGame = false;
          _showOsCursor();
          s.sim.post(const PostOp(0x310, 1));
        },
        // Out of the game area: the next in-area event re-bases the drawn
        // cursor (PointerTravel.reenter).
        onEnter: (_) {
          _outside = true;
          _overGame = true;
          _showOsCursor();
        },
        child: Listener(
          onPointerDown: (e) {
            // A click on the game takes the keyboard back from the panel.
            // The pause menu and the developer page keep it.
            if (!_gameFocus.hasFocus && !_dev.open && !_pause.shown) {
              _gameFocus.requestFocus();
            }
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
        // The developer's speed shows while it is not 1×, a mod's for two
        // seconds.
        if (widget.debug.speed != 1
                ? speedText(widget.debug.speed)
                : _free.note ?? _scriptPlay?.note
            case final note?)
          Positioned(
            left: 8,
            top: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: const Color(0xAA000000),
                child: Text(
                  note,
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
