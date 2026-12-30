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

  /// The camera the 3D frame was drawn with, for the review's history
  /// (HistoryMeta.render).
  Map<String, Object?> _renderFacts(Session s) {
    List<double> v(Vector3 x) => [
      for (final c in [x.x, x.y, x.z]) (c * 1000).roundToDouble() / 1000,
    ];
    final cam = _camera;
    return {
      if (cam != null) ...{
        'eye': v(cam.position),
        'target': v(cam.target),
        'fovY': cam.fovRadiansY,
        'near': cam.near,
        'far': cam.far,
      },
    };
  }

  /// Writes the window's picture with the UI layer to
  /// `<run>/shots/<time>.png`, and an open tool to `<time>-tool.png`.
  // alloc-cold: a shot asked for on the command line, a few per run.
  Future<void> _shot(double time) async {
    final name = time.toStringAsFixed(3);
    if (_tool.view != null) unawaited(_shotOf(_tool.layer, '$name-tool'));
    await _shotOf(_sceneKey, name);
  }

  // alloc-cold: as above
  Future<void> _shotOf(GlobalKey layer, String name) async {
    final dir = _trace?.dir;
    final boundary =
        layer.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (dir == null || boundary == null) return;
    final out = File('${dir.path}/shots/$name.png');
    // The picture is taken of this frame at once. Its encoding waits for
    // the last shot's, which keeps one large shot in memory at a time.
    final taken = boundary.toImage(pixelRatio: _shotRatio(boundary.size));
    // A failure before the wait ends is caught after it.
    taken.ignore();
    final before = _shotWritten;
    Future<void> write() async {
      await before;
      try {
        final image = await taken;
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (bytes == null) {
          widget.log?.call('shot: ${out.path} not written: no PNG bytes');
          return;
        }
        await out.parent.create(recursive: true);
        await out.writeAsBytes(bytes.buffer.asUint8List());
        widget.log?.call('shot: ${out.path}');
      } on Exception catch (e) {
        widget.log?.call('shot: ${out.path} not written: $e');
      }
    }

    await (_shotWritten = write());
  }

  /// The shots' pixels per logical pixel of a scene [size] across. A
  /// replayed route's frame renders at its recorded window, which a ratio
  /// of 0 takes whole.
  double _shotRatio(Size size) {
    final display = MediaQuery.devicePixelRatioOf(context);
    final s = widget.shotScale;
    if (s == null) return display;
    if (s > 0) return s;
    final v = widget.session.view;
    final w = v.routeScreenWidth, h = v.routeScreenHeight;
    if (w <= 0 || h <= 0) return display;
    return w / _screen(size).width;
  }

  /// Logs that [tool] has no run folder in this session.
  void _noRecord(String tool) => widget.log?.call(
    '$tool: this session keeps no run folder. Turn on Enable Developer '
    'Options and start the episode again.',
  );

  Future<void> _dump() async {
    final s = widget.session;
    final dir = _trace?.dir;
    if (dir == null) return _noRecord('dump');
    // The screenshot is what the window shows (a held frame: the last
    // presented image).
    final boundary =
        _sceneKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    final image = await boundary?.toImage();
    final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
    final png = bytes?.buffer.asUint8List();
    final String out;
    try {
      out = await s.sim.dump(
        dir.path,
        screenshot: png,
        notes: [
          if (widget.debug.speed != 1)
            'debug speed ${widget.debug.speed}× (audio plays at 1×)',
          if (widget.debug.paused) 'debug-paused',
          ?_free.report,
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
    await _runTo(t);
  }

  /// Runs the game to [t] without drawing it.
  Future<FastForwardResult> _runTo(FastForwardTarget t) async {
    _busy = true;
    _panelSet(() => _busyStatus = 'Skipping ahead to $t…');
    final sw = Stopwatch()..start();
    final r = await widget.session.fastForward(
      t,
      onProgress: (time) {
        if (mounted) {
          _panelSet(
            () => _busyStatus =
                'Skipping ahead to $t, now at ${time.toStringAsFixed(1)} s…',
          );
        }
      },
    );
    widget.log?.call(
      'skip to $t: ${r.reached
          ? 'reached ${r.why}'
          : r.why == 'stalled'
          ? 'stalled — the game is waiting for input (a free walk or a QTE): use Restart at with the golden route'
          : 'stopped (${r.why})'} at '
      '${widget.session.runtime.time.toStringAsFixed(2)} s in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
    );
    _lastUs = null;
    _busy = false;
    if (mounted) _panelSet(() => _busyStatus = null);
    return r;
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
    _panelSet(() => _busyStatus = 'Restarting…');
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
    if (dir == null) return _noRecord('debug save');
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
    _panelSet(() => _busyStatus = 'Loading ${d.label}…');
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
    _panelSet(() => _busyStatus = 'Continuing…');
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
    if (dir == null) return _noRecord('frame recorder');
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
        ?_free.report,
      ],
    );
    // The window as it was when the review opened. The marks go over it when
    // they are on the newest frame, which shows the same.
    final newest = _history.length > 0 ? _history.metaAt(0).frame : -1;
    final marks = [
      for (final f in issue.frames)
        if (f.meta.frame == newest) ...f.marks,
    ];
    if (await _reviewShots.windowPng() case final png?) {
      files['window.png'] = png;
    }
    if (marks.isNotEmpty) {
      if (await _reviewShots.windowPng(marks) case final png?) {
        files['window.marked.png'] = png;
      }
    }
    writeIssue(
      out,
      issue,
      files,
      commands: (dir, f) => issueReplay(dir, f, camera: _free.place),
    );
    widget.log?.call('issue: $out');
    if (mounted) _panelSet(() => _lastDump = out);
    return out;
  }

  /// The developer keys as the player bound them, for the panel's controls.
  // alloc-cold: built with the panel, a few times a second while it shows.
  String _keysLine() {
    // A tool without a key is left out of the line.
    String does(String id, String what) =>
        switch (_bindings.developer[id]?.nonNulls) {
          final keys? when keys.isNotEmpty =>
            '${keys.map(uiInputLabel).join(' or ')} $what. ',
          _ => '',
        };
    return '${does('hold', 'holds the game')}'
            '${does('step', 'moves the held game by one frame')}'
            '1 to 8 set the speed from 1× to 8×. '
            '${does('dump', 'saves a dump')}'
            '${does('record', 'records frames')}'
            '${does('panel', 'opens and closes this panel')}'
        .trimRight();
  }

  /// The panel's widget, rebuilt at most every [_PlayerAppState._panelPeriodMs] while the
  /// game runs (each frame while paused, and at once after a panel action):
  /// the same instance otherwise, so Flutter skips its build, layout and
  /// (behind its RepaintBoundary) its paint. A full rebuild every frame
  /// halved the frame rate.
  Widget _panelView(Session session) {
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
          time: session.runtime.time,
          frame: session.view.frame,
          camera: session.runtime.camera.current?.agent,
          bottomScene: session.view.bottomScene,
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
            ? 'Recording frames…'
            : _frames.writing
            ? 'Saving ${_frames.frames} frames…'
            : _frames.lastDir == null
            ? null
            : '${_frames.frames} frames saved to ${_frames.lastDir}',
        onSkip: _skip,
        routes: [if (widget.golden != null) 'golden', 'this run', 'none'],
        autopilot: session.autopilotLive,
        onAutopilot: (on) => _panelSet(() => session.autopilotLive = on),
        godMode: session.godMode,
        onGodMode: (on) => _panelSet(() {
          session.godMode = on;
          // A failed QTE kills too: the autopilot takes them.
          if (on) session.autopilotLive = true;
        }),
        renderQuality: session.renderQuality,
        onRenderQuality: (v) => _panelSet(() => session.renderQualityPref = v),
        graphicsPref: session.renderer == null ? null : session.graphicsPref,
        onGraphicsPref: (k, v) =>
            _panelSet(() => session.setGraphicsPref(k, v)),
        onRestart: _restart,
        onLauncher: widget.onLauncher,
        info: _gameInfo(),
        debugSaves: _recentSaves(),
        gameSaves: _gameSaves(),
        lastSave: _lastSave,
        onSaveHere: _saveHere,
        onLoadDebug: _loadDebug,
        onContinue: _continue,
        keys: _keysLine(),
      ),
    );
  }
}
