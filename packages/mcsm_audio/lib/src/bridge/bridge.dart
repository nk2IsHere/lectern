import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_snap/mcsm_snap.dart';

import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../engine.dart';
import '../events/model.dart';
import '../libm.dart' as libm;

/// The host's scenes, for the pause rules (research/2026-10-13/
/// REPORT-pause-audio.md): an agent's scene, a scene's time scale and the
/// bottom scene (`SceneGetBottomScene` 0x4949e0: the first visible active
/// scene).
abstract interface class AudioScenes {
  String? sceneOf(String agent);
  double timeScale(String scene);
  String? get bottom;

  /// Whether [scene]'s music drifts across the scene change
  /// (`SoundStartMusicDriftForSceneChange`, track +0x3c): its track keeps
  /// playing off the bottom instead of pausing.
  bool drifting(String scene);

  /// The bottom scene's camera agent (`Scene::GetCamera` 0x499cf0: a
  /// chore's Active Camera, else the Lua camera layer's top), or null. The
  /// listener (0x78dcc0) is the bottom scene's camera; a host whose runtime
  /// camera director doesn't follow the game's scenes (an episode) answers
  /// here.
  String? get camera;
}

/// Telltale's sound system over the runtime (research/2026-10-10/sp3d/
/// REPORT-bridge.md): chore voice/sound/snapshot resources by their blocks,
/// and the scene's audio modules (event and snapshot emitters, music,
/// ambience, reverb) from agent properties, as [AudioCommand]s. Call [update]
/// after every runtime tick; commands carry the runtime time.
class AudioBridge {
  AudioBridge(
    this.rt,
    List<EventBank> banks,
    this.sink, {
    Map<String, String> symbols = const {},
    this.logic = const {},
    this.agentLive,
    this.entryLive,
    this.scenes,
    int seed = 0,
    this.log,
    this.spatial = true,
  }) : _symbols = symbols,
       _rng = _XorShift128(seed) {
    // The first bank in load order holds an event (FMOD keeps the first
    // loaded description; SliceAudio orders the banks so).
    for (final b in banks) {
      for (final MapEntry(:key, :value) in b.byPath.entries) {
        _events.putIfAbsent(key, () => value);
      }
    }
    // A module is a manifest entry: an episode slice's scenes share names
    // (each scene's music agent), so a repeated name is `<name>@<scene>`.
    final count = <String, int>{};
    for (final a in rt.slice.allAgents) {
      count[a.name.toLowerCase()] = (count[a.name.toLowerCase()] ?? 0) + 1;
    }
    for (final a in rt.slice.allAgents) {
      final id = (count[a.name.toLowerCase()] ?? 0) > 1 && a.scene != null
          ? '${a.name}@${a.scene}'
          : a.name;
      _ids[id] = (a.name, a);
      final props = [for (final p in a.props) '$p'.toLowerCase()];
      if (props.contains('module_soundevent_emitter.prop')) {
        _emitters.add(_Emitter(id, snapshot: false));
      } else if (props.contains('module_soundsnapshot.prop')) {
        _emitters.add(_Emitter(id, snapshot: true));
      } else if (props.contains('module_sound_music_interface.prop')) {
        _music.add(_Music(id));
      } else if (props.contains('module_sound_ambience_interface.prop')) {
        _ambience.add(_Ambience(id));
      } else if (props.contains('module_sound_reverb_interface.prop')) {
        _reverbs.add(id);
      } else if (props.contains('module_sound_listener_interface.prop')) {
        _listeners.add(id);
      }
    }
  }

  /// Module id → (agent name, its manifest entry).
  final _ids = <String, (String, SliceAgent)>{};

  final Runtime rt;

  /// Where the commands go (a fast-forward plays the bridge into a sink
  /// that drops them, then [resync]s the real one).
  AudioSink sink;

  /// Overrides for `Audio Logic Properties` (tests). The values are the
  /// `logic_game` agent's live floats (REPORT-bridge: found by Symbol
  /// through 0x4ec9d0), which S1's Lua writes: PlayerChoice.lua
  /// `OnLogicReady` sets `logic_genderSFX` 1 for male Jesse (`Player
  /// Choice` > 3), 0 for female; the NV_Jesse events play NV_Jesse_* at 1
  /// and NV_JesseF_* at 0.
  final Map<String, double> logic;
  final void Function(String message)? log;

  /// Events get their 3D attributes (false: they play as before 3D was
  /// modelled, at FMOD's defaults; an A/B switch for listening).
  final bool spatial;

  /// Whether a module agent exists now (its scene is open): the modules of
  /// agents that don't play nothing. Null: every slice agent exists.
  final bool Function(String agent)? agentLive;

