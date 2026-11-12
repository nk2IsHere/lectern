part of 'realtime_mode.dart';

extension _PlayerDebugActions on _PlayerAppState {
  List<InfoSection> _gameInfo() {
    final v = widget.session.view;
    if (v.frame != _infoFrame &&
        !_infoAsked &&
        (widget.debug.paused || _infoClock.elapsedMilliseconds >= 250)) {
      _infoFrame = v.frame;
      _infoClock.reset();
      // The sim builds the sections (its own state); the panel shows them
      // when they arrive.
      _infoAsked = true;
      widget.session.sim
          .info()
          .then((info) {
            _info = info;
            if (mounted && _panel) _panelSet(() {});
          })
          .catchError((Object _) {})
          .whenComplete(() => _infoAsked = false);
    }
    return _info;
  }

  /// The camera and scene fog the 3D frame was drawn with, for the review's
  /// history (HistoryMeta.render).
  Map<String, Object?> _renderFacts(Session s) {
    List<double> v(Vector3 x) => [
      for (final c in [x.x, x.y, x.z]) (c * 1000).roundToDouble() / 1000,
    ];
    final cam = _camera;
    final fog = s.look?.sceneFog;
    return {
      if (cam is PerspectiveCamera) ...{
        'eye': v(cam.position),
        'target': v(cam.target),
        'fovY': cam.fovRadiansY,
        'near': cam.fovNear,
        'far': cam.fovFar,
      },
      if (fog != null) ...{
        'fogOn': fog.enabled,
        'fogNear': fog.near,
        'fogFar': fog.far,
      },
    };
  }

  Future<void> _dump() async {
    final s = widget.session;
    final cam = _camera;
    final dir = _trace?.dir;
    if (dir == null) return;
    List<int>? png;
    if (!s.presenting) {
      // A held frame (RenderDelay) shows the last presented image; the scene
      // already holds the next shot's poses, which the old camera would show
      // from the wrong side. The screenshot is what the window shows.
      final boundary =
          _sceneKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      final image = await boundary?.toImage();
      final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
      png = bytes?.buffer.asUint8List();
    } else if (cam != null) {
      // 1280 wide in the window's shape, the game's screen inside it.
      final h = _size.isEmpty
          ? 720
          : (1280 * _size.height / _size.width).round();
      final vp = screenRect(
        Size(1280, h.toDouble()),
        1,
        aspect: s.view.aspect,
        force: s.view.forceAspect,
      );
      final image = await renderOffscreen(
        s.shownScene,
        cam,
        1280,
        h,
        2,
        beforeRender: () => s.beforeRender(camera: cam, viewport: vp.size),
        afterRender: s.drawOverlay,
        viewport: vp,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      png = bytes?.buffer.asUint8List();
    }
    final String out;
    try {
      out = await s.sim.dump(
        dir.path,
        screenshot: png,
        notes: [
          if (widget.debug.speed != 1)
            'debug speed ${widget.debug.speed}× (audio plays at 1×)',
          if (widget.debug.paused) 'debug-paused',
        ],
      );
    } catch (e) {
      widget.log?.call('dump failed: $e');
      return;
    }
    // The frames the window was given (the history ring), beside the
    // re-rendered screenshot: a GPU-side glitch shows only in these.
    if (_history.enabled && _history.length > 0) {
      try {
        await writeShownFrames(_history, out);
      } catch (e) {
        widget.log?.call('dump: shown frames not written: $e');
      }
    }
    widget.log?.call('dump: $out');
    if (mounted) _panelSet(() => _lastDump = out);
  }

  Future<void> _skip(String target) async {
    final FastForwardTarget t;
    try {
      t = FastForwardTarget.parse(target);
    } on FormatException catch (e) {
      widget.log?.call('skip: ${e.message}');
      return;
    }
    _busy = true;
    _panelSet(() => _busyStatus = 'fast-forwarding to $t…');
    final sw = Stopwatch()..start();
    final r = await widget.session.fastForward(
      t,
      onProgress: (time) {
        if (mounted) {
          _panelSet(
            () => _busyStatus =
                'fast-forwarding to $t… ${time.toStringAsFixed(1)} s',
          );
        }
      },
    );
    widget.log?.call(
      'skip to $t: ${r.reached
          ? 'reached'
          : r.why == 'stalled'
          ? 'stalled — the game is waiting for input (a free walk or a QTE): use Restart at with the golden route'
          : 'stopped (${r.why})'} at '
      '${widget.session.runtime.time.toStringAsFixed(2)} s in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
    );
    _lastUs = null;
    _busy = false;
    if (mounted) _panelSet(() => _busyStatus = null);
  }

