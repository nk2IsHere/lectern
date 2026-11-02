part of 'bridge.dart';

extension _BridgeSources on AudioBridge {
  void _updateEmitter(_Emitter e, double now) {
    final pre = e.snapshot ? 'Sound Snapshot - ' : 'Sound Event Emitter - ';
    final name = _value(
      e.agent,
      e.snapshot ? '${pre}Snapshot Event' : '${pre}Event Name',
    );
    // The same value object stringifies the same (a Symbol map, once per
    // change rather than per frame).
    final sym = identical(name, e.nameValue) ? e.name! : '$name';
    e.nameValue = name;
    final play =
        _live(e.agent) &&
        _bool(e.agent, e.snapshot ? '${pre}Active' : '${pre}Play');
    final looping = e.snapshot || _bool(e.agent, '${pre}Event is Looping');
    final volume =
        _float(e.agent, e.snapshot ? '${pre}Intensity' : '${pre}Volume') ?? 1;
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
      if (play) {
        final path = _eventPath(name);
        if (AudioBridge._eventSym(name) == null) {
          problem(
            '${e.agent}: ${e.snapshot ? 'Active' : 'Play'} with no event',
          );
        }
        final def = path == null ? null : _events[path];
        if (path != null && def == null) problem('no event $path');
        if (def != null) {
          final ch = _Channel(_id(), def, snapshot: def.kind == 'snapshot');
          sink.command(
            ch.snapshot
                ? StartSnapshot(ch.id, path!)
                : StartEvent(ch.id, path!),
            at: now,
          );
          e.instances.add(ch);
          if (e.paused && !ch.snapshot) _setPaused(ch, true, now);
        }
      }
    }
    // The instance controller is bound to the agent's scene: its channels
    // pause below time scale 0.01 (0x9d7110); snapshots never pause
    // (0x43e100).
    final paused = _sceneScale(e.agent) < 0.01;
    if (paused != e.paused) {
      e.paused = paused;
      for (final ch in e.instances) {
        if (!ch.snapshot) _setPaused(ch, paused, now);
      }
    }
    var vol = volume;
    if (vol < 0.01) vol = 0;
    for (final ch in e.instances) {
      if (ch.snapshot) {
        _snapshotIntensity(ch, vol, now);
        continue;
      }
      if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
        ch.volume = vol;
        sink.command(SetVolume(ch.id, vol), at: now);
      }
      _agentParams(ch, e.agent, const {
        'volume',
        'min distance',
        'max distance',
      }, now);
      _spatial(ch, _ids[e.agent]?.$1 ?? e.agent, now);
    }
  }

  void _stopEmitter(_Emitter e, double now) {
    for (final ch in e.instances) {
      _stop(ch, now);
    }
    e.instances.clear();
  }

  /// Every float of [agent] named like one of the event's game-controlled
  /// parameters (module keys excluded) as that parameter.
  void _agentParams(_Channel ch, String agent, Set<String> skip, double now) {
    for (final p in ch.def.parameters) {
      if (p.type != 0) continue;
      final n = p.name.toLowerCase();
      if (AudioBridge._reserved.contains(n) && n != 'stop trigger') continue;
      if (skip.any((s) => n.endsWith(s))) continue;
      final v = _float(agent, p.name);
      if (v != null) _send(ch, p.name, v, now);
    }
  }

  /// A track the manager lets go (a new desired event, or its scene gone
  /// with Don't Drift): `PlaybackController::FadeOut(Fade Time, 0)`
  /// (0x5fd110; 0x798e41, 0x7998fb) when Fade Time > 0 (0xc2c7f8), else
  /// `StopChannel` at once.
  void _fadeOrStop(_Channel ch, double fadeTime, double now) {
    if (fadeTime > 0) {
      _fades.add(_Fade(ch, ch.volume ?? 1, fadeTime));
    } else {
      _stop(ch, now);
    }
  }

  /// The fade step (0x5fd520, linear mode 0, in PlaybackController::Update
  /// on the unscaled frame dt): contribution += (0 − start) / time × dt,
  /// clamped to [0, 1]; the channel's volume follows it (the channel update
  /// reads the controller's contribution, 0x9d69d0), 0 below 0.01. At 0 the
  /// fade-out ends the controller (flag 8), which stops the channel.
  void _updateFades(double dt, double now) {
    for (final f in [..._fades]) {
      f.contribution = (f.contribution - f.start / f.time * dt).clamp(0, 1);
      var vol = f.volume * f.contribution;
      if (vol < 0.01) vol = 0;
      final ch = f.channel;
      if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
        ch.volume = vol;
        sink.command(SetVolume(ch.id, vol), at: now);
      }
      if (f.contribution <= 0) {
        _fades.remove(f);
        _stop(ch, now);
      }
    }
  }

  void _updateMusic(_Music m, double now) {
    const pre = 'Sound Music - ';
    if (!_live(m.agent)) {
      // The track's scene is gone (0x7998cb–0x799955): with Don't Drift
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
        final i = _orphans.indexWhere((o) => o.path == desired);
        if (i >= 0) {
          // Adoption (0x7936e0): the orphan's channel and pause state; its
          // orphan flag comes along (an exe quirk: the next new channel
          // stops it).
          final o = _orphans.removeAt(i);
          m
            ..channel = o.channel
            ..paused = o.paused
            ..adopted = true;
        } else {
          // A new channel fades or stops every orphan with its own Fade
          // Time (0x799085–0x7990d8).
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
          // when it is > 0 (`PlaybackController::FadeIn(Fade Time, 0)`
          // 0x5fd080 at 0x78ea48, else Play 0x5fc2d0): its contribution
          // rises linearly from 0 (the fade step 0x5fd520, mode 0) and the
          // channel volume follows it [EXE; ORACLE 2026-10-23: Ep102
          // cs_reubenFalters_1's mus_actionSuspense3section rises 0 → 0.3
          // over its 0.667 s Fade Time].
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
    // The fade-in steps from the frame after the channel's start.
    if (m.fresh) {
      m.fresh = false;
    } else if (m.fadeIn < 1) {
      m.fadeIn = math.min(1, m.fadeIn + _dt / m.fadeTime);
    }
    // Volume and parameters keep updating while paused (0x78f820).
    var vol = (_float(m.agent, '${pre}Volume') ?? 1) * m.fadeIn;
    if (vol < 0.01) vol = 0;
    if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
      ch.volume = vol;
      sink.command(SetVolume(ch.id, vol), at: now);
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
    // Paused (0x799180, the music rule without drift): the slot channels
    // pause and the scheduler (0x9dea00) holds its timers; volume still
    // applies.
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
                if (p.type != 0 ||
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
          sink.command(SetVolume(ch.id, vol.toDouble()), at: now);
        }
      }
    }
  }

  List<_Slot> _ambienceSlots(String file) {
    final f = File('${rt.slice.root}/json/ambience/$file.json');
    if (!f.existsSync()) {
      problem('no ambience $file');
      return [];
    }
    final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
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
