part of 'realtime_mode.dart';

// The real-time tick's phases besides the sim step: the run's end report,
// the pads, the run trace, the automatic recorder and review, and the event
// lines for the panel. The tick itself, which awaits the sim and calls
// setState, stays in the state.

/// The agents last hidden from the renderer by [_PlayerTick._worldDrawn],
/// and that renderer.
Set<String>? _worldHidden;
Object? _worldHiddenBy;

extension _PlayerTick on _PlayerAppState {
  /// A finished or bounded run: its numbers in the log, once; a bounded
  /// run (`--until`) then closes.
  void _reportStop(Session s, double? until) {
    if (!_reported) {
      _reported = true;
      widget.log?.call(
        'stopped at ${s.runtime.time.toStringAsFixed(2)} s runtime; '
        'audio consumed ${s.output?.consumed().toStringAsFixed(2) ?? '-'} s; '
        '${s.runtime.log.lines.where((l) => l['type'] == 'warning').length} warnings',
      );
      if (_keeps && _gaps.count > 0) {
        final g = _gaps;
        String pct(double p) => g.percentile(p).toStringAsFixed(1);
        widget.log?.call(
          'frame gaps: ${g.count} frames, median ${pct(0.5)} ms, p95 ${pct(0.95)} ms, '
          'max ${g.max.toStringAsFixed(1)} ms, >40 ms: ${g.over40}',
        );
      }
      if (_gc.enabled) {
        widget.log?.call('gc pacing: ${_gc.reliefs} reliefs');
      }
      widget.log?.call(_pace.summary);
      if (_catcher case final c?) widget.log?.call(c.summary);
      widget.log?.call(
        _limiter?.summary ??
            'frames waited for the GPU: no limiter (not macOS, or '
                'MCSM_GPU_FRAME_GATE=off)',
      );
      if (_windowReader case final r?) {
        widget.log?.call(
          'catch: window surfaces taken ${r.taken}, missed ${r.missed}'
          '${r.note == null ? '' : ' (${r.note})'}',
        );
      }
      if (until == null && s.view.sliceEnded != null) {
        if (widget.onFinished case final f?) {
          final next = s.view.sliceEnded!;
          WidgetsBinding.instance.addPostFrameCallback((_) => f(next));
        }
      }
      // A bounded run (--until) closes its window when done, once its shots
      // are written.
      if (until != null) {
        _trace?.close(s.runtime.log);
        final p = widget.debug.profiler;
        Future.wait([
          s.close(),
          if (p != null) p.close(),
          _frames.stop(),
          _shotWritten,
        ]).whenComplete(() => quitPlayer(0));
      }
    }
  }

  /// Hides from the renderer the agents of 3D scenes that the screens of
  /// play draw in its place ([UiAssets.worldDrawn]), from its next plan.
  void _worldDrawn(Session s) {
    final drawn = UiAssets.worldDrawn.value, r = s.renderer;
    if (identical(drawn, _worldHidden) && identical(r, _worldHiddenBy)) return;
    _worldHidden = drawn;
    _worldHiddenBy = r;
    r?.setHostHidden(drawn);
  }

  void _readPads(Session s) {
    _worldDrawn(s);
    // The free camera flies by the pad alone while the game gets it idle.
    PadReading? flown;
    // The pad as it is now; the engine's own poll reads it at the frame's
    // input step (docs/formats/engine-api.md "Game pads").
    if (widget.pads case final pads?) {
      // A chosen controller found again each second (by its GUID, else its
      // name): it may connect after the start, or come back.
      if (_padChoiceAge-- <= 0) {
        _padChoiceAge = 60;
        final d = widget.inputDevice;
        pads.chosen = d.specific
            ? d.resolve(pads.devices()) ?? _PlayerAppState._noPad
            : null;
      }
      var r = pads.read();
      ActiveInputWatch.shared.pad(r, pads);
      if (_free.on) {
        flown = r;
        r = PadReading(connected: r.connected, xbox: r.xbox, name: r.name);
      }
      if (_scripts != null) r = _scriptPad(r);
      // The shoulder buttons also switch a screen's tabs ([UiKeyMaps]); the
      // game receives the pad as it is.
      final left = r.pressed(PadButton.leftShoulder);
      final right = r.pressed(PadButton.rightShoulder);
      if (left && !_padLeft) _postUiKey(UiKey.tabLeft);
      if (right && !_padRight) _postUiKey(UiKey.tabRight);
      _padLeft = left;
      _padRight = right;
      var fed = _padFeed.update(r);
      if (fed != null) _dev.base = fed;
      // Start is followed in every frame: the press that opens the pause
      // menu comes before the menu shows, and must not close it again.
      final start = r.pressed(PadButton.start);
      final startDown = start && !_pause.start;
      _pause.start = start;
      if (_dev.open || _pause.shown) {
        // The pause menu and the developer page take the pad, and the game
        // receives it idle meanwhile.
        final q = _menuPad(r, startDown: startDown);
        fed = q == _dev.posted ? null : q;
      } else if (_dev.posted != _dev.base) {
        // The pad as it is once they close.
        fed = _dev.base;
      }
      if (fed case final p?) {
        _dev.posted = p;
        if (r.connected && _padName != _padFeed.name) {
          _padName = _padFeed.name;
          widget.log?.call('game pad: $_padName');
        } else if (!r.connected && _padName != null) {
          widget.log?.call('game pad: $_padName went away');
          _padName = null;
        }
        s.sim.post(PadOp(p));
      }
    }
    if (_free.on) _free.step(flown);
  }

