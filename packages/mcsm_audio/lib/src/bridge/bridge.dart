import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../engine.dart';
import '../events/model.dart';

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
  }) : _symbols = symbols,
       _rng = _XorShift128(seed) {
    for (final b in banks) {
      _events.addAll(b.byPath);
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
      final props = [
        for (final p in (a.json['props'] as List? ?? const []))
          '$p'.toLowerCase(),
      ];
      if (props.contains('module_soundevent_emitter.prop')) {
        _emitters.add(_Emitter(id, snapshot: false));
      } else if (props.contains('module_soundsnapshot.prop')) {
        _emitters.add(_Emitter(id, snapshot: true));
      } else if (props.contains('module_sound_music_interface.prop')) {
        _music.add(_Music(id));
      } else if (props.contains('module_sound_ambience_interface.prop')) {
        _ambience.add(_Ambience(id));
      } else if (props.contains('module_sound_reverb_interface.prop')) {
        _reverb ??= _Reverb(id);
      }
    }
  }

  /// Module id → (agent name, its manifest entry).
  final _ids = <String, (String, SliceAgent)>{};

  final Runtime rt;
  final AudioSink sink;

  /// Overrides for `Audio Logic Properties` (tests). The values are the
  /// `logic_game` agent's live floats (REPORT-bridge: found by Symbol
  /// through 0x4ec9d0), which S1's Lua writes: PlayerChoice.lua
  /// `OnLogicReady` sets `logic_genderSFX` 1 for male Jesse (`Player
  /// Choice` > 3), 0 for female; the NV_Jesse events play NV_Jesse_* at 1
  /// and NV_JesseF_* at 0.
  final Map<String, double> logic;
  final void Function(String message)? log;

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

  final _watched = <ResourceBinding, _Watch>{};
  final _emitters = <_Emitter>[];
  final _music = <_Music>[];
  final _ambience = <_Ambience>[];
  _Reverb? _reverb;

  /// Reserved names a curve or property never sends as a parameter.
  static const _reserved = {
    'time', 'contribution', 'langres volume', 'stop trigger', //
    'langres trigger',
  };

  void problem(String m) {
    if (problems.add(m)) log?.call(m);
  }

  /// One frame of the sound system (REPORT-bridge §1 order): modules, then
  /// chore blocks and channels, then the reverb.
  void update() {
    final now = rt.time;
    final dt = _last == null ? 0.0 : now - _last!;
    _last = now;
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
    if (_reverb case final r?) _updateReverb(r, now);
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
  static ParameterDef? _param(EventDef def, String key, {String? crc}) {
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
      for (final b in inst.bindings) {
        if (b.nested case final n?) walk(n);
        if (!b.resource.enabled) continue;
        if (b.resource.kind
            case ResourceKind.soundEvent ||
                ResourceKind.languageRes ||
                ResourceKind.soundSnapshot) {
          live[b] = inst;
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
        if (ch != null) _updateChoreChannel(ch, b, inst, now);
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
    final ch = _Channel(_id(), def, snapshot: def.kind == 'snapshot');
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
        if (key.toLowerCase() != name.toLowerCase()) continue;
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
      vol *= math.pow(10, db / 20);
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
      if (_reserved.contains(key.toLowerCase())) continue;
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

  void _updateMusic(_Music m, double now) {
    const pre = 'Sound Music - ';
    if (!_live(m.agent)) {
      // The track's scene is gone (0x7998cb–0x799955): with Don't Drift
      // the channel fades or stops; without it the channel lives on as an
      // orphan in its pause state.
      if (m.channel case final ch?) {
        if (_bool(m.agent, "${pre}Don't Drift Across Scene Loads")) {
          if ((_float(m.agent, '${pre}Fade Time') ?? 0) > 0) {
            problem('music fade-out is not modelled (StopChannel instead)');
          }
          _stop(ch, now);
        } else {
          _orphans.add(_Orphan(m.path!, ch, m.paused));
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
        if ((_float(m.agent, '${pre}Fade Time') ?? 0) > 0) {
          problem('music fade-out is not modelled (StopChannel instead)');
        }
        _stop(old, now);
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
          // A new channel stops every orphan (0x799085–0x7990d8).
          for (final o in _orphans) {
            _stop(o.channel, now);
          }
          _orphans.clear();
          for (final other in _music) {
            if (!other.adopted || other.channel == null) continue;
            _stop(other.channel, now);
            other
              ..channel = null
              ..adopted = false;
          }
          m.channel = _Channel(_id(), def, snapshot: false);
          sink.command(StartEvent(m.channel!.id, desired!), at: now);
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
    // Volume and parameters keep updating while paused (0x78f820).
    var vol = _float(m.agent, '${pre}Volume') ?? 1;
    if (vol < 0.01) vol = 0;
    if (ch.volume == null || (ch.volume! - vol).abs() > 1e-6) {
      ch.volume = vol;
      sink.command(SetVolume(ch.id, vol), at: now);
    }
    _agentParams(ch, m.agent, const {'volume', 'fade time'}, now);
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
        var vol = gain * math.pow(10, s.db / 20);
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

  // --- reverb (§5, rule 12) -------------------------------------------------------

  void _updateReverb(_Reverb r, double now) {
    const pre = 'Sound Reverb - ';
    Object? name;
    if (rt.camera.current?.agent case final cam?) {
      final o = _value(cam, 'Audio Reverb Event Snapshot Override');
      if (_eventSym(o) != null) name = o;
    }
    name ??= _value(r.agent, '${pre}Snapshot');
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
      _snapshotIntensity(ch, _float(r.agent, '${pre}Intensity') ?? 1, now);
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
  double? volume;
  final params = <String, double>{};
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
}

/// A music channel left behind by its scene (track +0x3d).
class _Orphan {
  _Orphan(this.path, this.channel, this.paused);
  final String path;
  final _Channel channel;
  final bool paused;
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
  _Reverb(this.agent);
  final String agent;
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