  /// Whether a module's own entry is live (its scene open): an episode
  /// slice's same-named agents of other scenes are not. Null: [agentLive]
  /// by name.
  final bool Function(SliceAgent entry)? entryLive;
  bool _live(String agent) {
    final reg = _ids[agent];
    if (reg != null && entryLive != null) return entryLive!(reg.$2);
    return agentLive?.call(reg?.$1 ?? agent) ?? true;
  }

  /// [agent]'s scene: a tagged module entry's own, else the host's.
  String? _sceneOf(String agent) {
    final reg = _ids[agent];
    return reg?.$2.scene ?? scenes?.sceneOf(reg?.$1 ?? agent);
  }

  /// Null: every module plays (no scene pausing).
  final AudioScenes? scenes;

  /// The time scale of [agent]'s scene (1 when unknown).
  double _sceneScale(String agent) {
    final sc = scenes;
    final s = _sceneOf(agent);
    return s == null ? 1 : sc!.timeScale(s);
  }

  /// The music and ambience managers' rule (0x799610 / 0x799180): a track
  /// pauses while its scene's time scale is exactly 0 or its scene isn't
  /// the bottom scene, and resumes in place otherwise.
  bool _trackPaused(String agent) {
    final sc = scenes;
    final s = _sceneOf(agent);
    if (sc == null || s == null) return false;
    return sc.timeScale(s) == 0 || sc.bottom?.toLowerCase() != s.toLowerCase();
  }

  void _setPaused(_Channel ch, bool paused, double now) =>
      sink.command(SetPaused(ch.id, paused), at: now);

  /// Music channels whose scene went without Don't Drift (track +0x3d):
  /// they keep their state until adopted or stopped by a new channel.
  final _orphans = <_Orphan>[];
  final Map<String, String> _symbols;
  final _events = <String, EventDef>{};
  final problems = <String>{};
  final _XorShift128 _rng;
  int _next = 1;
  double? _last;

  /// This frame's dt (the fades step on it).
  double _dt = 0;

  final _watched = <ResourceBinding, _Watch>{};
  final _emitters = <_Emitter>[];
  final _music = <_Music>[];
  final _ambience = <_Ambience>[];

  /// The scenes' `audio_reverb_interface_*` modules (by module id).
  final _reverbs = <String>[];
  final _reverb = _Reverb();

  /// The scenes' `audio_listener_interface_*` modules (by module id).
  final _listeners = <String>[];
  final _listener = _Listener();

  /// Reserved names a curve or property never sends as a parameter.
  static const _reserved = {
    'time', 'contribution', 'langres volume', 'stop trigger', //
    'langres trigger',
  };

  void problem(String m) {
    if (problems.add(m)) log?.call(m);
  }

  // --- Snapshots (spec 2026-10-29-state-snapshots) ----------------------

  /// A snapshot of the bridge's state: every channel it holds (chore
  /// blocks, emitters, music and orphans, ambience slots, fades, reverb),
  /// the listener, its generator, ids and clock, the problems it reported.
  void snapWrite(SnapWriter w) {
    w
      ..strs(problems)
      ..uint(_rng._x)
      ..uint(_rng._y)
      ..uint(_rng._z)
      ..uint(_rng._w)
      ..int_(_next)
      ..f64OrNull(_last)
      ..f64(_dt)
      ..map(_watched, w.ref, (v) {
        w
          ..map(v.triggered, w.int_, w.ref)
          ..boolean(v.paused);
      })
      ..list(_emitters, (e) {
        w
          ..boolean(e.first)
          ..boolean(e.play)
          ..boolean(e.looping)
          ..boolean(e.paused)
          ..strOrNull(e.name)
          ..list(e.instances, w.ref);
      })
      ..list(_music, (m) {
        w
          ..strOrNull(m.path)
          ..ref(m.channel)
          ..boolean(m.paused)
          ..boolean(m.adopted)
          ..f64(m.fadeIn)
          ..f64(m.fadeTime)
          ..boolean(m.fresh);
      })
      ..list(_ambience, (a) {
        w
          ..boolean(a.paused)
          ..strOrNull(a.file)
          ..list(a.slots, (s) {
            w
              ..f64(s.timer)
              ..f64(s.db)
              ..ref(s.channel);
          });
      })
      ..list(_orphans, (o) {
        w
          ..str(o.path)
          ..ref(o.channel)
          ..boolean(o.paused)
          ..f64(o.fadeTime);
      })
      ..list(_fades, (f) {
        w
          ..ref(f.channel)
          ..f64(f.volume)
          ..f64(f.time)
          ..f64(f.contribution);
      })
      ..strOrNull(_reverb.path)
      ..ref(_reverb.channel);
    final l = _listener;
    w
      ..strOrNull(l.originAgent)
      ..boolean(l.hasOrigin);
    for (final v in [
      l.target,
      l.from,
      l.position,
      l.targetForward,
      l.fromForward,
      l.forward,
      l.targetUp,
      l.fromUp,
      l.up,
      l.originTarget,
      l.originFrom,
      l.origin,
    ]) {
      w.doubles(v);
    }
    w.f64(l.timer);
  }