  void _traceTick(
    Session s,
    FrameProfiler? prof, {
    required double wall,
    required double dt,
    required double? audible,
  }) {
    final traceSw = Stopwatch()..start();
    // Each finished cut's or switch's hold rides on this tick's line.
    final done = s.switches.finished;
    if (done.isNotEmpty) {
      for (var i = 0; i < done.length; i++) {
        _trace?.note(done[i]);
      }
      done.clear();
    }
    if (_trace case final t?) {
      final fields = s.trace;
      if (fields != null) {
        t.tick(
          t: s.runtime.time,
          game: fields,
          wall: wall,
          dt: dt,
          audible: audible,
          windowFocused: _windowFocused,
          windowWidth: _size.width,
          windowHeight: _size.height,
          rendering: s.renderer != null,
          renderShown: s.renderer?.shown ?? 0,
          renderSkipped: s.renderer?.skipped ?? 0,
          renderWaiting: s.renderer?.waitingOn,
        );
      }
      t.maybeWriteEvents(s.runtime.time, s.runtime.log);
    }
    _heapSnapshots?.step(s.runtime.time, widget.log);
    prof?.add('trace', traceSw.elapsedMicroseconds / 1000);
  }

  void _autoTools(Session s, ViewCamera? camera, double gameDt, double wall) {
    if (_autoRecorded < widget.recordFrames.length &&
        !_frames.recording &&
        s.runtime.time >= widget.recordFrames[_autoRecorded].at) {
      _recordFrames(seconds: widget.recordFrames[_autoRecorded++].seconds);
    }
    if (_shots < widget.shotAt.length &&
        s.runtime.time >= widget.shotAt[_shots]) {
      final first = _shots == 0;
      // Every time this frame reaches counts as taken: one frame, one shot.
      while (_shots < widget.shotAt.length &&
          s.runtime.time >= widget.shotAt[_shots]) {
        _shots++;
      }
      final time = s.runtime.time;
      // After this frame paints (the screenshot is what it shows).
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (first) _dump();
          _shot(time);
        })
        // A tick without a frame after it, as in a replay's catch-up, would
        // keep the shot until the next frame.
        ..scheduleFrame();
    }
    if (widget.reviewAt case final r?
        when !_autoReviewed && s.runtime.time >= r.at) {
      _autoReviewed = true;
      // After this frame paints (so the ring holds it).
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openReview(autoSave: r.save),
      );
    }
    if (_frames.recording) {
      _frames.tick(
        () => frameRecord(
          t: s.runtime.time,
          frame: s.view.frame,
          dt: gameDt,
          wall: wall,
          presented: s.presenting,
          cameraAgent: s.runtime.camera.current?.agent,
          camera: camera,
        ),
      );
    }
  }

  void _traceLog(Session s) {
    // By position: the log's window drops lines once they are read.
    final log = s.runtime.log, lines = log.lines;
    final from = _logSeen - log.base;
    final first = !widget.debug.sampling
        ? lines.length
        : from < 0
        ? 0
        : from;
    for (var i = first; i < lines.length; i++) {
      final l = lines[i];
      final kind = '${l['type']}';
      // The high-volume kinds stay out of the trace as out of the F3 strip.
      if (_stripHidden.contains(kind)) continue;
      widget.debug.trace(
        (l['t'] as num?)?.toDouble() ?? 0,
        kind,
        '${l['text'] ?? l['file'] ?? l['name'] ?? l['what'] ?? ''}',
      );
    }
    _logSeen = log.end;
    log.trim(_trace?.eventsWritten ?? _logSeen);
  }
}
