part of 'bridge.dart';

extension _BridgeSources on AudioBridge {
  void _updateEmitter(_Emitter e, double now) {
    _readLive(e);
    if (!e.snapshot && rt.engine.rules.soundFrame) _madeAgain(e, now);
    // The keys as constant strings, whose hashes are kept (perf: four
    // strings made and hashed per emitter a frame).
    final snap = e.snapshot;
    _readEmitterKeys(e);
    final name = e.keyName;
    // The same value object stringifies the same (a Symbol map, once per
    // change rather than per frame).
    final sym = identical(name, e.nameValue) ? e.name! : '$name';
    e.nameValue = name;
    final play = e.live && e.keyPlay;
    final looping = snap || e.keyLooping;
    final volume = e.keyVolume ?? 1;
    // Minecraft2.exe asks for every emitter's setup and play as its agent
    // is set up, Play or not, so it takes its turn in the play list there.
    if (rt.engine.rules.soundFrame && !e.snapshot) {
      _frame.setUp(e, e.live);
    }
    final dirty3 = e.first || sym != e.name;
    final dirty2 = dirty3 || play != e.play || looping != e.looping;
    e
      ..first = false
      ..name = sym
      ..play = play
      ..looping = looping;
    if (dirty3) _stopEmitter(e, now);
    if (dirty2) {
      if (looping || !play) _stopEmitter(e, now);
      // Minecraft2.exe plays an event emitter when its turn in the play list
      // comes ([_SoundFrame.emitterTurn]).
      if (play && !e.snapshot && rt.engine.rules.soundFrame) {
        _frame.request(e, play: true);
      } else if (play) {
        _startEmitter(e, name, now);
      }
    }
    // The instance controller is bound to the agent's scene: its channels
    // pause below time scale 0.01; snapshots never pause (see
    // formats/telltale/sound-runtime.md, "Pause").
    final paused = _timeScale(e.liveScene) < 0.01;
    if (paused != e.paused) {
      e.paused = paused;
      for (final ch in e.instances) {
        if (!ch.snapshot) _setPaused(ch, paused, now);
      }
    }
    if (rt.engine.rules.soundFrame && !e.snapshot) {
      // A changed volume or parameter is a request too: its values go out
      // at its turn (formats/s2/sound-frame.md, "The module play lists").
      if (_emitterChanged(e, volume)) _frame.request(e);
      for (final ch in e.instances) {
        _spatial(ch, e.reg?.$1 ?? e.agent, now);
      }
    } else {
      _emitterValues(e, volume, now);
    }
  }

  /// [e]'s event name, play, looping and volume keys into its fields,
  /// read again only when a key's answer may have changed.
  void _readEmitterKeys(_Emitter e) {
    final reg = e.reg;
    final view = reg == null
        ? rt.properties(e.agent)
        : rt.properties(reg.$1, entry: reg.$2);
    final set = view.set, version = set.deepVersion, slice = rt.slice;
    if (slice.namesCacheable &&
        identical(set, e.keysSet) &&
        version == e.keysVersion &&
        identical(reg?.$2, e.keysEntry) &&
        slice.agentEpoch == e.keysEpoch &&
        slice.snapReads == e.keysReads) {
      return;
    }
    final snap = e.snapshot;
    e
      ..keyName = _value(
        e.agent,
        snap
            ? 'Sound Snapshot - Snapshot Event'
            : 'Sound Event Emitter - Event Name',
      )
      ..keyPlay = _bool(
        e.agent,
        snap ? 'Sound Snapshot - Active' : 'Sound Event Emitter - Play',
      )
      ..keyLooping =
          !snap && _bool(e.agent, 'Sound Event Emitter - Event is Looping')
      ..keyVolume = _float(
        e.agent,
        snap ? 'Sound Snapshot - Intensity' : 'Sound Event Emitter - Volume',
      )
      ..keysSet = set
      ..keysEntry = reg?.$2
      ..keysVersion = version
      ..keysEpoch = slice.agentEpoch
      ..keysReads = slice.snapReads;
  }

  /// [e]'s liveness, its agent's creation serial and its scene into its
  /// fields, asked again only when the live agents' version or the slice's
  /// snapshot reads change: an entry's live agent and the agent a name
  /// finds change only with the live agents.
  void _readLive(_Emitter e) {
    final at = rt.liveVersion?.call(), reads = rt.slice.snapReads;
    final reg = e.reg;
    final kept = at != null && reg != null && entryLive != null;
    if (kept && at == e.liveAt && reads == e.liveReads) return;
    e
      ..live = _liveOf(e.agent, reg)
      ..liveSerial = reg == null ? null : entrySerial?.call(reg.$2)
      ..liveScene = _sceneOfReg(e.agent, reg)
      ..liveAt = kept ? at : -1
      ..liveReads = reads;
  }