  void snapRead(SnapReader r) {
    problems
      ..clear()
      ..addAll(r.strs());
    _rng
      .._x = r.uint()
      .._y = r.uint()
      .._z = r.uint()
      .._w = r.uint();
    _next = r.int_();
    _last = r.f64OrNull();
    _dt = r.f64();
    _watched.clear();
    for (var i = r.uint(); i > 0; i--) {
      final b = r.ref<ResourceBinding>();
      final w = _Watch(b);
      r.mapInto(w.triggered, r.int_, r.ref<_Channel?>);
      w.paused = r.boolean();
      _watched[b] = w;
    }
    final ne = r.uint();
    if (ne != _emitters.length) throw SnapError('the emitters changed');
    for (final e in _emitters) {
      e
        ..first = r.boolean()
        ..play = r.boolean()
        ..looping = r.boolean()
        ..paused = r.boolean()
        ..name = r.strOrNull()
        ..nameValue = const Object();
      r.listInto(e.instances, r.ref<_Channel>);
    }
    final nm = r.uint();
    if (nm != _music.length) throw SnapError('the music modules changed');
    for (final m in _music) {
      m
        ..path = r.strOrNull()
        ..channel = r.ref<_Channel?>()
        ..paused = r.boolean()
        ..adopted = r.boolean()
        ..fadeIn = r.f64()
        ..fadeTime = r.f64()
        ..fresh = r.boolean();
    }
    final na = r.uint();
    if (na != _ambience.length) throw SnapError('the ambience modules changed');
    for (final a in _ambience) {
      a
        ..paused = r.boolean()
        ..file = r.strOrNull();
      a.slots = a.file == null ? [] : _ambienceSlots(a.file!);
      final n = r.uint();
      if (n != a.slots.length) throw SnapError('ambience ${a.file} changed');
      for (final s in a.slots) {
        s
          ..timer = r.f64()
          ..db = r.f64()
          ..channel = r.ref<_Channel?>();
      }
    }
    r.listInto(
      _orphans,
      () => _Orphan(r.str(), r.ref<_Channel>(), r.boolean(), r.f64()),
    );
    r.listInto(_fades, () {
      final f = _Fade(r.ref<_Channel>(), r.f64(), r.f64());
      return f..contribution = r.f64();
    });
    _reverb
      ..path = r.strOrNull()
      ..channel = r.ref<_Channel?>();
    final l = _listener
      ..originAgent = r.strOrNull()
      ..hasOrigin = r.boolean();
    l
      ..target = r.doubles()
      ..from = r.doubles()
      ..position = r.doubles()
      ..targetForward = r.doubles()
      ..fromForward = r.doubles()
      ..forward = r.doubles()
      ..targetUp = r.doubles()
      ..fromUp = r.doubles()
      ..up = r.doubles()
      ..originTarget = r.doubles()
      ..originFrom = r.doubles()
      ..origin = r.doubles()
      ..timer = r.f64();
  }

  /// Starts every channel the bridge holds again on [sink] (a fresh output
  /// after a snapshot's restore): its event (a chore channel at its
  /// resource's time, others at their start), then its volume, parameters,
  /// position and pause. One-shots the bridge doesn't hold (footsteps,
  /// Lua's) don't come back.
  void resync() {
    final now = rt.time;
    final seen = <_Channel>{};
    void start(_Channel? ch, {double seek = 0, bool paused = false}) {
      if (ch == null || !seen.add(ch)) return;
      final path = ch.def.path;
      if (path == null) return;
      if (ch.snapshot) {
        sink.command(StartSnapshot(ch.id, path), at: now);
        for (final e in ch.params.entries) {
          sink.command(SetSnapshotParameter(ch.id, e.key, e.value), at: now);
        }
        return;
      }
      sink.command(
        StartEvent(ch.id, path, seek: seek, voice: ch.voice, resync: 0.5),
        at: now,
      );
      if (ch.volume case final v?) sink.command(SetVolume(ch.id, v), at: now);
      for (final e in ch.params.entries) {
        sink.command(SetParameter(ch.id, e.key, e.value), at: now);
      }
      if (ch.distance case final d?) {
        sink.command(SetSpatial(ch.id, ch.azimuth, d, ch.cone), at: now);
      }
      if (paused) sink.command(SetPaused(ch.id, true), at: now);
    }

    for (final MapEntry(key: b, value: w) in _watched.entries) {
      for (final ch in w.triggered.values) {
        start(ch, seek: b.time, paused: w.paused);
      }
    }
    for (final e in _emitters) {
      for (final ch in e.instances) {
        start(ch, paused: e.paused);
      }
    }
    for (final m in _music) {
      start(m.channel, paused: m.paused);
    }
    for (final o in _orphans) {
      start(o.channel, paused: o.paused);
    }
    for (final a in _ambience) {
      for (final s in a.slots) {
        start(s.channel, paused: a.paused);
      }
    }
    for (final f in _fades) {
      start(f.channel);
    }
    start(_reverb.channel);
  }