  /// [route]: `golden`, `this run` or `none`.
  Future<void> _restart(String target, String route) async {
    String? rec;
    try {
      rec = await widget.session.sim.routeLines();
    } catch (_) {
      // A dead sim: the run's route is gone with it.
    }
    final cb = widget.onRestart;
    if (cb == null || !mounted) return;
    _panelSet(() => _busyStatus = 'restarting…');
    cb(target, switch (route) {
      'golden' => (
        replay: null,
        script: widget.golden,
        start: null,
        fallback: null,
      ),
      'this run' when rec != null => (
        replay: InputReplay.parse(rec),
        script: null,
        start: null,
        fallback: null,
      ),
      _ => (replay: null, script: null, start: null, fallback: null),
    });
  }

  /// F5 / "Save here": this run's route to now, under the run.
  Future<void> _saveHere() async {
    final dir = _trace?.dir;
    if (dir == null) return;
    // The route to now and the game save of this moment beside it (the
    // load's fallback when the route no longer replays).
    final String? out;
    try {
      out = await widget.session.sim.saveHere(dir.path);
    } catch (e) {
      widget.log?.call('debug save failed: $e');
      return;
    }
    if (out == null) return;
    widget.log?.call('debug save: $out');
    _savesAt = null;
    if (mounted) _panelSet(() => _lastSave = out);
  }

  /// Opens a debug save: its run's start, replayed to its time.
  void _loadDebug(DebugSave d) {
    final cb = widget.onRestart;
    if (cb == null) return;
    _panelSet(() => _busyStatus = 'loading ${d.label}…');
    cb('t:${d.t}', (
      replay: InputReplay.file(d.route),
      script: null,
      start: null,
      fallback: d.fallback,
    ));
  }

  /// Continue from the store's latest checkpoint, or its [save].
  void _continue(String? save) {
    final cb = widget.onRestart;
    if (cb == null) return;
    _panelSet(() => _busyStatus = 'continuing…');
    cb(null, (
      replay: null,
      script: null,
      start: {'kind': 'continue', 'save': ?save},
      fallback: null,
    ));
  }

  List<DebugSave> _recentSaves() {
    if (_savesAt == null || _savesAt!.elapsedMilliseconds > 2000) {
      _debugSaves = debugSaves(mcsmPath('runs'));
      _savesAt = Stopwatch()..start();
    }
    return _debugSaves;
  }

  /// The store's game saves: bundle → its script and checkpoint node.
  List<(String, String)> _gameSaves() {
    if (_gameSavesAt == null || _gameSavesAt!.elapsedMilliseconds > 2000) {
      _gameSavesAt = Stopwatch()..start();
      widget.session.sim
          .gameSaves()
          .then((rows) {
            _gameSaveRows = rows;
            if (mounted && _panel) _panelSet(() {});
          })
          .catchError((Object _) {});
    }
    return _gameSaveRows;
  }

  /// The next ~2 s of frames (half-size PNGs) and their look inputs under
  /// `runs/<stamp>/frames/<n>/`.
  void _recordFrames({double? seconds}) {
    final dir = _trace?.dir;
    if (dir == null) return;
    _frames.start(dir, seconds: seconds);
    if (_panel) _panelSet(() {});
  }

