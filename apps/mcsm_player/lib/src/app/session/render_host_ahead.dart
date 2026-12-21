// The render host's background warm-ups, with their order, the listing and
// the making ready of a frame, the first-frame work and cooked data ahead,
// and the release of what closed scenes alone held.
part of 'render_host.dart';

/// How many listed draws may wait to be made ready before a background
/// warm-up lists more (_Ahead._aheadStep).
const _aheadListedMax = 1024;

/// The longest a background warm-up waits for the files of its next draw.
const _aheadReadWaitMs = 500;

/// The worker that decodes the headers of the meshes read ahead
/// (Assets.heads) for every render host. It ends after 30 s without a job.
final _meshHeads = JobPool(workers: 1);

final _mem = MemLog('ui', figures: _pcmFigures);

// alloc-cold: a diagnostics line now and then.
/// The decoded-audio cache (native) for the memory census.
String _pcmFigures() {
  final p = PcmCache.stats();
  return 'pcm ${p.bytes >> 20} MB (${p.entries} entries, ${p.hits} ready, '
      '${p.misses} late, ${p.waits} waits ${p.waitMs.toStringAsFixed(0)} ms, '
      '${p.dropped} dropped)';
}

extension _Ahead on RenderHost {
  /// One frame's background warm-up: the next agents listed on the build
  /// isolate when few draws wait, and some of the waiting draws made ready.
  void _aheadStep() {
    _statesStep();
    _letPredictionFirst();
    final scene = _ahead, r = _remote;
    if (scene == null || r == null) return;
    // A switch's first frames make their own new draws ready; listing and
    // reading ahead meanwhile only lengthens them (and the group's
    // collections).
    if (!_switchedAt.isRunning ||
        _switchedAt.elapsedMilliseconds < RenderHost._quietMs) {
      return;
    }
    // The build isolate lists the next chunk while the UI makes the last
    // ones ready, until a few frames' worth wait: one after the other they
    // took twice as long (the menu's 17,209 draws, ~6 s while the pause
    // menu shows, too late for its switch on a loaded machine).
    if (!_aheadListed &&
        !_aheadListing &&
        _aheadDraws.length < _aheadListedMax) {
      _aheadListing = true;
      r
          .warmNext(scene, RenderHost._aheadListMs * _aheadScale)
          .then(
            (got) {
              _aheadListing = false;
              if (_ahead != scene) return;
              _aheadDraws.addAll(got.$1);
              _aheadCount += got.$1.length;
              _aheadListed = got.$2;
              runner.computesAhead(got.$3);
            },
            onError: (Object e) {
              _aheadListing = false;
              _once('background warm-up failed: $e');
              if (_ahead == scene) _endAhead(scene, 'failed');
            },
          );
    }
    if (_aheadPreparing) return;
    if (_aheadDraws.isEmpty) {
      if (_aheadListed && !_aheadListing) _endAhead(scene, 'ready');
      return;
    }
    // The files of the next draws are read off the UI thread, and a draw is
    // made ready once its own are read. A draw left waiting past
    // [_aheadReadWaitMs] reads them itself.
    var take = math.min(assets.readAhead(_aheadDraws.take(256)), 64);
    if (take == 0) {
      if (!_aheadReadWait.isRunning) _aheadReadWait.start();
      if (_aheadReadWait.elapsedMilliseconds < _aheadReadWaitMs) return;
      take = 1;
    }
    _aheadReadWait
      ..stop()
      ..reset();
    _aheadPreparing = true;
    final sw = Stopwatch()..start();
    // A copy: the list changes while the prepare awaits its shaders.
    final key = scene.toLowerCase();
    final predicted = _heldOf(key) != null && !_open.contains(key);
    // An open scene never shown yet has no bit until a release asks
    // (Assets.warmFor finds none and its loads would be the shown one's).
    if (!predicted) _bit(key);
    runner
        .prepareSome(
          _aheadDraws.take(take).toList(),
          RenderHost._aheadPrepareMs * _aheadScale,
          tag: predicted ? key : null,
          // An open scene warmed under another shown one (Ep205's control
          // center added under the montage) owns its loads: the montage's
          // close let go of Petra's mouths before they were drawn, and her
          // face showed holes as each one loaded again.
          owner: predicted ? null : key,
        )
        .then(
          (n) {
            _aheadPreparing = false;
            onTiming?.call(
              'render.aheadPrepare',
              sw.elapsedMicroseconds / 1000,
            );
            if (_ahead == scene) _aheadDraws.removeRange(0, n);
          },
          onError: (Object e) {
            _aheadPreparing = false;
            _once('background prepare failed: $e');
          },
        );
  }

