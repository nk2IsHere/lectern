// The render host's prediction slots, with a prediction taken, given back or
// kept past its reason, the next one, the scheduled scenes beyond the
// horizon and the memory that sets the slots and the horizon (the streaming
// spec in docs/superpowers/specs, "Memory budget").
part of 'render_host.dart';

extension _Predict on RenderHost {
  /// Two slots once memory has been to spare for [RenderHost._roomSettledMs],
  /// else one. A machine whose readings flip between room and short each
  /// second (the Mac in swap) keeps one slot.
  int get _slots {
    if (!_room.deep) {
      _roomFor
        ..stop()
        ..reset();
      return 1;
    }
    if (!_roomFor.isRunning) _roomFor.start();
    return _roomFor.elapsedMilliseconds >= RenderHost._roomSettledMs ? 2 : 1;
  }

  /// The seconds of game time ahead within which a scheduled scene is
  /// predicted. They are 60 with memory to spare, 15 when short and none
  /// when the OS reports memory critically short.
  double get _horizon {
    if (_room.deep) return 60;
    return _memory?.critical ?? false ? double.negativeInfinity : 15;
  }

  /// True while a menu's prediction is held, such as a new game's first
  /// scene while the menu shows or the menu while the pause menu is up.
  bool get _menuHeld {
    for (final p in _held) {
      if (!p.kept && p.rank >= 4) return true;
    }
    return false;
  }

  Prediction? _heldOf(String key) {
    for (final p in _held) {
      if (p.key == key) return p;
    }
    return null;
  }

  void _predict(String named, int rank, String? source, bool shown, double at) {
    // The manifest's name: the host's and the cooked scene's files go by it.
    final scene = view.slice.sceneEntry(named)?.name ?? named;
    final key = scene.toLowerCase();
    if (!_paced || _remote == null) return;
    // Named, whether or not it is made ready again (one seen before lists
    // no draws): its loads stay through releases while its reason holds.
    _named[key] = (source, _clock.elapsedMilliseconds);
    if (_aheadDone.contains(key) || _open.contains(key)) return;
    if (_heldOf(key) case final h?) {
      if (at < h.at) h.at = at;
      // Held past its reason and named again, as the key art from the pause
      // menu and then from the episode's end. The new reason holds it.
      if (h.kept) {
        h
          ..kept = false
          ..rank = rank
          ..source = source
          ..shown = shown
          ..goneAt = null;
        _log('ahead $scene named again while kept');
      }
      _held.sort(Prediction.order);
      return;
    }
    final p = Prediction(scene, rank, source, shown: shown, at: at);
    _wanted.removeWhere((w) {
      if (w.key != key) return false;
      if (w.at < p.at) p.at = w.at;
      return true;
    });
    if (_held.length < _slots) {
      _take(p);
      return;
    }
    // A prediction kept past its reason keeps its slot while another is
    // held for a reason, and the new one competes with the weakest of those.
    // That one stays when it ranks higher, as high and made ready already
    // or needed sooner, or when the new one follows from a held one (a new
    // game's first scenes from the menu, which its preload names while the
    // menu is still being made ready: they open after it).
    var weak = _held.last;
    for (final h in _held) {
      if (!h.kept) weak = h;
    }
    if (!weak.kept &&
        (weak.rank > rank ||
            weak.rank == rank &&
                (_predictReady.contains(weak.key) || weak.at < p.at) ||
            _heldOf(p.source ?? '') != null)) {
      _wanted
        ..add(p)
        ..sort(Prediction.order);
      return;
    }
    _giveBack(weak, 'replaced by $scene');
    if (!weak.kept) _wanted.insert(0, weak);
    _take(p);
  }

  void _schedule(String named, double at, String? source) {
    final scene = view.slice.sceneEntry(named)?.name ?? named;
    final key = scene.toLowerCase();
    if (!_paced || _remote == null || _open.contains(key)) return;
    // A need already past is a visit before, and the scene comes again.
    bool sooner(Prediction p) => at < p.at || p.at < view.clock;
    if (_heldOf(key) case final h?) {
      if (sooner(h)) h.at = at;
      _held.sort(Prediction.order);
      return;
    }
    for (final w in _wanted) {
      if (w.key != key) continue;
      if (sooner(w)) w.at = at;
      _wanted.sort(Prediction.order);
      return;
    }
    if (at - view.clock > _horizon) {
      _later[key] = (scene: scene, at: at, source: source);
      return;
    }
    _later.remove(key);
    _predict(scene, 3, source, false, at);
  }