  /// Writes the issue: the F12 dump (state, route, the first marked frame
  /// as its screenshot), then its frames, `issue.json` and the README's
  /// replay lines.
  Future<String?> _saveIssue(
    Issue issue,
    Map<String, Uint8List> files,
    Uint8List? screenshot,
  ) async {
    final dir = _trace?.dir;
    if (dir == null) {
      widget.log?.call('issue: no run folder');
      return null;
    }
    final out = await widget.session.sim.dump(
      dir.path,
      screenshot: screenshot,
      notes: [
        'issue (review): ${issue.note.isEmpty ? '(no note)' : issue.note}',
        'debug-paused',
      ],
    );
    for (final MapEntry(:key, :value) in files.entries) {
      File('$out/$key').writeAsBytesSync(value);
    }
    File('$out/issue.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(issue.toJson()),
    );
    File('$out/README').writeAsStringSync(
      '${issue.readme(out).join('\n')}\n',
      mode: FileMode.append,
    );
    widget.log?.call('issue: $out');
    if (mounted) _panelSet(() => _lastDump = out);
    return out;
  }

  /// The panel's widget, rebuilt at most every [_PlayerAppState._panelPeriodMs] while the
  /// game runs (each frame while paused, and at once after a panel action):
  /// the same instance otherwise, so Flutter skips its build, layout and
  /// (behind its RepaintBoundary) its paint. A full rebuild every frame
  /// halved the frame rate.
  Widget _panelView(Session s2) {
    final cached = _panelCache;
    if (cached != null &&
        !_panelDirty &&
        !widget.debug.paused &&
        _panelClock.elapsedMilliseconds < _PlayerAppState._panelPeriodMs) {
      return cached;
    }
    _panelDirty = false;
    _panelClock.reset();
    return _panelCache = RepaintBoundary(
      child: DebugPanel(
        state: widget.debug,
        status: DebugStatus(
          time: s2.runtime.time,
          frame: s2.view.frame,
          camera: s2.runtime.camera.current?.agent,
          bottomScene: s2.view.bottomScene,
          busy: _busyStatus,
          lastDump: _lastDump,
        ),
        chores: _chores,
        onPause: _setPaused,
        onStep: () => _panelSet(widget.debug.step),
        onSpeed: (v) => _panelSet(() => widget.debug.speed = v),
        onDump: _dump,
        onRecordFrames: _recordFrames,
        onReview: _openReview,
        frames: _frames.recording
            ? 'recording frames…'
            : _frames.writing
            ? 'writing ${_frames.frames} frames…'
            : _frames.lastDir == null
            ? null
            : 'frames: ${_frames.frames} in ${_frames.lastDir}',
        onSkip: _skip,
        routes: [if (widget.golden != null) 'golden', 'this run', 'none'],
        autopilot: s2.autopilotLive,
        onAutopilot: (on) => _panelSet(() => s2.autopilotLive = on),
        godMode: s2.godMode,
        onGodMode: (on) => _panelSet(() {
          s2.godMode = on;
          // A failed QTE kills too: the autopilot takes them.
          if (on) s2.autopilotLive = true;
        }),
        renderQuality: s2.renderQuality,
        onRenderQuality: (v) => _panelSet(() => s2.renderQualityPref = v),
        graphicsPref: s2.s2 == null ? null : s2.graphicsPref,
        onGraphicsPref: (k, v) => _panelSet(() => s2.setGraphicsPref(k, v)),
        onRestart: _restart,
        onLauncher: widget.onLauncher,
        info: _gameInfo(),
        debugSaves: _recentSaves(),
        gameSaves: _gameSaves(),
        lastSave: _lastSave,
        onSaveHere: _saveHere,
        onLoadDebug: _loadDebug,
        onContinue: _continue,
      ),
    );
  }
}