  /// The first-frame work of the draws made ready ahead (FrameRunner
  /// .warmSome: their pulled forms and pipeline states, newest first), with
  /// the background warm-ups' budget, half of it while a warm-up still
  /// lists or makes draws ready (a coming scene's readiness for its switch
  /// goes first), after the same quiet after a switch.
  void _statesStep() {
    _cookedStep();
    if (runner.statesWaiting == 0) return;
    if (!_switchedAt.isRunning ||
        _switchedAt.elapsedMilliseconds < RenderHost._quietMs) {
      return;
    }
    final warming = _aheadDraws.isNotEmpty || (_ahead != null && !_aheadListed);
    final budget = RenderHost._aheadPrepareMs * _aheadScale;
    runner
        .warmSome(warming ? budget / 2 : budget)
        .then(
          (_) {},
          onError: (Object e) {
            _once('first-frame work ahead failed: $e');
            runner.forgetStates();
          },
        );
  }

  /// A step a frame of reading the held prediction's cooked data ahead
  /// (FrameRunner.cookedAhead: its pools and arrays, a scene's first
  /// frame's largest reads), the next held one's once it is read whole,
  /// else the background warm-up's scene's,
  /// alongside its listing and after the same quiet after a switch.
  void _cookedStep() {
    if (!_switchedAt.isRunning ||
        _switchedAt.elapsedMilliseconds < RenderHost._quietMs) {
      return;
    }
    String? scene;
    for (final p in _held) {
      if (!_cookedDone.contains(p.key)) {
        scene = p.scene;
        break;
      }
    }
    scene ??= _ahead;
    if (scene == null) return;
    final key = scene.toLowerCase();
    runner
        .cookedAhead(scene, budgetMs: RenderHost._aheadPrepareMs * _aheadScale)
        .then(
          (done) {
            if (done && _heldOf(key) != null) _cookedDone.add(key);
          },
          onError: (Object e) {
            _once('cooked data ahead failed: $e');
            _cookedDone.add(key);
          },
        );
  }

  /// The UI isolate's memory census line, when one is due (MCSM_MEM_LOG).
  void _memStep() {
    if (!_mem.due) return;
    _log(
      _mem.line(
        '${_mem.process}; ${runner.census}; open '
        '$_open, held ${[for (final p in _held) '${p.key}${p.kept ? ' kept' : ''}']}, named ${_named.length}, aheadDone '
        '${_aheadDone.length}, switched ${_switched.length}',
      ),
    );
  }

  /// What closed scenes alone held let go ([RunnerRelease.release]) once
  /// [RenderHost._graceMs] passed since the latest close and the open
  /// scenes' warm-ups are done (or [RenderHost._graceMaxMs] passed).
  void _releaseStep() {
    final since = _releaseSince;
    if (since == null) return;
    final ms = _closedAt.elapsedMilliseconds;
    if (ms < RenderHost._graceMs) return;
    final warming = _ahead != null || _aheadWaiting.isNotEmpty;
    if (warming && ms < RenderHost._graceMaxMs) return;
    _releaseSince = null;
    _closedAt
      ..stop()
      ..reset();
    final sw = Stopwatch()..start();
    final keep = _keptScenes();
    final line = runner.release(
      since,
      held: _held.firstOrNull?.key,
      keepOwners: keep,
    );
    // A cooked scene let go is read again.
    _cookedDone.clear();
    // A scene whose loads went is a new scene again: opened again, its
    // switch's hold makes it ready whole, as its first open did (the
    // builder lists its agents anew, FramePlanMaker._agentsChanged).
    _switched.removeWhere((s) => _bit(s) & keep == 0);
    _aheadDone.removeWhere((s) => _bit(s) & keep == 0);
    _log(
      'released after a close: $line in '
      '${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms',
    );
    // The C heap's pages that the closed scenes' loads freed, off the UI
    // thread.
    unawaited(Isolate.run(returnFreeMemory));
  }

  // alloc-cold: once per release.
  /// The scenes whose loads a release keeps, a bit each: the open ones, the
  /// held and waiting predictions, and every scene [predict] named whose
  /// reason holds (its source still open, or a source-less one named
  /// within [RenderHost._forgetMs]): a scene the open ones lead to again,
  /// as the recap's second Beacon Town, finds what it had.
  int _keptScenes() {
    var m = 1 << RenderHost._sharedBit;
    for (final s in _open) {
      m |= _bit(s);
    }
    for (final p in _held) {
      m |= _bit(p.key);
    }
    for (final w in _wanted) {
      m |= _bit(w.key);
    }
    final now = _clock.elapsedMilliseconds;
    _named.removeWhere((scene, n) {
      final (source, at) = n;
      final holds = source == null
          ? now - at < RenderHost._forgetMs
          : view.active.any((a) => a.name.toLowerCase() == source);
      if (holds) m |= _bit(scene);
      return !holds;
    });
    return m;
  }
}