  /// One frame of the sound system (REPORT-bridge §1 order): modules, then
  /// chore blocks and channels, then the reverb.
  void update() {
    final now = rt.time;
    final dt = _last == null ? 0.0 : now - _last!;
    _last = now;
    _dt = dt;
    _updateListener(dt);
    _updateFades(dt, now);
    for (final e in _emitters) {
      _updateEmitter(e, now);
    }
    for (final a in _ambience) {
      _updateAmbience(a, now, dt);
    }
    for (final m in _music) {
      _updateMusic(m, now);
    }
    _updateChoreSounds(now);
    _playFootsteps(now);
    _playLuaSounds(now);
    _updateReverb(_reverb, now);
  }

  /// The footsteps the game's Footsteps2 monitors fired this frame
  /// (0x804940): each a one-shot of its bank's event at the foot's world
  /// position (play params +0x18; 3D only when the event is) with the
  /// module's volume (+0x24), released at once (the handle is dropped,
  /// 0x8048e1), so nothing stops it.
  void _playFootsteps(double now) {
    for (final f in rt.footsteps) {
      final path = _eventPath(f.event);
      final def = path == null ? null : _events[path];
      if (path != null && def == null) problem('no event $path');
      if (def == null) continue;
      final ch = _Channel(_id(), def, snapshot: false);
      sink.command(StartEvent(ch.id, path!), at: now);
      final vol = f.volume;
      ch.volume = vol;
      sink.command(SetVolume(ch.id, vol), at: now);
      _spatialAt(ch, f.position, now);
    }
    rt.footsteps.clear();
  }

  /// The events Lua played by name this frame (SoundPlayEventByName,
  /// 0x774540): a one-shot of the event at the call's volume, at the
  /// agent's world position when one was given. Nothing keeps the
  /// controller the call returns, so nothing stops it.
  void _playLuaSounds(double now) {
    for (final l in rt.luaSounds) {
      final def = _events[l.event];
      if (def == null) {
        problem('no event ${l.event}');
        continue;
      }
      final ch = _Channel(_id(), def, snapshot: false);
      sink.command(StartEvent(ch.id, l.event), at: now);
      ch.volume = l.volume;
      sink.command(SetVolume(ch.id, l.volume), at: now);
      if (l.position case final p?) _spatialAt(ch, p, now);
    }
    rt.luaSounds.clear();
  }

  // --- values ----------------------------------------------------------------

  /// [agent]'s property [name]: a chore or direct write, else the scene's
  /// value, else its props' defaults (by name or Symbol).
  Object? _value(String agent, String name) {
    final reg = _ids[agent];
    final v = reg == null
        ? rt.properties(agent)
        : rt.properties(reg.$1, entry: reg.$2);
    if (v.has(name)) return v[name];
    final sym = symbolOf(name);
    if (v.has(sym)) return v[sym];
    return reg == null
        ? rt.slice.agentValue(agent, name)
        : rt.slice.agentValueOf(reg.$2, name);
  }

  double? _float(String agent, String name) => switch (_value(agent, name)) {
    final num n => n.toDouble(),
    _ => null,
  };

  bool _bool(String agent, String name) => _value(agent, name) == true;

  /// A SoundEventName value (a chore's Symbol or a record's map) → its path.
  String? _eventPath(Object? v) {
    final sym = _eventSym(v);
    if (sym == null) return null;
    final p = _symbols[sym] ?? rt.slice.eventPath(sym);
    if (p == null) problem('unresolved sound event $sym');
    return p;
  }

  static String? _handleFile(Object? v) => switch (v) {
    final String s when s.isNotEmpty => s,
    {'file': final String f} when f.isNotEmpty => f,
    _ => null,
  };

  /// The event parameter named by curve or property key [key] (by name,
  /// case-insensitive, or Symbol), game-controlled only.
  ///
  /// Memoised per event, key and crc (a pure lookup; perf4: it lower-cased
  /// and hashed every parameter name per playing channel each frame).
  static ParameterDef? _param(EventDef def, String key, {String? crc}) {
    final byKey = _paramMemo[def] ??= {};
    final byCrc = byKey[key] ??= {};
    if (byCrc.containsKey(crc)) return byCrc[crc];
    return byCrc[crc] = _paramOf(def, key, crc);
  }

  static final _paramMemo =
      Expando<Map<String, Map<String?, ParameterDef?>>>('bridge params');

