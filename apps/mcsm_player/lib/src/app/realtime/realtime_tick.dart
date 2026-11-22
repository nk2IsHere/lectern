part of 'realtime_mode.dart';

// The real-time tick's phases besides the sim step: the run's end report,
// the pads, the run trace, the automatic recorder and review, and the event
// lines for the panel. The tick itself, which awaits the sim and calls
// setState, stays in the state.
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
      if (_gaps.isNotEmpty) {
        final g = [..._gaps]..sort();
        String pct(double p) =>
            g[((g.length - 1) * p).round()].toStringAsFixed(1);
        widget.log?.call(
          'frame gaps: ${g.length} frames, median ${pct(0.5)} ms, p95 ${pct(0.95)} ms, '
          'max ${g.last.toStringAsFixed(1)} ms, >40 ms: ${g.where((x) => x > 40).length}',
        );
      }
      if (JointPool.enabled) {
        final p = JointPool.instance;
        widget.log?.call(
          'joint pool: ${p.claims} claims, ${p.directWrites} direct writes, '
          '${p.rowUploads} row uploads, ${p.overflows} overflows, '
          '${p.stale} stale, edge ${p.edge}',
        );
      }
      // The render targets held now (flutter_scene P18), largest first.
      final rt = Surface.debugMemoryReport().entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final total = rt.fold(0, (t, e) => t + e.value);
      widget.log?.call(
        'render targets: ${(total / 1048576).toStringAsFixed(0)} MB: '
        '${[for (final e in rt.take(24)) '${e.key} ${(e.value / 1048576).toStringAsFixed(1)}'].join('; ')}',
      );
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
      widget.log?.call(
        'paced frames (the last image re-presented): '
        '${s.shownScene.pacedFrameCount} of the shown scene',
      );
      if (_windowReader case final r?) {
        widget.log?.call(
          'catch: window surfaces taken ${r.taken}, missed ${r.missed}'
          '${r.note == null ? '' : ' (${r.note})'}',
        );
      }
      widget.log?.call(
        'held frames with a stale image: ${Surface.staleImages} '
        '(${Surface.allowStaleImages ? 'shown' : 'not shown'}): '
        '${[for (final MapEntry(:key, :value) in Surface.staleBySurface.entries) '$key ${value.$1}× (up to ${value.$2} frames old)'].join('; ')}',
      );
      widget.log?.call(
        'gpu write hazards (ring gate ${_PlayerAppState._ringGate ? 'on' : 'off'}): '
        '${GpuWriteHazards.total}'
        '${GpuWriteHazards.counts.isEmpty ? '' : ' ${GpuWriteHazards.counts}'}',
      );
      // A bounded run (--until) closes its window when done.
      if (until != null) {
        _trace?.close(s.runtime.log);
        final p = widget.debug.profiler;
        Future.wait([
          s.close(),
          if (p != null) p.close(),
          _frames.stop(),
        ]).whenComplete(() => exit(0));
      }
    }
  }

  void _readPads(Session s) {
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
      final r = pads.read();
      if (_padFeed.update(r) case final p?) {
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

  void _autoTools(Session s, Camera? camera, double gameDt, double wall) {
    if (_autoRecorded < widget.recordFrames.length &&
        !_frames.recording &&
        s.runtime.time >= widget.recordFrames[_autoRecorded].at) {
      _recordFrames(seconds: widget.recordFrames[_autoRecorded++].seconds);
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
    for (var i = from < 0 ? 0 : from; i < lines.length; i++) {
      final l = lines[i];
      final kind = '${l['type']}';
      if (kind == 'sound') continue;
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