  /// Minecraft2.exe's emitter module goes with its agent: a scene closed and
  /// opened in one frame stops the old agent's instances and drops its
  /// waiting request, and the new agent's module asks for its setup at the
  /// play list's tail, as a first one does (formats/s2/sound-frame.md, "An
  /// emitter's agent made again").
  void _madeAgain(_Emitter e, double now) {
    final serial = e.liveSerial;
    final was = e.serial;
    if (serial == was) return;
    e.serial = serial;
    if (was == null || serial == null) return;
    _stopEmitter(e, now);
    e
      ..first = true
      ..play = false;
    _frame.forget(e);
  }

  /// Whether [e]'s instances would take a new volume or parameter value.
  bool _emitterChanged(_Emitter e, double volume) {
    final vol = volume < 0.01 ? 0.0 : volume;
    for (final ch in e.instances) {
      if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) return true;
      if (_agentParams(ch, e.agent, _emitterKeys, 0, dry: true)) return true;
    }
    return false;
  }

  static const _emitterKeys = {'volume', 'min distance', 'max distance'};

  /// Plays [e]'s event [name] as a new instance.
  void _startEmitter(_Emitter e, Object? name, double now) {
    final path = _eventPath(name);
    // An emitter whose event name is the empty one (a zero GUID, as some
    // fire blocks' emitters carry) names no event in the data: the exe has
    // nothing to play, so it is no problem; a value that is no event name at
    // all is.
    if (AudioBridge._eventSym(name) == null && !AudioBridge._emptyEvent(name)) {
      problem('${e.agent}: ${e.snapshot ? 'Active' : 'Play'} with no event');
    }
    final def = path == null ? null : _events[path];
    if (path != null && def == null) problem('no event $path');
    if (def == null) return;
    final ch = _Channel(_id(), def, snapshot: def.isMixState);
    sink.command(
      ch.snapshot ? StartMixState(ch.id, path!) : StartEvent(ch.id, path!),
      at: now,
    );
    e.instances.add(ch);
    if (e.paused && !ch.snapshot) _setPaused(ch, true, now);
  }

  /// The sound frame's play-list turn for [e]: a play asked for starts its event as
  /// it stands now; then its volume and parameters go out, as the exe's play
  /// sets them before the start.
  void _emitterTurn(_Emitter e, bool play, double now) {
    if (play && e.play) {
      _startEmitter(
        e,
        _value(e.agent, 'Sound Event Emitter - Event Name'),
        now,
      );
    }
    _emitterValues(
      e,
      _float(e.agent, 'Sound Event Emitter - Volume') ?? 1,
      now,
    );
  }

  /// [e]'s instances' volume, parameters and position.
  void _emitterValues(_Emitter e, double volume, double now) {
    var vol = volume;
    if (vol < 0.01) vol = 0;
    for (final ch in e.instances) {
      if (ch.snapshot) {
        _snapshotIntensity(ch, vol, now);
        continue;
      }
      if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
        ch.volume = vol;
        sink.command(channelVolume(ch.id, vol), at: now);
      }
      _agentParams(ch, e.agent, _emitterKeys, now);
      _spatial(ch, e.reg?.$1 ?? e.agent, now);
    }
  }

  void _stopEmitter(_Emitter e, double now) {
    for (final ch in e.instances) {
      _stop(ch, now);
    }
    e.instances.clear();
  }

  /// Every float of [agent] named like one of the event's game-controlled
  /// parameters (module keys excluded) as that parameter. With
  /// [EngineRules.exactParameterSkip] only a parameter named as a module
  /// key is left out: the mix events' "Snap
  /// Volume" is sent as Minecraft2.exe sends it (formats/s2/sound-frame.md,
  /// "Values").
  /// With [dry], only whether a value would change.
  bool _agentParams(
    _Channel ch,
    String agent,
    Set<String> skip,
    double now, {
    bool dry = false,
  }) {
    final names = _paramNames(ch, skip);
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      final v = _float(agent, name);
      if (v == null) continue;
      if (dry) {
        if (ch.params[name] != v) return true;
      } else {
        _send(ch, name, v, now);
      }
    }
    return false;
  }

  /// The game-controlled parameters of [ch]'s event that [_agentParams]
  /// reads with [skip], in the event's order, kept on the channel.
  List<String> _paramNames(_Channel ch, Set<String> skip) {
    final exact = rt.engine.rules.exactParameterSkip;
    if (identical(ch.paramsSkip, skip) && ch.paramsExact == exact) {
      return ch.paramNames;
    }
    // alloc: once per channel and skip set
    final names = <String>[];
    for (final p in ch.def.parameters) {
      if (p.kind != ParameterKind.game) continue;
      final n = p.name.toLowerCase();
      if (AudioBridge._reserved.contains(n) && n != 'stop trigger') continue;
      if (skip.any((s) => exact ? n == s : n.endsWith(s))) continue;
      names.add(p.name);
    }
    ch
      ..paramsSkip = skip
      ..paramsExact = exact
      ..paramNames = names;
    return names;
  }

  /// A track the manager lets go (a new desired event, or its scene gone with
  /// Don't Drift): `PlaybackController::FadeOut(Fade Time, 0)` when Fade Time >
  /// 0, else `StopChannel` at once (see formats/telltale/sound-runtime.md,
  /// "Music").
  void _fadeOrStop(_Channel ch, double fadeTime, double now) {
    if (fadeTime > 0) {
      _fades.add(_Fade(ch, ch.volume ?? 1, fadeTime));
    } else {
      _stop(ch, now);
    }
  }

  /// The fade step (linear mode 0, in PlaybackController::Update on the
  /// unscaled frame dt): contribution += (0 − start) / time × dt, clamped to
  /// [0, 1]; the channel's volume follows it, 0 below 0.01. At 0 the
  /// fade-out ends the controller (flag 8), which stops the channel.
  ///
  /// With the sound frame the channel stops one frame after the contribution reaches 0: the
  /// controller's next update takes the end flag, and the sound frame sees
  /// the controller gone then (formats/s2/sound-frame.md).
  void _updateFades(double dt, double now) {
    final lateStop = rt.engine.rules.soundFrame;
    for (final f in [..._fades]) {
      final ended = f.contribution <= 0;
      f.contribution = (f.contribution - f.start / f.time * dt).clamp(0, 1);
      var vol = f.volume * f.contribution;
      if (vol < 0.01) vol = 0;
      final ch = f.channel;
      if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
        ch.volume = vol;
        sink.command(channelVolume(ch.id, vol), at: now);
      }
      if (f.contribution <= 0 && (!lateStop || ended)) {
        _fades.remove(f);
        _stop(ch, now);
      }
    }
  }

  void _updateMusic(_Music m, double now) {
    const pre = 'Sound Music - ';
    if (!_live(m.agent)) {
      // The track's scene is gone: with Don't Drift
      // the channel fades or stops; without it the channel lives on as an
      // orphan in its pause state.
      if (m.channel case final ch?) {
        if (_bool(m.agent, "${pre}Don't Drift Across Scene Loads")) {
          _fadeOrStop(ch, _float(m.agent, '${pre}Fade Time') ?? 0, now);
        } else {
          _orphans.add(
            _Orphan(
              m.path!,
              ch,
              m.paused,
              _float(m.agent, '${pre}Fade Time') ?? 0,
              m.script,
              ch.volume ?? 1,
            ),
          );
        }
      }
      m
        ..path = null
        ..channel = null
        ..paused = false
        ..adopted = false;
      return;
    }
    final play = _bool(m.agent, '${pre}Play');
    final desired = play
        ? _eventPath(_value(m.agent, '${pre}Event Name'))
        : null;
    if (desired != m.path) {
      if (m.channel case final old?) {
        _fadeOrStop(old, _float(m.agent, '${pre}Fade Time') ?? 0, now);
      }
      m
        ..path = desired
        ..channel = null
        ..paused = false
        ..adopted = false;
      final def = desired == null ? null : _events[desired];
      if (desired != null && def == null) problem('no event $desired');
      if (def != null) {
        m.script = scenes?.script;
        final i = _orphans.indexWhere((o) => o.path == desired);
        if (i >= 0) {
          // Adoption: the orphan's channel and pause state; its
          // orphan flag comes along (an exe quirk: the next new channel
          // stops it).
          final o = _orphans.removeAt(i);
          m
            ..channel = o.channel
            ..paused = o.paused
            ..adopted = true;
          // One that fades out comes back as slowly.
          if (o.level < 1) {
            m
              ..fadeIn = o.level
              ..fadeTime = leftMusicFade;
          }
        } else {
          // A new channel fades or stops every orphan with its own Fade
          // Time.
          for (final o in _orphans) {
            _fadeOrStop(o.channel, o.fadeTime, now);
          }
          _orphans.clear();
          for (final other in _music) {
            if (!other.adopted || other.channel == null) continue;
            _fadeOrStop(
              other.channel!,
              _float(other.agent, '${pre}Fade Time') ?? 0,
              now,
            );
            other
              ..channel = null
              ..adopted = false;
          }
          m.channel = _Channel(_id(), def, snapshot: false);
          sink.command(StartEvent(m.channel!.id, desired!), at: now);
          // The new channel's controller fades in over the track's Fade Time
          // when it is > 0 (`PlaybackController::FadeIn(Fade Time, 0)`, else
          // Play): its contribution rises linearly from 0 and the channel
          // volume follows it [ORACLE ep102 cs_reubenFalters_1].
          final fade = _float(m.agent, '${pre}Fade Time') ?? 0;
          m
            ..fadeIn = fade > 0 ? 0 : 1
            ..fadeTime = fade
            ..fresh = true;
        }
      }
    }
    final ch = m.channel;
    if (ch == null) return;
    // A drifting scene's track plays on off the bottom (+0x3c).
    final scene = _sceneOf(m.agent);
    final drifting = scene != null && (scenes?.drifting(scene) ?? false);
    final paused = _trackPaused(m.agent) && !drifting;
    if (paused != m.paused) {
      m.paused = paused;
      _setPaused(ch, paused, now);
    }
    // The fade-in steps from the frame after the channel's start; with the
    // sound frame a frame later, as the controller FadeIn makes in the sound frame takes
    // its first update's pass only to clear its update flag
    // (formats/s2/sound-frame.md).
    if (m.fresh) {
      if (!rt.engine.rules.soundFrame || !_frame.freshMusic.add(m)) {
        m.fresh = false;
        _frame.freshMusic.remove(m);
      }
    } else if (m.fadeIn < 1) {
      m.fadeIn = math.min(1, m.fadeIn + _dt / m.fadeTime);
    }
    // Volume and parameters keep updating while paused.
    var vol = (_float(m.agent, '${pre}Volume') ?? 1) * m.fadeIn;
    if (vol < 0.01) vol = 0;
    if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
      ch.volume = vol;
      sink.command(channelVolume(ch.id, vol), at: now);
    }
    _agentParams(ch, m.agent, const {'volume', 'fade time'}, now);
    _spatial(ch, null, now);
  }

  void _updateAmbience(_Ambience a, double now, double dt) {
    const pre = 'Sound Ambience - ';
    final file = _live(a.agent) && _bool(a.agent, '${pre}Play')
        ? AudioBridge._handleFile(_value(a.agent, '${pre}Definition'))
        : null;
    if (file != a.file) {
      for (final s in a.slots) {
        _stop(s.channel, now);
      }
      a
        ..file = file
        ..slots = file == null ? [] : _ambienceSlots(file);
    }
    final gain = _float(a.agent, '${pre}Volume') ?? 1;
    // Paused (the music rule without drift): the slot channels pause and the
    // scheduler holds its timers; volume still applies.
    final paused = file != null && _trackPaused(a.agent);
    if (paused != a.paused) {
      a.paused = paused;
      for (final s in a.slots) {
        if (s.channel case final ch?) _setPaused(ch, paused, now);
      }
    }
    for (final s in a.slots) {
      if (!paused) s.timer -= dt;
      if (!paused && s.timer <= 0) {
        if (s.chance >= _rng.next() * 100) {
          s.db = _rng.range(s.volumeDb);
          if (s.channel == null) {
            final def = s.path == null ? null : _events[s.path];
            if (def != null) {
              s.channel = _Channel(_id(), def, snapshot: false);
              sink.command(StartEvent(s.channel!.id, s.path!), at: now);
              for (final p in def.parameters) {
                if (p.kind != ParameterKind.game ||
                    AudioBridge._reserved.contains(p.name.toLowerCase())) {
                  continue;
                }
                _send(
                  s.channel!,
                  p.name,
                  p.minimum + (p.maximum - p.minimum) * _rng.next(),
                  now,
                );
              }
            }
          }
          s.timer += _rng.range(s.play);
        } else {
          _stop(s.channel, now);
          s.channel = null;
          s.timer += _rng.range(s.silent);
        }
      }
      if (s.channel case final ch?) {
        _spatial(ch, null, now);
        var vol = gain * libm.dpow(10, s.db / 20);
        if (vol < 0.01) vol = 0;
        if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
          ch.volume = vol.toDouble();
          sink.command(channelVolume(ch.id, vol.toDouble()), at: now);
        }
      }
    }
  }

  List<_Slot> _ambienceSlots(String file) {
    final f = sliceGameFile(rt.slice.root, 'json/ambience/$file.json');
    if (f == null) {
      problem('no ambience $file');
      return [];
    }
    final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
    (double, double) range(Object? r) => switch (r) {
      {'min': final num lo, 'max': final num hi} => (
        lo.toDouble(),
        hi.toDouble(),
      ),
      _ => (0, 0),
    };
    return [
      for (final c in (root['mEvents'] as List? ?? const []).cast<Map>())
        _Slot(
          _eventPath(c['mEventname']),
          ((c['mPlayChance'] as num?) ?? 100).toDouble(),
          range(c['mSilentTimeRange']),
          range(c['mPlayTimeRange']),
          range(c['mVolumeRangedB']),
        ),
    ];
  }
}
