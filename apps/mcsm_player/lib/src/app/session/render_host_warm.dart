// The render host's warm-up at a scene switch: what a scene's agents could
// draw, listed on the build isolate in chunks while the UI makes the chunk
// before ready (RenderHost.warm).
part of 'render_host.dart';

/// The form in which the frames draw [d], as far as its program tells. Those
/// with the air of a look are recorded, its other solid ones are pulled. The
/// states of the other form would take as long to make.
WarmForms _warmFormsOf(DrawPlan d) {
  if (takesAir(d.pixel)) return WarmForms.recorded;
  final lit = d.pixel?.startsWith('mesh/mesh_lit') ?? false;
  return lit && !d.state.blends.first.enabled
      ? WarmForms.pulled
      : WarmForms.both;
}

extension _SwitchWarm on RenderHost {
  /// The longest that a switch waits for the pipeline states of the scene's
  /// look. The frames make the rest.
  static const _lookStatesMax = Duration(seconds: 6);

  Future<void> _warm(String scene) async {
    final sw = Stopwatch()..start();
    final key = scene.toLowerCase();
    final states = LookStates.shared..playing = true;
    if (states.busy) {
      await states.ready(LookInputs.nameOf(key), limit: _lookStatesMax);
    }
    if (firstFrameFirst) {
      // The scene's first plan alone is made ready before its record
      // ([_readyFirst]); every draw of its agents follows in the background
      // warm-up, which the first plans then need not list.
      _firstPending = true;
      if (_remote case final r?) {
        r.markSeen(scene);
      } else {
        _maker?.markSeen(scene);
      }
      _queue(scene, first: true);
      onTiming?.call('load.warm', sw.elapsedMicroseconds / 1000);
      _log('warm-up $scene: its first plan first; the rest after its switch');
      return;
    }
    // The hidden agents' first-frame reads go in this hold, before the
    // scene's first plan, not in the frame a cut shows them. A listing in
    // the hold goes first on the build isolate ([_warmInChunks]).
    if (_remote == null) {
      if (_maker?.readHidden(scene) case final line?) _log(line);
    }
    // Made ready whole before its open ([predict]), or shown before (a
    // recap's scene again): what its agents as the game set them up draw
    // beyond that is made ready after the switch, in the background, and
    // by each frame for the agents it draws first, as at a cut.
    final ready = _predictReady.remove(key), again = !_switched.add(key);
    final predicted = _predictedOnce.remove(key);
    if (_ahead?.toLowerCase() != key && (ready || again)) {
      _remote?.readHidden(scene);
      _queue(scene, first: true);
      onTiming?.call('load.warm', sw.elapsedMicroseconds / 1000);
      _log(
        'warm-up $scene: made ready before its '
        '${ready ? 'open' : 'last switch'}; the rest after it',
      );
      return;
    }
    // A scene shown once is ready: no background warm-up when it is
    // added again or hidden behind the next one.
    _aheadDone.add(key);
    // A background warm-up of the scene: what it listed and did not make
    // ready yet goes first; the listing goes on from where it was.
    final early = <DrawPlan>[];
    if (_ahead?.toLowerCase() == scene.toLowerCase()) {
      while (_aheadListing || _aheadPreparing) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      early.addAll(_aheadDraws);
      _endAhead(scene, 'left to its switch');
    }
    // A listing ahead set aside for the next prediction
    // ([_letPredictionFirst]: the key art's, as the game opened it): its
    // draws not made ready yet go first, and the build isolate goes on
    // past the agents it listed (FramePlanMaker.warmNext).
    if (_setAside.remove(key) case (final draws, _, _)) early.addAll(draws);
    if (_remote case final r?) {
      await _warmInChunks(r, scene, early, sw);
      // Listed ahead in part, as the slice gave its agents: the rest of
      // its draws as the game set them up are listed after the switch, as
      // after a listing ahead made whole.
      if (predicted) _queue(scene, first: true);
      return;
    }
    final List<DrawPlan> draws;
    try {
      draws = [...early, ..._maker!.sceneDraws(scene).$1];
    } catch (e, st) {
      _once('scene warm-up failed: $e\n$st');
      return;
    }
    await _prepareAll(draws, sw, scene, listed: sw.elapsedMicroseconds / 1000);
  }