  static ParameterDef? _paramOf(EventDef def, String key, String? crc) {
    final k = key.toLowerCase();
    for (final p in def.parameters) {
      if (p.type != 0) continue;
      final n = p.name.toLowerCase();
      if (n == k) return p;
      final s = symbolOf(p.name);
      if (s == key || s == crc) return p;
    }
    return null;
  }

  int _id() => _next++;

  // --- chore sounds (§2–4) ---------------------------------------------------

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

  void _stop(_Channel? ch, double now) {
    if (ch == null) return;
    sink.command(
      ch.snapshot ? StopSnapshot(ch.id) : StopChannel(ch.id),
      at: now,
    );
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
      if (_reserved.contains(lowerName(key))) continue;
      if (value.floats == null) continue;
      final p = _param(ch.def, key, crc: value.crc);
      if (p == null) continue;
      final v = value.values.keys.isEmpty ? 1.0 : value.floats!.evalFloat(t);
      _send(ch, p.name, v, now);
    }
    for (final (prop, from) in [
      ('Audio Logic Properties', null),
      ('Audio Agent Properties', b.agentInst.sceneAgent),
    ]) {
      for (final name in _symbolSet(r.properties[prop])) {
        final p = _param(ch.def, name);
        if (p == null) continue;
        final v = from == null
            ? (logic[name] ?? logic[p.name] ?? _float('logic_game', p.name))
            : _float(from, name);
        if (v != null) _send(ch, p.name, v, now);
      }
    }
  }

  static List<String> _symbolSet(Object? v) => [
    for (final e in (v as List? ?? const []))
      switch (e) {
        {'name': final String n} => n,
        {r'$sym': final String s} => s,
        final String s => s,
        _ => '$e',
      },
  ];

  void _send(_Channel ch, String name, double v, double now) {
    if (ch.params[name] == v) return;
    ch.params[name] = v;
    sink.command(SetParameter(ch.id, name, v), at: now);
  }

  /// A snapshot's FMOD Intensity = min + (max − min) × volume (§4, §13).
  void _snapshotIntensity(_Channel ch, double vol, double now) {
    final p = _param(ch.def, 'Intensity');
    final v = p == null ? vol * 100 : p.minimum + (p.maximum - p.minimum) * vol;
    if (ch.params['Intensity'] == v) return;
    ch.params['Intensity'] = v;
    sink.command(SetSnapshotParameter(ch.id, 'Intensity', v), at: now);
  }

  // --- event and snapshot emitters (§5) ----------------------------------------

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
        if (_eventSym(name) == null) {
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
      if (_reserved.contains(n) && n != 'stop trigger') continue;
      if (skip.any((s) => n.endsWith(s))) continue;
      final v = _float(agent, p.name);
      if (v != null) _send(ch, p.name, v, now);
    }
  }

  // --- music (§5) ---------------------------------------------------------------

  /// Music channels fading out: their controller's contribution falls
  /// linearly to 0 over the Fade Time.
  final _fades = <_Fade>[];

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

  // --- ambience (§5, rule 11) -----------------------------------------------------

  void _updateAmbience(_Ambience a, double now, double dt) {
    const pre = 'Sound Ambience - ';
    final file = _live(a.agent) && _bool(a.agent, '${pre}Play')
        ? _handleFile(_value(a.agent, '${pre}Definition'))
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
                if (p.type != 0 || _reserved.contains(p.name.toLowerCase())) {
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

  // --- 3D: the listener and event positions --------------------------------------

  /// [v] names an agent that exists now, or null.
  String? _agentNamed(Object? v) {
    if (v is! String || v.isEmpty) return null;
    return (agentLive?.call(v) ?? rt.slice.agent(v) != null) ? v : null;
  }

  /// The bottom scene's listener interface module (the scene's +0x3d0).
  String? _listenerModule() {
    final bottom = scenes?.bottom?.toLowerCase();
    for (final id in _listeners) {
      if (!_live(id)) continue;
      if (bottom == null || _sceneOf(id)?.toLowerCase() == bottom) return id;
    }
    return null;
  }

  /// [agent]'s world position and its rotation's forward and up axes (the
  /// node's world transform, Telltale frame).
  /// The camera the listener and the reverb override follow: the game
  /// host's bottom-scene camera, else the runtime's camera director (a
  /// runtime without the game's scenes, D1). Until 2026-10-24 the bridge
  /// read only the director, which follows no camera in an episode: the
  /// listener stayed at the world origin for the whole game, so every 3D
  /// sound was as loud as its distance from the origin (Ep104 run
  /// 20261024-201458 dump 3: the maze-top footsteps and waterfalls).
  String? get _camera => scenes?.camera ?? rt.camera.current?.agent;

  (List<double>, List<double>, List<double>) _pose(String agent) {
    final m = rt.world.worldOf(agent).storage;
    return ([m[12], m[13], m[14]], [m[8], m[9], m[10]], [m[4], m[5], m[6]]);
  }

  /// The sound listener (0x78dcc0, each sound frame): the listener agent is
  /// the camera's `Audio Listener Override`, else the listener interface's
  /// `Sound Listener - Listener Agent`, else the camera (0x49a740); the
  /// player origin the camera's `Audio Player Origin Override`, else the
  /// interface's `Sound Listener - Player Origin`, else none (0x49aa10).
  /// A move past `Max Move Distance Before Lerp` (when > 0) glides over
  /// 0.25 s (dt capped at 0.05 s); smaller moves snap. FMOD gets the
  /// listener's position, forward = q·(0,0,1) and up = q·(0,1,0) (0x9e2700).
  void _updateListener(double dt) {
    final l = _listener;
    final cam = _camera;
    final iface = _listenerModule();
    const pre = 'Sound Listener - ';
    String? la, oa;
    if (cam != null) {
      la = _agentNamed(_value(cam, 'Audio Listener Override'));
      oa = _agentNamed(_value(cam, 'Audio Player Origin Override'));
    }
    if (iface != null) {
      la ??= _agentNamed(_value(iface, '${pre}Listener Agent'));
      oa ??= _agentNamed(_value(iface, '${pre}Player Origin'));
    }
    la ??= cam;
    final maxMove = iface == null
        ? 0.0
        : (_float(iface, '${pre}Max Move Distance Before Lerp') ?? 0);
    final maxMove2 = maxMove * maxMove;
    // What changes is sent at once (FMOD keeps the last listener).
    var glide = false;
    l
      ..originAgent = oa
      ..hasOrigin = oa != null;
    if (oa != null) {
      final (p, _, _) = _pose(oa);
      final d2 = _dist2(p, l.originTarget);
      if (d2 > 1e-4) {
        l.originTarget = p;
        if (maxMove > 0 && d2 > maxMove2) {
          glide = true;
        } else {
          l.originFrom = p;
          l.origin = p;
        }
      }
    }
    if (la != null) {
      final (p, f, u) = _pose(la);
      final d2 = _dist2(p, l.target);
      var turned = false;
      for (var i = 0; i < 3; i++) {
        if ((f[i] - l.targetForward[i]).abs() > 0.001 ||
            (u[i] - l.targetUp[i]).abs() > 0.001) {
          turned = true;
        }
      }
      if (d2 > 1e-4 || turned) {
        l
          ..target = p
          ..targetForward = f
          ..targetUp = u;
        if (maxMove > 0 && d2 > maxMove2) {
          glide = true;
        } else {
          l
            ..from = p
            ..position = p
            ..fromForward = f
            ..forward = f
            ..fromUp = u
            ..up = u;
        }
      }
    }
    if (glide) {
      l
        ..from = l.position
        ..fromForward = l.forward
        ..fromUp = l.up
        ..originFrom = l.origin
        ..timer = 0.25;
    }
    if (l.timer > 0) {
      l.timer = math.max(0, l.timer - math.min(dt, 0.05));
      final t = 1 - l.timer * 4;
      List<double> mix(List<double> a, List<double> b) => [
        for (var i = 0; i < 3; i++) a[i] + (b[i] - a[i]) * t,
      ];
      // [I] the quaternion blend (0x675830) as a blend of the axes.
      l
        ..position = mix(l.from, l.target)
        ..forward = mix(l.fromForward, l.targetForward)
        ..up = mix(l.fromUp, l.targetUp)
        ..origin = mix(l.originFrom, l.originTarget);
    }
  }

  static double _dist2(List<double> a, List<double> b) {
    final x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
    return x * x + y * y + z * z;
  }

  /// A channel's 3D attributes (EventChannel 0x9d6940 / 0x9dac0e): its
  /// record's agent's world position (an agent-less channel stays at the
  /// origin), moved by the player origin unless the event ignores it
  /// (0x7a63c0: the listener's direction to it, the origin's distance to
  /// it), sent to FMOD as the position relative to the listener: FMOD's
  /// listener frame has its x axis along forward × up [O: a source at +x
  /// of a listener facing +z with up +y plays left].
  void _spatial(_Channel ch, String? agent, double now) {
    if (!spatial || ch.snapshot || !ch.def.spatial) return;
    _spatialAt(
      ch,
      agent == null ? const [0.0, 0.0, 0.0] : _pose(agent).$1,
      now,
    );
  }

  /// [_spatial] for a channel at the world position [at] (a record with an
  /// explicit position: params +0x74 flag, +0x60).
  void _spatialAt(_Channel ch, List<double> at, double now) {
    if (!spatial || ch.snapshot || !ch.def.spatial) return;
    final l = _listener;
    var p = at;
    if (l.hasOrigin && !ch.def.ignorePlayerOrigin) {
      final o = l.origin, c = l.position;
      final dist = math.sqrt(_dist2(o, p));
      final v = [p[0] - c[0], p[1] - c[1], p[2] - c[2]];
      final len2 = v[0] * v[0] + v[1] * v[1] + v[2] * v[2];
      final inv = 1 / (len2 - 1e-20 >= 0 ? math.sqrt(len2) : 1.0);
      p = [for (var i = 0; i < 3; i++) c[i] + v[i] * inv * dist];
    }
    final f = l.forward, u = l.up, c = l.position;
    final r = [
      f[1] * u[2] - f[2] * u[1],
      f[2] * u[0] - f[0] * u[2],
      f[0] * u[1] - f[1] * u[0],
    ];
    final d = [p[0] - c[0], p[1] - c[1], p[2] - c[2]];
    double dot(List<double> a) => d[0] * a[0] + d[1] * a[1] + d[2] * a[2];
    final x = dot(r), y = dot(u), z = dot(f);
    final dist = math.sqrt(x * x + y * y + z * z);
    // 0x100ed5c0: the direction only changes when the source is off the
    // listener's vertical axis.
    final az = x != 0 || z != 0 ? libm.atan2(x, z) * 180 / math.pi : ch.azimuth;
    // The event cone angle: between the event's forward and its direction
    // to the listener. GameApp.exe sends a zero forward, which FMOD reads as
    // its default +z [O: `SFX_furnaceFire_3D` reads 180 for an event at
    // +3 z of the listener, 90 at +3 x, 0 at −3 z, the same with a unit
    // forward]; 0 when the event sits on the listener [I].
    final cone = dist > 0
        ? libm.acos((-d[2] / dist).clamp(-1.0, 1.0)) * 180 / math.pi
        : 0.0;
    if (az == ch.azimuth && dist == ch.distance && cone == ch.cone) return;
    ch
      ..azimuth = az
      ..distance = dist
      ..cone = cone;
    sink.command(SetSpatial(ch.id, az, dist, cone), at: now);
  }

  // --- reverb (§5, rule 12) -------------------------------------------------------

  /// The bottom scene's reverb interface module (the scene's +0x3c8,
  /// 0x791b60; the same scene the listener comes from): an episode has one
  /// per scene, and only the bottom scene's plays.
  String? _reverbModule() {
    final bottom = scenes?.bottom?.toLowerCase();
    for (final id in _reverbs) {
      if (!_live(id)) continue;
      if (bottom == null || _sceneOf(id)?.toLowerCase() == bottom) return id;
    }
    return null;
  }

  void _updateReverb(_Reverb r, double now) {
    const pre = 'Sound Reverb - ';
    final module = _reverbModule();
    Object? name;
    if (_camera case final cam?) {
      final o = _value(cam, 'Audio Reverb Event Snapshot Override');
      if (_eventSym(o) != null) name = o;
    }
    if (module != null) name ??= _value(module, '${pre}Snapshot');
    final path = _eventSym(name) == null ? null : _eventPath(name);
    if (path != r.path) {
      if (r.channel case final old?) _stop(old, now);
      r
        ..path = path
        ..channel = null;
      final def = path == null ? null : _events[path];
      if (path != null && def == null) problem('no snapshot $path');
      if (def != null) {
        r.channel = _Channel(_id(), def, snapshot: true);
        sink.command(StartSnapshot(r.channel!.id, path!), at: now);
      }
    }
    if (r.channel case final ch?) {
      final v = module == null ? null : _float(module, '${pre}Intensity');
      _snapshotIntensity(ch, v ?? 1, now);
    }
  }

  /// The event Symbol of a SoundEventName value; null when it names none.
  static String? _eventSym(Object? v) => switch (v) {
    final String s when s.isNotEmpty && s != '0000000000000000' => s,
    {'Baseclass_SoundEventNameBase': {'mEventGuid': {r'$sym': final String s}}}
        when s.isNotEmpty && s != '0000000000000000' =>
      s,
    _ => null,
  };
}

/// A started FMOD instance (event or snapshot) and what was last sent to it.
class _Channel {
  _Channel(this.id, this.def, {required this.snapshot});
  final int id;
  final EventDef def;
  final bool snapshot;

  /// A chore voice channel's voice file (a resync starts it again).
  String? voice;
  double? volume;
  final params = <String, double>{};

  /// The 3D attributes last sent (relative direction and distance).
  double azimuth = 0;
  double cone = 0;
  double? distance;
}

/// The sound listener's state (0x78dcc0: target, glide start and current
/// position/axes, the player origin's, and the glide timer).
class _Listener {
  String? originAgent;
  bool hasOrigin = false;
  List<double> target = const [0, 0, 0], from = const [0, 0, 0];
  List<double> position = const [0, 0, 0];
  List<double> targetForward = const [0, 0, 1], fromForward = const [0, 0, 1];
  List<double> forward = const [0, 0, 1];
  List<double> targetUp = const [0, 1, 0], fromUp = const [0, 1, 0];
  List<double> up = const [0, 1, 0];
  List<double> originTarget = const [0, 0, 0], originFrom = const [0, 0, 0];
  List<double> origin = const [0, 0, 0];
  double timer = 0;
}

/// A chore sound resource's block watcher state (0x7b1650).
class _Watch {
  _Watch(this.binding);
  final ResourceBinding binding;

  /// Block index → its channel (null when the event didn't resolve).
  final triggered = <int, _Channel?>{};

  /// Its channels are paused (the chore's scene time scale ≤ 0.01).
  bool paused = false;
}

class _Emitter {
  _Emitter(this.agent, {required this.snapshot});
  final String agent;
  final bool snapshot;
  bool first = true, play = false, looping = false;

  /// Its scene's time scale is below 0.01: event channels paused.
  bool paused = false;
  String? name;
  Object? nameValue = const Object();
  final instances = <_Channel>[];
}

class _Music {
  _Music(this.agent);
  final String agent;
  String? path;
  _Channel? channel;

  /// The channel is paused (the manager's rule); [adopted]: taken over from
  /// an orphan.
  bool paused = false, adopted = false;

  /// The controller's fade-in contribution (1 when none or done) over
  /// [fadeTime]; [fresh] on the frame the channel started.
  double fadeIn = 1, fadeTime = 0;
  bool fresh = false;
}

/// A music channel fading out (PlaybackController +0x5c..+0x6c: start
/// contribution, time; the channel's last volume).
class _Fade {
  _Fade(this.channel, this.volume, this.time);
  final _Channel channel;
  final double volume, time;
  final double start = 1;
  double contribution = 1;
}

/// A music channel left behind by its scene (track +0x3d).
class _Orphan {
  _Orphan(this.path, this.channel, this.paused, this.fadeTime);
  final String path;
  final _Channel channel;
  final bool paused;
  final double fadeTime;
}

class _Ambience {
  _Ambience(this.agent);
  final String agent;
  bool paused = false;
  String? file;
  List<_Slot> slots = [];
}

/// One ambience EventContext: its timer starts at 0 (rule 11).
class _Slot {
  _Slot(this.path, this.chance, this.silent, this.play, this.volumeDb);
  final String? path;
  final double chance;
  final (double, double) silent, play, volumeDb;
  double timer = 0, db = 0;
  _Channel? channel;
}

class _Reverb {
  String? path;
  _Channel? channel;
}

/// xorshift128 (the exe's RNG, 0x9f1650), seeded for reproducible runs.
class _XorShift128 {
  _XorShift128(int seed)
    : _x = 123456789 ^ (seed & 0xffffffff),
      _y = 362436069,
      _z = 521288629,
      _w = 88675123;
  int _x, _y, _z, _w;

  /// The next value in [0, 1).
  double next() {
    final t = (_x ^ (_x << 11)) & 0xffffffff;
    _x = _y;
    _y = _z;
    _z = _w;
    _w = (_w ^ (_w >>> 19) ^ (t ^ (t >>> 8))) & 0xffffffff;
    return _w / 4294967296.0;
  }

  double range((double, double) r) => r.$1 + (r.$2 - r.$1) * next();
}

/// Adds the audio bridge's codecs to [reg].
void registerBridgeSnap(SnapRegistry reg) {
  reg
    ..codec<AudioBridge>(
      'audio.Bridge',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<_Channel>(
      'audio.Channel',
      writeNew: (w, o) {
        w
          ..int_(o.id)
          ..str(o.def.path ?? '')
          ..str(o.def.guid)
          ..boolean(o.snapshot);
      },
      make: (r) {
        final bridge = r.env[AudioBridge]! as AudioBridge;
        final id = r.int_(), path = r.str(), guid = r.str();
        final def = bridge._events[path];
        if (def == null || def.guid != guid) {
          throw SnapError('no audio event $path');
        }
        return _Channel(id, def, snapshot: r.boolean());
      },
      write: (w, o) {
        w
          ..strOrNull(o.voice)
          ..f64OrNull(o.volume)
          ..map(o.params, w.str, w.f64)
          ..f64(o.azimuth)
          ..f64(o.cone)
          ..f64OrNull(o.distance);
      },
      read: (r, o) {
        o
          ..voice = r.strOrNull()
          ..volume = r.f64OrNull();
        r.mapInto(o.params, r.str, r.f64);
        o
          ..azimuth = r.f64()
          ..cone = r.f64()
          ..distance = r.f64OrNull();
      },
    );
}
