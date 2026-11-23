// The render host's predictions: the held one taken, given back, the next
// one, whether its reason holds, and the order of the background warm-ups.
part of 'render_host.dart';

/// How many listed draws may wait to be made ready before a background
/// warm-up lists more (_Ahead._aheadStep).
const _aheadListedMax = 1024;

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
  /// The held prediction waiting behind a background warm-up of an open
  /// scene (the menu's own 17,209 draws listed again after its switch)
  /// goes first: the open scene's draws are made ready by its frames
  /// meanwhile, the coming scene's by nothing else.
  void _letPredictionFirst() {
    final p = _slot, a = _ahead;
    if (p == null || a == null || _aheadListing || _aheadPreparing) return;
    final key = a.toLowerCase();
    if (key == p.key || !_aheadWaiting.contains(p.key)) return;
    _setAside[key] = (List.of(_aheadDraws), _aheadListed, _aheadCount);
    _ahead = null;
    _aheadDraws.clear();
    _aheadWaiting
      ..remove(p.key)
      ..insert(0, key);
    _queue(p.scene);
  }

  void _take(Prediction p) {
    _slot = p;
    _predictedOnce.add(p.key);
    // Its draws' loads are its own (Assets.tag).
    _bit(p.key);
    onPredicted?.call(p.scene);
    _queue(p.scene);
  }

  /// [p]'s loads given back (Assets.forget) and its warm-up stopped.
  void _giveBack(Prediction p, String why) {
    final key = p.key;
    var where = '';
    if (_ahead?.toLowerCase() == key) {
      where =
          ' after ${_aheadClock.elapsedMilliseconds} ms, $_aheadCount draws '
          'listed${_aheadListed ? ' whole' : ''}, ${_aheadDraws.length} not '
          'made ready';
      _ahead = null;
      _aheadListing = _aheadPreparing = false;
      _aheadDraws.clear();
      runner.assets.forgetAhead();
    }
    _aheadWaiting.remove(key);
    _predictReady.remove(key);
    _predictedOnce.remove(key);
    _remote?.forgetAhead(key);
    final n = runner.assets.forget(key);
    runner.forgetStates();
    final pipelines = runner.forgetCooked(p.scene);
    if (identical(_slot, p)) _slot = null;
    _log(
      'ahead ${p.scene} given back ($why$where): $n textures and meshes, '
      '$pipelines pipelines',
    );
    if (_ahead == null && _aheadWaiting.isNotEmpty) {
      _queue(_aheadWaiting.removeAt(0));
    }
  }

  /// The next wanted prediction whose reason holds, into the empty slot.
  void _next() {
    while (_slot == null && _wanted.isNotEmpty) {
      final p = _wanted.removeAt(0);
      if (_holds(p) && !_open.contains(p.key)) _take(p);
    }
  }

  /// Whether [p]'s source is still open (and shown, for a script's).
  bool _holds(Prediction p) {
    final src = p.source;
    if (src == null) return true;
    for (final s in view.active) {
      if (s.name.toLowerCase() == src) return !p.shown || !s.hidden;
    }
    return false;
  }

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
    _aheadPreparing = true;
    // The files of the draws the next frames make ready, read meanwhile.
    if (_aheadDraws.length > 64) {
      runner.assets.readAhead(_aheadDraws.skip(64).take(192));
    }
    final sw = Stopwatch()..start();
    // A copy: the list changes while the prepare awaits its shaders.
    final key = scene.toLowerCase();
    final predicted = _slot?.key == key && !_open.contains(key);
    // An open scene never shown yet has no bit until a release asks
    // (Assets.warmFor finds none and its loads would be the shown one's).
    if (!predicted) _bit(key);
    runner
        .prepareSome(
          _aheadDraws.take(64).toList(),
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
  /// frame's largest reads), else the background warm-up's scene's,
  /// alongside its listing and after the same quiet after a switch.
  void _cookedStep() {
    if (!_switchedAt.isRunning ||
        _switchedAt.elapsedMilliseconds < RenderHost._quietMs) {
      return;
    }
    final scene = _slot?.scene ?? _ahead;
    if (scene == null) return;
    runner.cookedAhead(scene).catchError((Object e) {
      _once('cooked data ahead failed: $e');
      return true;
    });
  }

  /// The UI isolate's memory census line, when one is due (MCSM_MEM_LOG).
  void _memStep() {
    if (!_mem.due) return;
    _log(
      _mem.line(
        '${_mem.process}; ${runner.census}; open '
        '$_open, held ${_slot?.key}, named ${_named.length}, aheadDone '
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
    final line = runner.release(since, held: _slot?.key, keepOwners: keep);
    // A scene whose loads went is a new scene again: opened again, its
    // switch's hold makes it ready whole, as its first open did (the
    // builder lists its agents anew, FramePlanMaker._agentsChanged).
    _switched.removeWhere((s) => _bit(s) & keep == 0);
    _aheadDone.removeWhere((s) => _bit(s) & keep == 0);
    _log(
      'released after a close: $line in '
      '${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms',
    );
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
    if (_slot case final p?) m |= _bit(p.key);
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