  /// The build isolate's listing for a [warm] in chunks of about this many
  /// milliseconds: the UI makes one chunk ready while the next is listed.
  static const _warmChunkMs = 30.0;

  /// The chunks of the agents that a [warm]'s listing left out, in
  /// milliseconds of the build isolate's time. The build isolate sends them
  /// without waiting for the UI. The hold then waits for the making ready
  /// of the last chunk alone.
  static const _restChunkMs = 10.0;

  /// [warm] with the build isolate. It lists [scene]'s draws a chunk at a
  /// time (FramePlanMaker.warmNext, going on from a background warm-up's
  /// place), then the agents that listing left out
  /// (FramePlanMaker.sceneDraws, which the build isolate sends chunk after
  /// chunk), while the UI makes the chunks before ready.
  /// The build isolate then runs the hidden agents' reads
  /// (FramePlanMaker.readHidden) while the UI makes the last chunks ready.
  Future<void> _warmInChunks(
    BuildIsolate r,
    String scene,
    List<DrawPlan> early,
    Stopwatch sw,
  ) async {
    var count = 0, errors = 0;
    var loadMs = 0.0, pipelineMs = 0.0, textureMs = 0.0;
    Future<void> ready = Future.value();
    void prepare(List<DrawPlan> draws) {
      if (draws.isEmpty) return;
      count += draws.length;
      // Their files read while the chunks before are made ready.
      assets.readAhead(draws);
      ready = ready.then((_) async {
        try {
          await runner.prepare(draws);
        } catch (e) {
          _once('prepare failed: $e');
        }
        loadMs += runner.lastPrepareLoadMs;
        pipelineMs += runner.lastPreparePipelineMs;
        textureMs += runner.lastPrepareTextureMs;
        errors += runner.lastPrepareErrors;
      });
    }

    var listed = 0.0;
    try {
      prepare(early);
      for (var done = false; !done;) {
        final at = sw.elapsedMicroseconds;
        final (draws, finished, cs) = await r.warmNext(scene, _warmChunkMs);
        listed += (sw.elapsedMicroseconds - at) / 1000;
        prepare(draws);
        // In the hold: the scene's first frame would make them.
        ready = ready.then((_) => runner.readyComputes(cs));
        done = finished;
      }
      final at = sw.elapsedMicroseconds;
      await r.sceneDraws(scene, _restChunkMs, prepare);
      listed += (sw.elapsedMicroseconds - at) / 1000;
    } catch (e, st) {
      _once('scene warm-up failed: $e\n$st');
    }
    r.readHidden(scene);
    await ready;
    assets.forgetAhead();
    final ms = sw.elapsedMicroseconds / 1000;
    onTiming?.call('load.warm', ms);
    String f(double v) => v.toStringAsFixed(1);
    _log(
      'warm-up $scene: $count draws, ${f(ms)} ms (listing ${f(listed)} '
      'in chunks while the last made ready, loads ${f(loadMs)}, pipelines '
      '${f(pipelineMs)}, textures ${f(textureMs)}, $errors draws left to '
      'their frame)',
    );
  }

  /// [warm]'s making ready of [draws], logged with the time [listed] took.
  Future<void> _prepareAll(
    List<DrawPlan> draws,
    Stopwatch sw,
    String scene, {
    required double listed,
  }) async {
    try {
      await runner.prepare(draws);
    } catch (e) {
      _once('prepare failed: $e');
    }
    final ms = sw.elapsedMicroseconds / 1000;
    onTiming?.call('load.warm', ms);
    String f(double v) => v.toStringAsFixed(1);
    _log(
      'warm-up $scene: ${draws.length} draws, ${f(ms)} ms (listing '
      '${f(listed)}, loads ${f(runner.lastPrepareLoadMs)}, pipelines '
      '${f(runner.lastPreparePipelineMs)}, failed pipelines '
      '${f(runner.lastPrepareFailedMs)}, layouts '
      '${f(runner.lastPrepareLayoutMs)}, textures '
      '${f(runner.lastPrepareTextureMs)}, ${runner.lastPrepareErrors} draws '
      'left to their frame)',
    );
  }
}
