part of 'bridge.dart';

extension _BridgeChores on AudioBridge {
  void _updateChoreSounds(double now) {
    final live = <ResourceBinding, ChoreInst>{};
    void walk(ChoreInst inst) {
      // Indexed, not through [ChoreInst.bindings]' expand iterator (perf4:
      // an iterator per agent per chore each frame).
      final agents = inst.agents;
      for (var ai = 0; ai < agents.length; ai++) {
        final bs = agents[ai].bindings;
        for (var bi = 0; bi < bs.length; bi++) {
          final b = bs[bi];
          // A nested chore is watched once its resource in the parent has
          // been updated: before, its controller holds the defaults
          // (contribution 1), and a block at its time 0 would start at the
          // parent's start, though the parent keeps it at contribution 0 until
          // its block [EXE harness 2026-10-24: Ep104 fightOutro_1 nests
          // fightOutro_4, whose line "Watch out for her potions!" starts its
          // channel with the line 3.4 s in, not at fightOutro_1's start].
          if (b.nested case final n? when b.updated) walk(n);
          // The same holds for a top-level chore's own resources: a chore
          // the frame's Lua started after the chore update has its
          // controllers at their defaults (time 0, contribution 1) until
          // its first update, so its sounds start on the next frame, from
          // the resource's real time [ORACLE 2026-11-01, Wine harness: Ep107
          // `cs_secondJump_1` played by ChorePlay at frame 277 starts
          // VR_Migrate (block −0.97–1.05 s) at frame 278 and sends no zero
          // volume at the block end, so it played from 0.97 s; the port
          // started it at 0 the same frame and muted it at 1.05 s, 0.94 s
          // early (run 20261101-181456 dump 4)].
          if (!b.updated) continue;
          if (!b.resource.enabled) continue;
          if (b.resource.kind
              case ResourceKind.soundEvent ||
                  ResourceKind.languageRes ||
                  ResourceKind.soundSnapshot) {
            live[b] = inst;
          }
        }
      }
    }

    for (final root in rt.engine.playing) {
      walk(root);
    }
    // Resources whose chore stopped: their controller stopped (rc callback).
    for (final b in [..._watched.keys]) {
      if (!live.containsKey(b)) {
        _stopAll(_watched.remove(b)!, now);
      }
    }
    for (final MapEntry(key: b, value: inst) in live.entries) {
      final w = _watched.putIfAbsent(b, () => _Watch(b));
      if (!b.controller.active) {
        _stopAll(w, now);
        continue;
      }
      // The chore's bound scene time scale (REPORT-pause): at ≤ 0.01 the
      // block watcher (0x7b1650) does nothing and the channels are paused
      // (0x9d7110); above, they resume in place.
      final frozen = inst.controller.sceneScale <= 0.01;
      if (frozen != w.paused) {
        w.paused = frozen;
        for (final ch in w.triggered.values) {
          if (ch != null && !ch.snapshot) {
            sink.command(SetPaused(ch.id, frozen), at: now);
          }
        }
      }
      if (frozen) continue;
      final t = inst.controller.time;
      final c = inst.controller.contribution;
      final paused = inst.controller.paused;
      final snapshot = b.resource.kind == ResourceKind.soundSnapshot;
      for (final (i, (s, e)) in b.resource.blocks.indexed) {
        if (s <= t && t < e && c > 0) {
          if (!w.triggered.containsKey(i)) w.triggered[i] = _startChore(b, now);
        } else if (w.triggered.containsKey(i)) {
          if (s > t || paused || (snapshot && t > e)) {
            _stop(w.triggered.remove(i), now);
          }
        }
      }
      for (final ch in w.triggered.values) {
        if (ch == null) continue;
        _updateChoreChannel(ch, b, inst, now);
        // Its record's agent (params +0x2c, 0x7b1c90): the chore agent's.
        _spatial(ch, b.agentInst.sceneAgent, now);
      }
    }
  }

  void _stopAll(_Watch w, double now) {
    for (final ch in w.triggered.values) {
      _stop(ch, now);
    }
    w.triggered.clear();
  }

