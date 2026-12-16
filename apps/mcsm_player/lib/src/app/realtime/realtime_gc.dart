// The GC pacing of real-time play and its idle points.
part of 'realtime_mode.dart';

extension _RealtimeGc on _PlayerAppState {
  GcPacing _newGc() => GcPacing(
    enabled: widget.gcPaced,
    pressure: () => GpuMemory.totalBytes,
    collect: widget.gcIdle != null && prismarineGcIdleSupported
        ? prismarineGcIdle
        : null,
    // A frame's end is no idle point while its step awaits the sim's frame.
    // The step then applies that frame and asks for the next plan. A
    // collection there delays both.
    busy: () => _busy || (widget.session.renderer?.awaitingRecord ?? false),
    othersBusy: _othersBusy,
    frameMicros: _PlayerAppState._frameMicros(),
    idleMinBytes: (widget.gcIdle?.$1 ?? 0) << 20,
    idleMaxBytes: (widget.gcIdle?.$2 ?? 0) << 20,
    onIdle: (ran, ms, budgetMs) {
      // A collection at an idle point is UI work that no tick counts.
      UiWork.add(ms);
      _section('gc.idle', ms);
      _section('gc.idleBudget', budgetMs);
      if (ran & 4 != 0) _section('count.gc.finalize', 1);
    },
    oldSpace: prismarineOldSpaceSupported ? prismarineOldSpace : null,
    heap: prismarineOldSpaceSupported ? prismarineHeap : null,
    compactGrowthBytes: switch (widget.gcCompact) {
      final mb? => mb << 20,
      null => null,
    },
    evacuate: widget.gcRounds != null && prismarineEvacuateSupported
        ? prismarineEvacuate
        : null,
    roundBytes: (widget.gcRounds?.$1 ?? 16) << 20,
    roundLivePercent: widget.gcRounds?.$2 ?? 95,
    // A round comes at every few idle points: its time goes to the profile,
    // not to the log.
    onRound: (moved, freed, ms) => _section('gc.round', ms),
    onCompact: (ms, before, after) {
      _section('gc.compact', ms);
      widget.log?.call(
        'old space compacted at a switch: ${ms.toStringAsFixed(0)} ms, '
        'capacity ${before >> 20} → ${after >> 20} MB, '
        '${switch (_gc.lastPremarkAge) {
          final s? => 'marked from ${s.toStringAsFixed(1)} s before',
          null => 'marked in the hold',
        }}',
      );
    },
  );

  /// Returns true while the sim's tick or the build isolate's plan runs. A
  /// collection stops both.
  bool _othersBusy() {
    final s = widget.session;
    return s.simBusy || (s.renderer?.building ?? false);
  }

  /// The moment that the sim or the build isolate answers is an idle point
  /// when the other one is done too and no step runs. A step awaits the
  /// sim's frame. A collection there would delay it.
  void _othersDone() {
    if (!_busy && !_othersBusy()) _gc.idlePoint();
  }

  /// Sets the idle points of [s]. They are each record of a plan and each
  /// answer of the sim or the build isolate while the other one is done.
  void _wireGc(Session s) {
    final done = _othersDone;
    s.renderer
      ?..onRecorded = _gc.idlePoint
      ..onBuilt = done;
    s.onSimIdle = done;
  }
}
