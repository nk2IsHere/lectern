// Stepping the sim: the isolate's pipelined frames, the drain before a
// request that reads the game, and the sim's timings.
part of 'session.dart';

extension _SessionStep on Session {
  /// Applies the frame requested ahead, if any (before a fast-forward or a
  /// request that reads the game: every snapshot is applied in order).
  Future<void> _drain() async {
    // A step in flight applies its frame and may ask for the next one:
    // wait for it, so no snapshot is applied out of order.
    for (var s = _stepping; s != null; s = _stepping) {
      await s;
    }
    // A switch whose sounds were due with the next step: skipped like a
    // held frame's (a fast-forward or close follows).
    _presentDue = false;
    final next = _next;
    if (next == null) return;
    _next = null;
    final f = await next;
    await view.applyArrived(f.core);
    // A held frame's bridge is skipped (a fast-forward or close follows;
    // the next update starts what plays then).
    if (f.draw case final d?) view.applyDraw(d);
  }

  /// One frame across isolates: the frame asked for last (pipelined) or now,
  /// applied as [step] applies one; pipelined, the next is asked for once the
  /// hosts synced, so its tick runs while this frame is drawn.
  Future<void> _stepIsolate(double dt) async {
    final sim = this.sim as IsolateSim;
    if (_presentDue) {
      // The step after a switch: the new host's first picture was painted
      // (its first draw can block for most of a second: textures, shadow
      // maps), so the game's sounds start now, with it on screen, as the
      // exe's blocking scene load starts them after the load. The game
      // doesn't tick in this step.
      _presentDue = false;
      final (after, draw) = await sim.present(drawRequest, trace: traceDraw);
      _log(
        'scene switch at ${runtime.time.toStringAsFixed(3)} s: '
        '${hosts.current?.sceneFile ?? 'no 3D scene'} on screen; the '
        "game's sounds start now",
      );
      if (pipelined) {
        (_next = sim.frame(dt, drawRequest, trace: traceDraw)).ignore();
        _nextAskedAt = PlanTrace.now;
      }
      view.applyDraw(draw);
      _timings(after.timings);
      _timings(draw.timings);
      trace = after.trace;
      return;
    }
    final stepAt = switches.nowUs;
    final traceAt = PlanTrace.on ? PlanTrace.now : 0;
    final wait = Stopwatch()..start();
    final painted = UiWork.paintMicros;
    // Taken before the wait: a failed frame is this step's to show, once.
    // Left in _next, a later drain (close, fast-forward) would await it
    // again, maybe from another error zone (a test's teardown), where Dart
    // reports it as uncaught and the await never ends.
    final next = _next;
    _next = null;
    // A plan that arrives now is recorded after this step asked for the next
    // plan (RecordHold).
    renderer?.holdRecords();
    final askedAt = next == null ? traceAt : _nextAskedAt;
    final f = await (next ?? sim.frame(dt, drawRequest, trace: traceDraw));
    final arrivedAt = PlanTrace.on ? PlanTrace.now : 0;
    // The UI isolate waited this long for the sim (idle, not its work); a
    // Flutter frame painted meanwhile is its own sections, not the wait.
    awaitedMs = wait.elapsedMicroseconds / 1000;
    onTiming?.call(
      'sim.wait',
      awaitedMs - (UiWork.paintMicros - painted) / 1000,
    );
    _dt = f.dt;
    if (view.slotArrival(f.core) case final w?) await w;
    final applySw = Stopwatch()..start();
    view.apply(f.core);
    onTiming?.call('view.apply', applySw.elapsedMicroseconds / 1000);
    onPhases?.call(f.core.phases);
    _timings(f.core.timings);
    // The frames that run while the hosts sync would otherwise list the
    // scene that the open predicts on the build isolate, ahead of the
    // switch's first plan.
    if (f.after == null) {
      // A switch's step awaits its hosts and draws before it asks for a plan.
      renderer?.releaseRecords();
      renderer?.switchAsked();
    }
    final held = Stopwatch()..start();
    if (episode) await syncHosts();
    onTiming?.call('syncHosts', held.elapsedMicroseconds / 1000);
    if (f.after == null) {
      final syncedAt = PlanTrace.on ? PlanTrace.now : 0;
      _switchAsked(
        'scene',
        hosts.current?.sceneFile ?? 'no 3D scene',
        fromUs: stepAt,
      );
      _log(
        'scene switch at ${runtime.time.toStringAsFixed(3)} s: '
        '${hosts.current?.sceneFile ?? 'no 3D scene'} shown after '
        "${held.elapsedMilliseconds} ms; the game's sounds start with the "
        'next step',
      );
      // Drawn now without the bridge (the game's sounds); `present` runs
      // them at the next step, once this picture was painted.
      final draw = await sim.draw(drawRequest);
      view.applyDraw(draw);
      _timings(draw.timings);
      final drawnAt = PlanTrace.on ? PlanTrace.now : 0;
      // S2's renderer warms the new scene in the hold too, after this draw
      // answer, which brings the scene's camera (RenderHost.warm).
      if (renderer case final s? when _args.prewarm) {
        if (hosts.current case final h?) await s.warm(h.sceneFile);
      }
      if (PlanTrace.on) {
        _log(
          'switch-step $traceAt asked $askedAt arrived $arrivedAt synced '
          '$syncedAt drawn $drawnAt warmed ${PlanTrace.now}',
        );
      }
      _holdDue = true;
      _coming.clear();
      _presentDue = true;
      return;
    }
    if (pipelined) {
      // Awaited by the next step; a sim crash before then must not be an
      // uncaught error (the zone would end the app): the step shows it.
      // Asked as soon as the hosts synced, so the sim's tick starts then.
      (_next = sim.frame(dt, drawRequest, trace: traceDraw)).ignore();
      _nextAskedAt = PlanTrace.now;
    }
    final (after, draw) = (f.after!, f.draw!);
    final drawSw = Stopwatch()..start();
    view.applyDraw(draw);
    onTiming?.call('view.applyDraw', drawSw.elapsedMicroseconds / 1000);
    _timings(after.timings);
    _timings(draw.timings);
    trace = after.trace;
  }

  /// The game's draw answers now (inline; the isolate's come with its
  /// frames).
  void _draw() {
    if (!sim.inline) return;
    final d = sim.draw(drawRequest) as DrawFrame;
    view.applyDraw(d);
    _timings(d.timings);
  }

  void _timings(List<(String, double)> ts) {
    final f = onTiming;
    if (f == null) return;
    for (final (k, ms) in ts) {
      f(k, ms);
    }
  }
}
