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
      if (s.look?.shadows case final sh? when sh.timedFrames > 0) {
        widget.log?.call(
          'shadow pass CPU per frame: '
          '${(sh.timedUs / sh.timedFrames / 1000).toStringAsFixed(2)} ms '
          '(${sh.casters} casters)',
        );
        widget.log?.call(
          'shadow atlas layouts: ${sh.layouts.join(' → ')} (largest '
          '${sh.largestTiles} tiles, ${sh.largestTiles * 4} MB)',
        );
        widget.log?.call(
          'occlusion pass with the depth prepass: ${sh.mergedFrames} '
          'frames; apart: ${sh.mergeMisses}',
        );
        if (sh.retainedRecorded > 0) {
          widget.log?.call(
            'occlusion draws retained: ${sh.retainedRecorded} recorded, '
            '${sh.retainedReplayed} replayed',
          );
        }
        if (sh.mapsInstancedDraws + sh.gbufferInstancedDraws > 0) {
          widget.log?.call(
            'instanced: shadow maps ${sh.mapsInstancedDraws} draws of '
            '${sh.mapsInstances} instances, G-buffer '
            '${sh.gbufferInstancedDraws} draws of ${sh.gbufferInstances}',
          );
        }
      }
      widget.log?.call(
        'instanced colour pass: ${TtMeshInstancer.note}, '
        '${TtMeshInstancer.instance?.draws ?? 0} draws of '
        '${TtMeshInstancer.instance?.instances ?? 0} TtMesh instances; '
        'single: ${TtMeshInstancer.instance?.rejected}',
      );
      if (JointPool.enabled) {
        final p = JointPool.instance;
        widget.log?.call(
          'joint pool: ${p.claims} claims, ${p.directWrites} direct writes, '
          '${p.rowUploads} row uploads, ${p.overflows} overflows, '
          '${p.stale} stale, edge ${p.edge}',
        );
      }
      if (s.look?.glow case final g?
          when g.overPrepassFrames + g.ownDepthFrames > 0) {
        widget.log?.call(
          'glow mask over the depth prepass: ${g.overPrepassFrames} '
          'frames; with its own depth: ${g.ownDepthFrames}',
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
      if (s.look case final l? when l.timedFrames > 0) {
        widget.log?.call(
          'look update per frame (refresh, lights, solve, apply): '
          '${[for (final t in l.timing) (t / l.timedFrames / 1000).toStringAsFixed(2)].join(' / ')} ms',
        );
      }
      // A bounded run (--until) closes its window when done.
      if (until != null) {
        _trace?.close(s.runtime.log.toJsonLines());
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
          window: (_size.width, _size.height),
          // S2's pictures so far, the frames skipped for want of room, and
          // what the next picture waits for.
          s2: switch (s.s2) {
            final h? => {
              'shown': h.shown,
              'skipped': h.skipped,
              'waiting': h.waitingOn,
            },
            null => null,
          },
        );
      }
      t.maybeWriteEvents(s.runtime.time, s.runtime.log.lines);
    }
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
        () => lookFrameRecord(
          t: s.runtime.time,
          frame: s.view.frame,
          dt: gameDt,
          wall: wall,
          presented: s.presenting,
          cameraAgent: s.runtime.camera.current?.agent,
          camera: camera,
          viewProjection: camera?.getViewTransform(_screen(_size).size),
          look: s.look,
        ),
        checks: () => lookChecks(s.look),
      );
    }
  }

  void _traceLog(Session s) {
    final lines = s.runtime.log.lines;
    for (var i = _logSeen; i < lines.length; i++) {
      final l = lines[i];
      final kind = '${l['type']}';
      if (kind == 'sound') continue;
      widget.debug.trace(
        (l['t'] as num?)?.toDouble() ?? 0,
        kind,
        '${l['text'] ?? l['file'] ?? l['name'] ?? l['what'] ?? ''}',
      );
    }
    _logSeen = lines.length;
  }
}
