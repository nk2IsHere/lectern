part of 'bridge.dart';

/// How much of a line's block Minecraft2.exe lets pass before it starts the
/// line's channel (see [_BridgeChores._updateChoreSounds]).
const _lineStartLead = 0.001;

extension _BridgeChores on AudioBridge {
  void _updateChoreSounds(double now) {
    final live = <ResourceBinding, ChoreInst>{};
    void walk(ChoreInst inst) {
      // Indexed, not through [ChoreInst.bindings]' expand iterator (an
      // iterator per agent per chore each frame).
      final agents = inst.agents;
      for (var ai = 0; ai < agents.length; ai++) {
        final bs = agents[ai].bindings;
        for (var bi = 0; bi < bs.length; bi++) {
          final b = bs[bi];
          // A nested chore is watched once its resource in the parent has
          // been updated: before, its controller holds the defaults
          // (contribution 1), and a block at its time 0 would start at the
          // parent's start, though the parent keeps it at contribution 0 until
          // its block [ORACLE ep104 env_farlandsSwamp_cs_fightOutro_1].
          if (b.nested case final n? when b.updated) walk(n);
          // The same holds for a top-level chore's own resources: a chore the
          // frame's Lua started after the chore update has its controllers at
          // their defaults (time 0, contribution 1) until its first update, so
          // its sounds start on the next frame, from the resource's real time
          // (see formats/telltale/sound-runtime.md, "When a chore's sounds
          // first start").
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
      // The chore's bound scene time scale: at ≤ 0.01 the block watcher
      // does nothing and the channels are paused; above, they resume in
      // place (see the formats' "Pause").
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
      // Minecraft2.exe starts a line's channel with its resource's
      // contribution, as the subtitle window opens: a line whose
      // contribution rises 1e-4 s after its block starts sounds with its
      // subtitle, a frame after the block's first frame. A line also waits
      // until a millisecond of its block has passed: lines whose block
      // starts 0.45 and 0.72 ms before a frame sound a frame after their
      // subtitle, one 1.08 ms before it with it [ORACLE2 ep201 Treasure
      // Room Intro, cs_thanksGuys_20, cs_Enter_7, cs_thanksGuys_12] [INF: a
      // whole-millisecond start position]. A sound event
      // starts once the time is past its block's start, its contribution 0
      // or not: the treasure room's door slide (contribution 0 for its
      // block's first second) in the block's first frame, a block at 0 s
      // not at the chore's first update (time 0) but a frame later
      // [ORACLE2 ep201 Treasure Room Intro].
      final s2 = rt.engine.minecraft2;
      final line = b.resource.kind == ResourceKind.languageRes;
      final c = s2 && line ? b.contribution : inst.controller.contribution;
      final strict = s2 && !line;
      final paused = inst.controller.paused;
      final snapshot = b.resource.kind == ResourceKind.soundSnapshot;
      for (final (i, (s, e)) in b.resource.blocks.indexed) {
        final due = strict
            ? s < t
            : s <= t && (!s2 || !line || t - s >= _lineStartLead);
        if (due && t < e && c > 0) {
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
        // Its record's agent: the chore agent's (see the formats' "3D").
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
        // No Dialog Event: the meta-op's fallback plays the line as a
        // low-level channel in bus:/Voice's group ([lowLevelVoicePath]; see
        // the formats' "Empty Dialog Event: a low-level channel").
        if (path == null && _events.containsKey(lowLevelVoicePath)) {
          path = lowLevelVoicePath;
        }
        final line = rt.slice.line(r.nameCrc);
        if (line == null) {
          problem('no voice line ${r.nameCrc}');
          return null;
        }
        voice = rt.slice.voiceFile(line.voice);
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

  /// The channel update: volume and parameters from the resource (see the
  /// formats' "Volume" and "Parameters").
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
    // The effective `ControllerSetSoundVolume`: GameDialog's cross-fade
    // clone sets 0 and is silent.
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
