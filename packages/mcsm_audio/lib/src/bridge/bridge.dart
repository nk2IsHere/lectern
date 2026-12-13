import 'dart:convert';
import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_audio/prismarine_audio.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../fmod/bank.dart';
import 'sound_rules.dart';

part 'bridge_chores.dart';
part 'bridge_frame.dart';
part 'bridge_sources.dart';
part 'bridge_space.dart';
part 'bridge_types.dart';

/// The host's scenes, for the pause rules (see
/// formats/telltale/sound-runtime.md, "Pause"): an agent's scene, a scene's
/// time scale and the bottom scene (the first visible active scene).
abstract interface class AudioScenes {
  String? sceneOf(String agent);
  double timeScale(String scene);
  String? get bottom;

  /// Whether [scene]'s music drifts across the scene change
  /// (`SoundStartMusicDriftForSceneChange`, track +0x3c): its track keeps
  /// playing off the bottom instead of pausing.
  bool drifting(String scene);

  /// The bottom scene's camera agent (a chore's Active Camera, else the Lua
  /// camera layer's top), or null. The listener is the bottom scene's camera
  /// (see formats/telltale/sound-runtime.md, "The listener"); a host whose
  /// runtime camera director doesn't follow the game's scenes (an episode)
  /// answers here.
  String? get camera;
}