  /// Checks the held predictions against the scenes [active] now. One that
  /// opened is kept, one whose reason went lapses and is kept past its
  /// reason while memory is to spare, and past the slots the weakest lapse.
  /// Then scheduled scenes come within the horizon and the free slots take
  /// the best waiting ones.
  void _dropPredictions(Set<String> active) {
    final slots = _slots;
    var resort = false;
    for (var i = _held.length - 1; i >= 0; i--) {
      if (i >= _held.length) continue;
      final p = _held[i];
      if (active.contains(p.key)) {
        assets.keep(p.key);
        _held.removeAt(i);
      } else if (p.kept) {
        if (slots < 2) _giveBack(p, 'memory short: ${_room.why}');
      } else if (_lapsed(p) case final why?) {
        if (slots < 2) {
          _giveBack(p, why);
        } else {
          p.kept = resort = true;
          _log('ahead ${p.scene} kept past its reason ($why): ${_room.why}');
        }
      } else if (p.source == null &&
          (p.readyAt?.elapsedMilliseconds ?? 0) > RenderHost._forgetMs) {
        _giveBack(p, 'not opened');
      }
    }
    if (resort) _held.sort(Prediction.order);
    while (_held.length > slots) {
      _giveBack(_held.last, 'memory short: ${_room.why}');
    }
    // A waiting prediction goes once its scene opened, or its source has
    // been gone [_sourceGoneS] (a menu's script predicts a new game the
    // frame before the menu's scene opens).
    _wanted.removeWhere((w) {
      if (active.contains(w.key)) return true;
      if (_holds(w)) {
        w.goneAt = null;
        return false;
      }
      final gone = w.goneAt ??= view.clock;
      return view.clock - gone > RenderHost._sourceGoneS;
    });
    if (_later.isNotEmpty) _laterStep(active);
    _next();
  }

  /// Returns why [p] lapsed, its source gone for [RenderHost._sourceGoneS],
  /// or null while it holds. A need time that passed is no reason. It is
  /// the rest of the dialog that ran at the `ScenePreload`, and Ep202's
  /// wonderland forest opened 32 s after its time.
  String? _lapsed(Prediction p) {
    if (_holds(p)) {
      p.goneAt = null;
      return null;
    }
    final gone = p.goneAt ??= view.clock;
    return view.clock - gone > RenderHost._sourceGoneS
        ? 'its reason went'
        : null;
  }

  // alloc-cold: a scene scheduled beyond the horizon, now and then.
  void _laterStep(Set<String> active) {
    final now = view.clock, horizon = _horizon;
    final due = <({String scene, double at, String? source})>[];
    _later.removeWhere((key, e) {
      if (active.contains(key) || now - e.at > RenderHost._unusedS) {
        return true;
      }
      if (e.at - now > horizon) return false;
      due.add(e);
      return true;
    });
    for (final e in due) {
      _predict(e.scene, 3, e.source, false, e.at);
    }
  }

  /// The held prediction waiting behind a background warm-up of an open
  /// scene (the menu's own 17,209 draws listed again after its switch)
  /// goes first: the open scene's draws are made ready by its frames
  /// meanwhile, the coming scene's by nothing else.
  void _letPredictionFirst() {
    final a = _ahead;
    if (a == null || _aheadListing || _aheadPreparing) return;
    final key = a.toLowerCase();
    if (_heldOf(key) != null) return;
    Prediction? p;
    for (final h in _held) {
      if (!h.kept && _aheadWaiting.contains(h.key)) {
        p = h;
        break;
      }
    }
    if (p == null) return;
    _setAside[key] = (List.of(_aheadDraws), _aheadListed, _aheadCount);
    _ahead = null;
    _aheadDraws.clear();
    _aheadWaiting
      ..remove(p.key)
      ..insert(0, key);
    _queue(p.scene);
  }

  void _take(Prediction p) {
    _held
      ..add(p)
      ..sort(Prediction.order);
    _predictedOnce.add(p.key);
    // Its draws' loads are its own (Assets.tag).
    _bit(p.key);
    onPredicted?.call(p.scene);
    LookStates.shared.first([LookInputs.nameOf(p.key)]);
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
      assets.forgetAhead();
    }
    _aheadWaiting.remove(key);
    _predictReady.remove(key);
    _predictedOnce.remove(key);
    _cookedDone.remove(key);
    _remote?.forgetAhead(key);
    final n = assets.forget(key);
    runner.forgetStates();
    final pipelines = runner.forgetCooked(p.scene);
    _held.remove(p);
    _log(
      'ahead ${p.scene} given back ($why$where): $n textures and meshes, '
      '$pipelines pipelines',
    );
    if (_ahead == null && _aheadWaiting.isNotEmpty) {
      _queue(_aheadWaiting.removeAt(0));
    }
  }

  /// The next wanted predictions whose reason holds, into the free slots.
  void _next() {
    while (_wanted.isNotEmpty && _held.length < _slots) {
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
}