  _Channel? _startChore(ResourceBinding b, double now) {
    final r = b.resource;
    String? path, voice;
    switch (r.kind) {
      case ResourceKind.languageRes:
        final agent = b.agentInst.sceneAgent;
        final play3d =
            r.properties['Sound Data: Play in 3d On Chore Agent'] == true;
        final v3d = play3d
            ? _eventPath(_value(agent, 'Voice Speaker - 3D Dialog Event'))
            : null;
        path = v3d ?? _eventPath(_value(agent, 'Voice Speaker - Dialog Event'));
        // No Dialog Event: the meta-op's fallback (0x627988) plays the line
        // as a low-level channel in bus:/Voice's group ([lowLevelVoicePath];
        // ORACLE 2026-11-01: Ep107's greeters, `speaker.prop` only).
        if (path == null && _events.containsKey(lowLevelVoicePath)) {
          path = lowLevelVoicePath;
        }
        final line = rt.slice.line(r.nameCrc);
        if (line == null) {
          problem('no voice line ${r.nameCrc}');
          return null;
        }
        voice = '${line.voice}.mp3';
      default:
        path = rt.slice.eventPath(r.nameCrc) ?? _symbols[r.nameCrc];
        if (path == null) problem('unresolved sound event ${r.nameCrc}');
    }
    if (path == null) return null;
    final def = _events[path];
    if (def == null) {
      problem('no event $path');
      return null;
    }
    final ch = _Channel(_id(), def, snapshot: def.kind == 'snapshot')
      ..voice = voice;
    if (ch.snapshot) {
      sink.command(StartSnapshot(ch.id, path), at: now);
    } else {
      // The desired position is the resource controller's time (§2).
      sink.command(
        StartEvent(ch.id, path, seek: b.time, voice: voice, resync: 0.5),
        at: now,
      );
    }
    return ch;
  }

  /// The channel update (0x9d7110): volume and parameters from the resource.
  void _updateChoreChannel(
    _Channel ch,
    ResourceBinding b,
    ChoreInst inst,
    double now,
  ) {
    final r = b.resource;
    final t = inst.controller.time;
    double curve(String name, double empty) {
      for (final MapEntry(:key, :value) in r.controls.entries) {
        if (lowerName(key) != lowerName(name)) continue;
        if (value.values.keys.isEmpty) return empty;
        return value.floats?.evalFloat(t) ?? empty;
      }
      return empty;
    }

    var c = b.controller.contribution;
    // At a block start a zero contribution looks ahead 1/30 and 1/15 s.
    if (c == 0 && b.time < 1 / 15 && b.contributionCurve != null) {
      final a = b.contributionCurve!.evalFloat(t + 1 / 30);
      final a2 = b.contributionCurve!.evalFloat(t + 1 / 15);
      if ((a - a2).abs() <= 1e-6) c = a * inst.controller.contribution;
    }
    // rc +0x24, the effective `ControllerSetSoundVolume` (0x9d7240):
    // GameDialog's cross-fade clone sets 0 and is silent.
    var vol =
        b.controller.soundVolume *
        c *
        curve('volume', 1) *
        curve('LangRes Volume', 1);
    if (r.properties['Sound Data: Volume dB'] case final num db) {
      vol *= libm.dpow(10, db / 20);
    }
    if (vol < 0.01) vol = 0;
    if (ch.snapshot) {
      _snapshotIntensity(ch, vol, now);
      return;
    }
    if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
      ch.volume = vol;
      sink.command(SetVolume(ch.id, vol), at: now);
    }
    for (final MapEntry(:key, :value) in r.controls.entries) {
      if (AudioBridge._reserved.contains(lowerName(key))) continue;
      if (value.floats == null) continue;
      final p = AudioBridge._param(ch.def, key, crc: value.crc);
      if (p == null) continue;
      final v = value.values.keys.isEmpty ? 1.0 : value.floats!.evalFloat(t);
      _send(ch, p.name, v, now);
    }
    for (final (prop, from) in [
      ('Audio Logic Properties', null),
      ('Audio Agent Properties', b.agentInst.sceneAgent),
    ]) {
      for (final name in AudioBridge._symbolSet(r.properties[prop])) {
        final p = AudioBridge._param(ch.def, name);
        if (p == null) continue;
        final v = from == null
            ? (logic[name] ?? logic[p.name] ?? _float('logic_game', p.name))
            : _float(from, name);
        if (v != null) _send(ch, p.name, v, now);
      }
    }
  }

  void _send(_Channel ch, String name, double v, double now) {
    if (ch.params[name] == v) return;
    ch.params[name] = v;
    sink.command(SetParameter(ch.id, name, v), at: now);
  }

  /// A snapshot's FMOD Intensity = min + (max − min) × volume (§4, §13).
  void _snapshotIntensity(_Channel ch, double vol, double now) {
    final p = AudioBridge._param(ch.def, 'Intensity');
    final v = p == null ? vol * 100 : p.minimum + (p.maximum - p.minimum) * vol;
    if (ch.params['Intensity'] == v) return;
    ch.params['Intensity'] = v;
    sink.command(SetSnapshotParameter(ch.id, 'Intensity', v), at: now);
  }
}