/// Telltale's sound system over the runtime (see
/// formats/telltale/sound-runtime.md): chore voice/sound/snapshot resources by
/// their blocks, and the scene's audio modules (event and snapshot emitters,
/// music, ambience, reverb) from agent properties, as [AudioCommand]s. Call
/// [update] after every runtime tick; commands carry the runtime time.
class AudioBridge {
  AudioBridge(
    this.rt,
    List<EventBank> banks,
    this.sink, {
    Map<String, String> symbols = const {},
    this.logic = const {},
    this.agentLive,
    this.entryLive,
    this.entrySerial,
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
    for (final e in _emitters) {
      e.reg = _ids[e.agent];
    }
  }

  /// Module id → (agent name, its manifest entry).
  final _ids = <String, (String, SliceAgent)>{};

  final Runtime rt;

  /// Where the commands go (a fast-forward plays the bridge into a sink
  /// that drops them, then [resync]s the real one).
  AudioSink sink;

  /// Overrides for `Audio Logic Properties` (tests). The values are the
  /// `logic_game` agent's live floats (see formats/telltale/sound-runtime.md,
  /// "Parameters"), which S1's Lua writes: PlayerChoice.lua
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

  /// The creation serial of a module entry's live agent, null when it has
  /// none: a changed serial is a new agent of the same name, made between
  /// two updates (a scene closed and opened in one frame), whose S2 event
  /// emitter starts over (formats/s2/sound-frame.md, "An emitter's agent
  /// made again"). Null: an emitter follows its entry's liveness alone.
  final int? Function(SliceAgent entry)? entrySerial;
  bool _live(String agent) => _liveOf(agent, _ids[agent]);

  /// [_live] of module [agent] with its entry [reg].
  bool _liveOf(String agent, (String, SliceAgent)? reg) {
    if (reg != null && entryLive != null) return entryLive!(reg.$2);
    return agentLive?.call(reg?.$1 ?? agent) ?? true;
  }

  /// [agent]'s scene: a tagged module entry's own, else the host's.
  String? _sceneOf(String agent) => _sceneOfReg(agent, _ids[agent]);

  /// [_sceneOf] of module [agent] with its entry [reg].
  String? _sceneOfReg(String agent, (String, SliceAgent)? reg) =>
      reg?.$2.scene ?? scenes?.sceneOf(reg?.$1 ?? agent);

  /// Null: every module plays (no scene pausing).
  final AudioScenes? scenes;

  /// The time scale of [scene] (1 when unknown).
  double _timeScale(String? scene) =>
      scene == null ? 1 : scenes!.timeScale(scene);

  /// The music and ambience managers' rule (see the formats' "Pause"): a track
  /// pauses while its scene's time scale is exactly 0, and with
  /// [EngineRules.musicPausesOffBottomScene] while its scene isn't the
  /// bottom scene; it resumes in place otherwise. S2's tracks live in the hidden audio.scene, never the bottom scene, and
  /// play (formats/s2/sound-frame.md "Music and ambience").
  bool _trackPaused(String agent) {
    final sc = scenes;
    final s = _sceneOf(agent);
    if (sc == null || s == null) return false;
    if (sc.timeScale(s) == 0) return true;
    if (!rt.engine.rules.musicPausesOffBottomScene) return false;
    return sc.bottom?.toLowerCase() != s.toLowerCase();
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

  // --- Snapshots (formats/port/snapshot.md) -----------------------------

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
          ..intOrNull(e.serial)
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
    if (rt.engine.rules.soundFrame) _frame.snapWrite(w, _emitters, _music);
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
        ..serial = r.intOrNull()
        ..nameValue = const Object()
        ..keysSet = null
        ..liveAt = -1;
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
    if (rt.engine.rules.soundFrame) _frame.snapRead(r, _emitters, _music);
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
        sink.command(StartMixState(ch.id, path), at: now);
        for (final e in ch.params.entries) {
          sink.command(SetMixStateParameter(ch.id, e.key, e.value), at: now);
        }
        return;
      }
      sink.command(
        startChannel(
          ch.id,
          path,
          seek: seek,
          voice: ch.voice,
          resync: resyncTolerance,
        ),
        at: now,
      );
      if (ch.volume case final v?) {
        sink.command(channelVolume(ch.id, v), at: now);
      }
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

  /// One frame of the sound system, in the exe's order: modules, then chore
  /// blocks and channels, then the reverb. With the sound frame
  /// ([EngineRules.soundFrame]) the modules, footsteps and Lua's plays go
  /// out at the next frame ([_SoundFrame]).
  void update() {
    final now = rt.time;
    final dt = _last == null ? 0.0 : now - _last!;
    _last = now;
    _dt = dt;
    final deferred = rt.engine.rules.soundFrame;
    final out = sink;
    if (deferred) _frame.flush(out, now);
    _updateListener(dt);
    if (deferred) sink = _frame;
    try {
      _updateFades(dt, now);
      for (final e in _emitters) {
        _updateEmitter(e, now);
      }
      if (deferred) _frame.emitterTurn(this, now);
      for (final a in _ambience) {
        _updateAmbience(a, now, dt);
      }
      for (final m in _music) {
        _updateMusic(m, now);
      }
      if (deferred) {
        _playFootsteps(now);
        _playLuaSounds(now);
      }
    } finally {
      sink = out;
    }
    _updateChoreSounds(now);
    if (!deferred) {
      _playFootsteps(now);
      _playLuaSounds(now);
    }
    _updateReverb(_reverb, now);
  }

  /// The sound frame's commands, held for the next frame.
  final _frame = _SoundFrame();

  /// The footsteps the game's Footsteps2 monitors fired this frame: each a
  /// one-shot of its bank's event at the foot's world position (3D only when
  /// the event is) with the module's volume, released at once, so nothing stops
  /// it (see formats/telltale/sound-runtime.md, "Footsteps (Footsteps2)").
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
      sink.command(channelVolume(ch.id, vol), at: now);
      _spatialAt(ch, f.position, now);
    }
    rt.footsteps.clear();
  }

  /// The events Lua played by name this frame (`SoundPlayEventByName`): a
  /// one-shot of the event at the call's volume, at the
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
      sink.command(channelVolume(ch.id, l.volume), at: now);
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
  /// Memoised per event, key and crc (a pure lookup), so no parameter name is
  /// lower-cased and hashed per playing channel each frame.
  static ParameterDef? _param(EventDef def, String key, {String? crc}) {
    final byKey = _paramMemo[def] ??= {};
    final byCrc = byKey[key] ??= {};
    if (byCrc.containsKey(crc)) return byCrc[crc];
    return byCrc[crc] = _paramOf(def, key, crc);
  }

  static final _paramMemo = Expando<Map<String, Map<String?, ParameterDef?>>>(
    'bridge params',
  );

  static ParameterDef? _paramOf(EventDef def, String key, String? crc) {
    final k = key.toLowerCase();
    for (final p in def.parameters) {
      if (p.kind != ParameterKind.game) continue;
      final n = p.name.toLowerCase();
      if (n == k) return p;
      final s = symbolOf(p.name);
      if (s == key || s == crc) return p;
    }
    return null;
  }

  int _id() => _next++;

  // --- chore sounds (§2–4) ---------------------------------------------------

  void _stop(_Channel? ch, double now) {
    if (ch == null) return;
    sink.command(
      ch.snapshot
          ? StopMixState(ch.id)
          : stopChannelOf(
              ch.id,
              ch.def,
              immediate: rt.engine.rules.immediateStops,
            ),
      at: now,
    );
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

  // --- event and snapshot emitters (§5) ----------------------------------------

  // --- music (§5) ---------------------------------------------------------------

  /// Music channels fading out: their controller's contribution falls
  /// linearly to 0 over the Fade Time.
  final _fades = <_Fade>[];

  // --- ambience (§5, rule 11) -----------------------------------------------------

  // --- 3D: the listener and event positions --------------------------------------

  /// [agent]'s world position and its rotation's forward and up axes (the
  /// node's world transform, Telltale frame).
  /// The camera the listener and the reverb override follow: the game
  /// host's bottom-scene camera, else the runtime's camera director (a
  /// runtime without the game's scenes, D1). The director follows no camera
  /// in an episode, so an episode host must name the camera.
  String? get _camera => scenes?.camera ?? rt.camera.current?.agent;

  static double _dist2(List<double> a, List<double> b) {
    final x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
    return x * x + y * y + z * z;
  }

  // --- reverb (§5, rule 12) -------------------------------------------------------

  /// The event Symbol of a SoundEventName value; null when it names none.
  static String? _eventSym(Object? v) => switch (v) {
    final String s when s.isNotEmpty && s != '0000000000000000' => s,
    {'Baseclass_SoundEventNameBase': {'mEventGuid': {r'$sym': final String s}}}
        when s.isNotEmpty && s != '0000000000000000' =>
      s,
    _ => null,
  };

  /// Whether [v] is the empty SoundEventName (a zero or empty GUID Symbol).
  static bool _emptyEvent(Object? v) => switch (v) {
    '' || '0000000000000000' => true,
    {'Baseclass_SoundEventNameBase': {'mEventGuid': {r'$sym': final String s}}}
        when s.isEmpty || s == '0000000000000000' =>
      true,
    _ => false,
  };
}
