import 'dart:math' as math;
import 'dart:typed_data';

import '../mixer/snapshot.dart';
import '../mixer/strip.dart';
import '../pcm_source.dart';
import 'curve.dart';
import 'model.dart';
import 'player.dart';
import 'rng.dart';
import 'voice.dart';
import '../libm.dart' as libm;

/// Quantized transitions take a grid point only when their condition holds at
/// least this long before it (O: 0.459–0.502 s on `mus_autoChickenFarm`).
const transitionLookahead = 0.48 * timelineRate;

/// The pitch span (semitones) a random pitch modulator's percent refers to
/// (O: ±4.1667 → ±2 st).
const _pitchSpan = 48.0;

const _declick = 64;

/// A stolen instance plays on for one FMOD mix block, then is cut (O: the
/// oldest of `Destr_Wood_LightDebris_01` at max 2 ends at the block after
/// the new start's).
const _stealDelay = 1024;

/// A playing event (FMOD Studio EventInstance): a 48 kHz timeline cursor,
/// parameters, voices, and the event's tracks (with their effects, automation
/// and sends) into its master track and input bus.
class EventInstance implements StripSink {
  /// FMOD's paused flag: no output, no advance.
  bool paused = false;

  EventInstance(
    this.player,
    this.bank,
    this.def,
    this._rng, {
    this.programmer,
    double seek = 0,
  }) : cursor = (math.max(0, seek) * timelineRate).round() {
    _init();
  }

  void _init() {
    for (final p in def.parameters) {
      _params[p.guid] = p.defaultValue.clamp(p.minimum, p.maximum);
      _paramByName[p.name.toLowerCase()] = p;
    }
    for (final b in [...def.tracks, ...def.returns, def.masterTrack]) {
      _strips[b.guid] = BusStrip(b, problem: player.problem);
    }
    _master = _strips[def.masterTrack.guid]!;
    if (def.inputBus case final ib?) {
      _inputBus = BusStrip(ib, problem: player.problem);
    }
    _order = [
      for (final b in def.tracks) _strips[b.guid]!,
      for (final b in def.returns) _strips[b.guid]!,
      _master,
    ];
    for (final b in [
      ...def.tracks,
      ...def.returns,
      def.masterTrack,
      ?def.inputBus,
    ]) {
      for (final p in b.properties) {
        if (p.automation.isNotEmpty) _props[(b.guid, p.index)] = p;
      }
      for (final fx in b.effects) {
        for (final j in (fx['properties'] as List? ?? const []).cast<Map>()) {
          final p = PropertyDef.fromJson(j.cast());
          if (p.automation.isNotEmpty) {
            _props[(fx['guid'] as String, p.index)] = p;
          }
        }
      }
    }
    _asyncInside.addAll(List.filled(def.timeline.placements.length, false));
    _locked.addAll(List.filled(def.timeline.placements.length, null));
    _modulate();
  }

  /// The master track's modulators, drawn or armed at the start: random
  /// volume (dB) and pitch (percent of the UI span), the AHDSR on volume;
  /// and random modulators on effect parameters (percent of their UI span,
  /// added to the stored value's UI position) [I: by analogy with the
  /// instrument rules, O].
  void _modulate() {
    final master = def.masterTrack;
    for (final p in master.properties) {
      for (final m in p.modulators) {
        switch ((p.index, m.type)) {
          case (0, 'random'):
            _baseDb += _rng.range(m.minimum, m.maximum);
          case (1, 'random'):
            _pitch += _uiOffset(p, _rng.range(m.minimum, m.maximum));
          case (0, 'ahdsr'):
            _env = m;
            _envMap = p.mapping;
          default:
            player.problem(
              'unsupported ${m.type} modulator on bus property ${p.index} '
              'in ${def.path}',
            );
        }
      }
    }
    for (final b in [...def.tracks, ...def.returns, master, ?def.inputBus]) {
      for (final fx in b.effects) {
        final params = (fx['parameters'] as List? ?? const []).cast<Map>();
        for (final j in (fx['properties'] as List? ?? const []).cast<Map>()) {
          final p = PropertyDef.fromJson(j.cast());
          final n = p.index - 1000;
          if (p.modulators.isEmpty || n < 0 || n >= params.length) continue;
          final stored = params[n]['value'];
          if (stored is! num) continue;
          var ui = p.mapping?.unmap(stored.toDouble()) ?? stored.toDouble();
          for (final m in p.modulators) {
            if (m.type != 'random') {
              player.problem(
                'unsupported ${m.type} modulator on an effect '
                'in ${def.path}',
              );
              continue;
            }
            ui +=
                _rng.range(m.minimum, m.maximum) / 100 * (p.mapping?.span ?? 1);
          }
          final v = p.mapping?.map(ui) ?? ui;
          final strip = _strips[b.guid] ?? _inputBus;
          strip?.effect(fx['guid'] as String)?.set(n, v);
        }
      }
    }
  }

  /// A random modulator's draw [pct] (percent of [p]'s UI span) in property
  /// units relative to the UI centre (pitch: ±4.1667 % of 48 st = ±2 st, O).
  static double _uiOffset(PropertyDef p, double pct) {
    final m = p.mapping;
    if (m == null) return pct;
    return m.map(m.unmap(0) + pct / 100 * m.span) - m.map(m.unmap(0));
  }

  final EventPlayer player;
  final EventBank bank;
  final EventDef def;
  final Rng _rng;

  /// The sound programmer instruments play (a voice line).
  final PcmSource? programmer;

  /// The timeline position in 48 kHz samples.
  int cursor;
  bool _stopping = false, _done = false, _stolen = false;

  /// Frames into the declick (negative: frames before it starts).
  int _stopAt = 0;

  final _params = <String, double>{};
  final _paramByName = <String, ParameterDef>{};
  final _strips = <String, BusStrip>{};
  late final BusStrip _master;
  BusStrip? _inputBus;
  late final List<BusStrip> _order;
  final _props = <(String, int), PropertyDef>{};

  /// This block's sends into mixer returns outside the event, by path.
  final sendOutputs = <String, Float32List>{};
  final _voices = <_Sound>[];

  /// Master volume (dB) and pitch (semitones) from random modulators.
  double _baseDb = 0, _pitch = 0;

  /// The AHDSR on the master volume (UI units through [_envMap]).
  ModulatorDef? _env;
  PiecewiseMap? _envMap;

  /// Seconds since the start (the AHDSR's clock) and since the release
  /// began (null: not releasing).
  double _age = 0;
  double? _released;
  double _releaseFrom = 0;

  /// Pitched output: rendered frames not yet resampled, per output (main
  /// and each send path), and the read position in them.
  _Pitched? _pitched;
  final _asyncInside = <bool>[];
  final _locked = <_Locked?>[];
  final _sheetInside = <SheetPlacement>{};
  final _playlists = <String, int>{};

  /// Raw passes rendered (a stolen sound knows whether it has rendered
  /// this one).
  int _pass = 0;
  (TransitionDef, int)? _pending;

  String get outputPath => def.inputBus?.outputPath ?? 'bus:/';

  /// EventInstance volume (linear), ramped over a block.
  double volume = 1;
  double? _volume;

  /// Whether it has rendered: until then a volume is the one it starts
  /// with (the audio thread's start sets the channel's volume before
  /// `start()`, REPORT-bridge "Audio-thread start").
  bool get hasPlayed => _volume != null;
  bool get isDone => _done;

  /// The low-level channels it plays now (FMOD 1.06 has 64 real ones, the
  /// rest go virtual by audibility: not modelled, measured with
  /// [EventPlayer.peakChannels]): started sample voices, timelocked sounds
  /// under the cursor, and its nested events' channels.
  int get channels {
    if (_done) return 0;
    var n = 0;
    for (final l in _locked) {
      if (l != null) n++;
    }
    for (final v in _voices) {
      if (v.ended) continue;
      if (v is _Voice && v.delay == 0) n++;
      if (v is _Nested) n += v.event.channels;
    }
    return n;
  }

  /// Cut by its event's polyphony (it no longer counts against it).
  bool get isStolen => _stolen;

  /// Stopped by a newer instance past its event's polyphony: one mix block
  /// later it is cut with the declick.
  void steal() {
    if (_done || _stolen) return;
    _stolen = true;
    if (_stopping) return;
    _stopping = true;
    _stopAt = -_stealDelay;
  }

  /// Seconds left on the programmer sound (a dialog channel's length and
  /// position are its sound's: REPORT-bridge §2): its whole length before it
  /// starts, 0 once it has finished; null without one.
  double? get programmerLeft {
    final src = programmer;
    if (src == null) return null;
    for (final v in _voices.whereType<_Voice>()) {
      if (identical(v.reader.source, src)) {
        return math.max(0, src.frames - v.pos) / src.sampleRate;
      }
    }
    return _programmerStarted ? 0 : src.frames / src.sampleRate;
  }

  bool _programmerStarted = false;

  /// The event's position relative to the listener (FMOD Studio's 3D
  /// attributes, recomputed each update): direction in degrees (0 ahead,
  /// +90 right), distance and cone angle; null until set.
  (double, double, double)? spatial;

  /// Sets the event's relative position: its automatic distance parameters
  /// (type 1, clamped to their range; O: `sfx_TempleInt_Torch_lp` reads 0.5,
  /// 1, …, 8 then 10 for distances 0.5–30 on [0, 10]) and cone-angle
  /// parameters (type 2, the same way; O: `SFX_furnaceFire_3D`), its PAN
  /// DSPs, and its nested events (they play where their parent does).
  void setSpatial(double azimuth, double distance, [double cone = 0]) {
    spatial = (azimuth, distance, cone);
    for (final p in def.parameters) {
      if (p.type == 1) {
        _params[p.guid] = distance.clamp(p.minimum, p.maximum).toDouble();
      } else if (p.type == 2) {
        _params[p.guid] = cone.clamp(p.minimum, p.maximum).toDouble();
      }
    }
    for (final st in [..._order, ?_inputBus]) {
      for (final pan in st.pans) {
        pan
          ..azimuth = azimuth
          ..distance = distance;
      }
    }
    for (final v in _voices) {
      if (v is _Nested) v.event.setSpatial(azimuth, distance, cone);
      if (v is _SnapshotSound) v.snap?.setAuto(distance, cone);
    }
  }

  double parameter(String name) =>
      _params[_paramByName[name.toLowerCase()]?.guid] ?? 0;

  /// Sets a game parameter (clamped to its range, applied at the next
  /// render: seek speed 0); false for a name the event lacks.
  bool setParameter(String name, double value) {
    final p = _paramByName[name.toLowerCase()];
    if (p == null) return false;
    _params[p.guid] = value.clamp(p.minimum, p.maximum).toDouble();
    return true;
  }

  /// Stops: with [fade] and an AHDSR on the master volume, through its
  /// release (O: `AMB_FieldNightLoop` fades over its 1 s release, then
  /// ends); else after a short declick.
  void stop({bool fade = true}) {
    if (_stopping || _done || _released != null) return;
    final env = _env;
    if (fade && env != null && env.release > 0) {
      _releaseFrom = _envLevel(_age);
      _released = 0;
      return;
    }
    _stopping = true;
    _stopAt = 0;
  }

  /// The AHDSR's level (UI units) [t] seconds after the start, before any
  /// release.
  double _envLevel(double t) => ahdsrLevel(_env!, t);

  /// An AHDSR's level (UI units) [t] seconds after its start, before any
  /// release: linear segments (O: FMOD 1.06 ignores the attack shape; a
  /// pitch envelope's ramp is linear to 0.05 st).
  static double ahdsrLevel(ModulatorDef e, double t) {
    if (t < e.attack) return e.initial + (e.peak - e.initial) * t / e.attack;
    t -= e.attack;
    if (t < e.hold) return e.peak;
    t -= e.hold;
    if (t < e.decay) return e.peak + (e.sustain - e.peak) * t / e.decay;
    return e.sustain;
  }

  /// The master's modulated gain [dt] seconds into this block.
  double _envGain(double dt) {
    final e = _env;
    if (e == null) return 1;
    final r = _released;
    final ui = r == null
        ? _envLevel(_age + dt)
        : (r + dt >= e.release
              ? e.initial
              : _releaseFrom +
                    (e.initial - _releaseFrom) * (r + dt) / e.release);
    return dbToGain(_envMap?.map(ui) ?? ui);
  }

  /// Nested events take their parameter values from their stubs.
  void setParameterGuid(String guid, double value) {
    final p = def.parameters.where((p) => p.guid == guid).firstOrNull;
    if (p == null) return;
    _params[guid] = value.clamp(p.minimum, p.maximum).toDouble();
  }

  bool _holds(String? guid, double lo, double hi) {
    if (guid == null) return true;
    final v = _params[guid];
    return v != null && v >= lo && v <= hi;
  }

  /// Adds [frames] stereo frames of the event's output into [out]; sends to
  /// mixer returns land in [sendOutputs]. A pitched event (its master's
  /// pitch modulation, or an event instrument's pitch) plays its whole
  /// output resampled, as its channel group's pitch does [I: effects inside
  /// it are resampled too].
  void render(Float32List out, int frames) {
    sendOutputs.clear();
    if (_done || paused) return;
    if (_pitch == 0 && _pitched == null) {
      _renderRaw(out, frames);
      return;
    }
    final pt = _pitched ??= _Pitched(libm.dpow(2, _pitch / 12));
    pt.render(this, out, frames);
  }

  void _renderRaw(Float32List out, int frames) {
    sendOutputs.clear();
    if (_done) return;
    _pass++;
    for (final b in _strips.values) {
      b.begin(frames);
    }
    _inputBus?.begin(frames);
    _triggerSheets();
    _timeline(frames);
    // Sounds started while rendering (scatterer spawns) render this block.
    for (var k = 0; k < _voices.length; k++) {
      final v = _voices[k];
      v.pass = _pass;
      if (!v.render(this, frames)) v.ended = true;
    }
    _voices.removeWhere((v) => v.ended);
    // The instance volume (with the master's random volume and AHDSR) is
    // the master track's fader gain (BusStrip.faderFrom/To).
    final base = dbToGain(_baseDb);
    _master
      ..faderFrom = (_volume ?? volume) * base * _envGain(0)
      ..faderTo = volume * base * _envGain(frames / timelineRate);
    _volume = volume;
    for (final st in _order) {
      st.process(frames, _prop, this);
      if (identical(st, _master)) break;
      final to = _strips[st.def.output] ?? _master;
      to.add(st.output, frames, srcMono: st.outputMono);
    }
    var last = _master;
    if (_inputBus case final ib?) {
      ib.add(_master.output, frames, srcMono: _master.outputMono);
      ib.process(frames, _prop, this);
      last = ib;
    }
    final m = last.output;
    final up = last.outputMono ? upmixGain : 1.0;
    _age += frames / timelineRate;
    for (var i = 0; i < frames; i++) {
      var k = up;
      if (_stopping) {
        final left = _declick - _stopAt - i;
        k *= left <= 0 ? 0 : (left >= _declick ? 1 : left / _declick);
      }
      out[i * 2] += m[i * 2] * k;
      out[i * 2 + 1] += m[i * 2 + 1] * k;
    }
    if (_stopping) {
      _stopAt += frames;
      if (_stopAt >= _declick) _finish();
      return;
    }
    if (_released case final r?) {
      _released = r + frames / timelineRate;
      if (_released! >= _env!.release) _finish();
      return;
    }
    // An event plays on while its tracks' effects ring out (O: the Echo
    // return of `sfx_bigGhast_moan` repeats for 4 s after its sound).
    if (cursor >= def.timeline.length &&
        _voices.isEmpty &&
        _pending == null &&
        _order.every((s) => s.quiet) &&
        (_inputBus?.quiet ?? true)) {
      _finish();
    }
  }

  @override
  void send(String returnBus, String? returnPath, Float32List buf, bool mono) {
    final local = _strips[returnBus];
    if (local != null) {
      local.add(buf, buf.length ~/ 2, srcMono: mono);
      return;
    }
    final key = returnPath ?? returnBus;
    final o = sendOutputs.putIfAbsent(key, () => Float32List(buf.length));
    final k = mono ? upmixGain : 1.0;
    for (var i = 0; i < buf.length; i++) {
      o[i] += buf[i] * k;
    }
  }

  @override
  void sidechain(List<String> targets, Float32List buf) =>
      player.problem('sidechain inside an event: ${def.path}');

  /// An automated property's value now (mapped), or null.
  double? _prop(String owner, int index) => _automated(_props[(owner, index)]);

  void _finish() {
    _done = true;
    for (final v in _voices) {
      v.dispose();
    }
    _voices.clear();
  }

  // --- parameters and properties ---------------------------------------

  double _input(AutomationDef a) => a.onTimeline
      ? cursor.toDouble()
      : (_params[a.parameterGuid] ??
            _params[_paramByName[a.parameterName?.toLowerCase()]?.guid] ??
            0);

  /// [p]'s automated value in property units, or null when not automated.
  double? _automated(PropertyDef? p, [double Function(AutomationDef)? x]) {
    if (p == null || p.automation.isEmpty) return null;
    double? r;
    for (final a in p.automation) {
      final ui = a.curve.at((x ?? _input)(a));
      final v = p.mapping?.map(ui) ?? ui;
      r = r == null
          ? v
          : p.isVolume
          ? r + v
          : p.index == 4
          ? r * v
          : v;
    }
    return r;
  }

  // --- triggering --------------------------------------------------------

  /// Parameter-sheet instruments start when their parameter enters their
  /// range (default values included) and, with cutoff, stop when it leaves.
  void _triggerSheets() {
    for (final p in def.parameters) {
      final v = _params[p.guid] ?? p.defaultValue;
      for (final s in p.instruments) {
        final inside = s.contains(v);
        final was = _sheetInside.contains(s);
        if (inside && !was) {
          _sheetInside.add(s);
          _trigger(s.instrument, 0, owner: s);
        } else if (!inside && was) {
          _sheetInside.remove(s);
          _cut(s);
        }
      }
    }
  }

  /// [owner]'s trigger region was left: cutoff sounds end, nested events
  /// with cutoff stop, scatterers stop spawning.
  void _cut(Object owner) {
    for (final v in _voices) {
      if (v.owner == owner) v.untrigger();
    }
    _voices.removeWhere((v) => v.ended);
  }

  /// Starts [inst] at block frame [at]: its trigger chance and delay are
  /// drawn first [I: chance in %, delay in ms, uniform].
  void _trigger(InstrumentDef inst, int at, {required Object owner}) {
    if (inst.triggerChance < 100 && _rng.next() * 100 >= inst.triggerChance) {
      return;
    }
    if (inst.triggerDelayMax > 0 || inst.triggerDelayMin > 0) {
      final ms = _rng.range(inst.triggerDelayMin, inst.triggerDelayMax);
      at += (ms * timelineRate / 1000).round();
    }
    _play(
      inst,
      at,
      owner: owner,
      bus: _strips[inst.outputBus] ?? _master,
      cutoff: inst.cutoff,
    );
  }

  /// FMOD's instrument polyphony, counted per event instance (O: a limit
  /// on `Destr_Wood_LightDebris_01`'s instrument doesn't limit four
  /// instances): with [InstrumentDef.maxPolyphony] of its sounds live, a
  /// trigger fails (behaviour 0) or stops the oldest at block frame [at]
  /// (2) [I: as events and scatterer spawns do]. False: refused.
  bool _admit(InstrumentDef inst, int at) {
    _Sound? oldest;
    var live = 0;
    for (final v in _voices) {
      if (v.ended || v.stolen || !v.via.any((d) => identical(d, inst))) {
        continue;
      }
      oldest ??= v;
      live++;
    }
    if (live < inst.maxPolyphony) return true;
    switch (inst.polyphonyBehavior) {
      case 0:
        return false;
      case 2:
        oldest!.steal(this, at);
        return true;
      default:
        player.problem(
          'unsupported polyphony behaviour ${inst.polyphonyBehavior} '
          'in ${def.path}',
        );
        return true;
    }
  }

  /// Plays [inst] (single, programmer, multi, event or scatterer) into
  /// [bus] at block frame [at], with [volume] dB and [pitch] semitones from
  /// the instruments around it (a multi's or a scatterer's).
  void _play(
    InstrumentDef inst,
    int at, {
    required Object owner,
    required BusStrip bus,
    required bool cutoff,
    double volume = 0,
    double pitch = 0,
    (double, double)? pan,
    bool loop = false,
    double seekMs = 0,
    List<InstrumentDef> via = const [],
  }) {
    if (polyphonyLimited(inst.maxPolyphony) && !_admit(inst, at)) return;
    via = [...via, inst];
    volume += inst.volume + _modulation(inst, 0);
    pitch += inst.pitch + _modulation(inst, 1);
    seekMs += _startOffset(inst);
    loop = loop || inst.loopCount == -1;
    switch (inst.kind) {
      case 'multi':
        final e = _pick(inst);
        if (e == null) return;
        _play(
          e,
          at,
          owner: owner,
          bus: bus,
          cutoff: cutoff,
          volume: volume,
          pitch: pitch,
          pan: pan,
          loop: loop,
          seekMs: seekMs,
          via: via,
        );
        return;
      case 'scatterer':
        final sc = _Scatter(inst, bus, owner: owner, delay: at)..via = via;
        final pp = inst.property(1);
        for (final m in pp?.modulators ?? const <ModulatorDef>[]) {
          if (m.type == 'ahdsr') {
            sc
              ..env = m
              ..pitchProp = pp
              ..s0 = pitch;
          }
        }
        _voices.add(sc);
        return;
      case 'event':
        final nested = inst.nested;
        if (nested == null) return;
        if (nested.kind == 'snapshot') {
          _voices.add(
            _SnapshotSound(
              inst,
              nested,
              owner: owner,
              cutoff: cutoff,
              delay: at,
            )..via = via,
          );
          return;
        }
        final child = EventInstance(
          player,
          bank,
          nested,
          Rng((_rng.next() * 4294967296).floor()),
        );
        child.volume = dbToGain(volume);
        child._pitch += pitch;
        for (final (_, guid, initial) in inst.parameterStubs) {
          child.setParameterGuid(guid, initial);
        }
        if (spatial case (final a, final d, final c)) child.setSpatial(a, d, c);
        _voices.add(
          _Nested(child, inst, bus, owner: owner, cutoff: cutoff, delay: at)
            ..via = via,
        );
        return;
      case 'single' || 'programmer':
        break;
      default:
        player.problem('unsupported instrument ${inst.kind} in ${def.path}');
        return;
    }
    final PcmSource? src;
    if (inst.kind == 'programmer') {
      // Without a sound (non-dialog channels get none) it plays nothing.
      src = programmer;
      if (src == null) return;
      _programmerStarted = true;
    } else {
      final w = inst.waveform;
      if (w == null) return; // an empty single
      src = player.sample(bank, w);
      if (src == null) return;
    }
    _voices.add(
      _Voice(
          SourceReader(src),
          bus,
          rate: src.sampleRate / timelineRate * libm.dpow(2, pitch / 12),
          gain: dbToGain(volume),
          loop: loop,
          cutoff: cutoff,
          owner: owner,
          delay: at,
          pan: pan,
        )
        ..via = via
        ..pos = _seekFrames(src, seekMs),
    );
  }

  /// The start offset (property 9) of [inst] in ms: its initial seek
  /// position, moved by its random modulators by percent of the UI span (O:
  /// `SFX_Building_Explosions`' ricochet multi with the modulator fixed at
  /// 30, 45 and 60 starts its take 144,000, 216,000 and 288,000 samples in,
  /// modulo the take's length; −10 clamps to 0).
  double _startOffset(InstrumentDef inst) {
    final base = inst.initialSeekPosition;
    final p = inst.property(9);
    if (p == null || p.modulators.isEmpty) return base;
    final m = p.mapping;
    var ui = m?.unmap(base) ?? base;
    for (final mod in p.modulators) {
      if (mod.type != 'random') {
        player.problem('unsupported modulator ${mod.type} in ${def.path}');
        continue;
      }
      ui += _rng.range(mod.minimum, mod.maximum) / 100 * (m?.span ?? 1);
    }
    return m?.map(ui) ?? math.max(0, ui);
  }

  /// A start offset of [ms] into [src], in its frames: seeking past the
  /// end wraps (O).
  static double _seekFrames(PcmSource src, double ms) {
    if (ms <= 0 || src.frames <= 0) return 0;
    return (ms * src.sampleRate / 1000) % src.frames;
  }

  /// One scatterer spawn at block frame [at]: the scatterer's playlist entry
  /// (a multi, single or event) with the entry's random 3D offset turned
  /// into a pan and a distance gain.
  void _spawn(_Scatter sc, int at) {
    final inst = sc.inst;
    final e = _pick(inst);
    if (e == null) return;
    final n = _voices.length;
    _play(
      e,
      at,
      owner: sc,
      bus: sc.bus,
      cutoff: false,
      volume: inst.volume + _modulation(inst, 0),
      pitch: inst.pitch + _modulation(inst, 1),
      pan: _position(e),
    );
    for (var k = n; k < _voices.length; k++) {
      sc.live.add(_voices[k]);
    }
  }

  /// A spawned instrument's position: direction (property 5, UI 0–1 →
  /// ±180°), elevation (6, ±90°) and distance (7, around
  /// offset3dDistance), each moved by its random modulator. It pans by
  /// direction (from behind folded to the sides, linear in angle) at
  /// constant power, and its level is 0.5·min(1, 1/distance). [I: fitted to
  /// the oracle's `SFX_Bat_Scatter` over 300 s (140 spawns): its levels form
  /// the samples' two clusters ~15.5 dB under a centred mono sound, which a
  /// fixed distance of 3 with this gain gives and a distance drawn over the
  /// UI span (±1 UI unit) smears out; so the distance's random draw is read
  /// as a percentage of the distance. Pans spread evenly from left to right
  /// in both, independent of level. docs/formats/fmod-bank.md.] Null when
  /// the instrument has no 3D offset.
  (double, double)? _position(InstrumentDef inst) {
    final pd = inst.property(5), pe = inst.property(6), pr = inst.property(7);
    if (pd == null && pe == null && pr == null && inst.offset3dDistance == 0) {
      return null;
    }
    double draw(PropertyDef? p) {
      var pct = 0.0;
      for (final mod in p?.modulators ?? const <ModulatorDef>[]) {
        if (mod.type == 'random') pct += _rng.range(mod.minimum, mod.maximum);
      }
      return pct / 100;
    }

    final dir = draw(pd) * 360; // UI centre 0.5 = straight ahead
    draw(pe); // elevation: drawn, not heard in stereo [I]
    final dist = inst.offset3dDistance * (1 + draw(pr));
    var a = dir % 360;
    if (a > 180) a -= 360;
    final p = (a.abs() <= 90 ? a : (a > 0 ? 180 - a : -180 - a)) / 90;
    final g = 0.5 * (dist <= 1 ? 1.0 : 1 / math.min(dist, 20));
    final th = (p + 1) * math.pi / 4;
    return (libm.cos(th) * g, libm.sin(th) * g);
  }

  /// A multi's next entry: weighted random, never the previous pick when
  /// there is another (playMode 2), else in order [I].
  InstrumentDef? _pick(InstrumentDef multi) {
    final entries = multi.entries;
    if (entries.isEmpty) return null;
    final last = _playlists[multi.guid];
    int pick;
    if (multi.playMode == 2) {
      final pool = [
        for (var i = 0; i < entries.length; i++)
          if (entries.length == 1 || i != last) i,
      ];
      final total = pool.fold(0.0, (s, i) => s + entries[i].$1);
      var r = _rng.next() * total;
      pick = pool.last;
      for (final i in pool) {
        r -= entries[i].$1;
        if (r < 0) {
          pick = i;
          break;
        }
      }
    } else {
      pick = last == null ? 0 : (last + 1) % entries.length;
    }
    _playlists[multi.guid] = pick;
    return entries[pick].$2;
  }

  /// Random modulation of property [index] on [inst], drawn now: volume in
  /// dB, pitch as ±percent of 48 semitones (O).
  double _modulation(InstrumentDef inst, int index) {
    final p = inst.property(index);
    if (p == null) return 0;
    var sum = 0.0;
    for (final m in p.modulators) {
      if (m.type == 'ahdsr' && index == 1 && inst.kind == 'scatterer') {
        continue; // _Scatter plays it
      }
      if (m.type != 'random') {
        player.problem('unsupported modulator ${m.type} in ${def.path}');
        continue;
      }
      final u = _rng.range(m.minimum, m.maximum);
      sum += index == 0 ? u : u / 100 * _pitchSpan;
    }
    return sum;
  }

  // --- the timeline ------------------------------------------------------

  /// Advances the cursor over [frames]: loop regions, transition markers and
  /// quantized transition regions jump it; timelocked instruments render
  /// from its position; async ones start when it enters them.
  void _timeline(int frames) {
    final tl = def.timeline;
    // A timelocked instrument at the cursor whose data is still loading
    // holds the timeline (as FMOD 1.06 holds a stream's).
    for (final (k, p) in tl.placements.indexed) {
      if (!p.timelocked || cursor < p.start || cursor >= p.end) continue;
      final s = _locked[k] ??= _lock(p);
      if (s != null && !pcmReady(s.reader.source)) return;
    }
    _evaluateRegions();
    var f = 0;
    var jumps = 0;
    var arrived = true;
    while (f < frames) {
      final c = cursor;
      if (c >= tl.length && _pending == null) {
        _enterAsync(c, 0, f, arrived);
        break;
      }
      var m = frames - f;
      int? jumpAt, dest;
      void consider(int offset, int to) {
        if (offset >= 0 &&
            offset <= m &&
            (jumpAt == null || offset < jumpAt!)) {
          jumpAt = offset;
          dest = to;
        }
      }

      if (jumps < 8) {
        for (final t in tl.transitions) {
          if (t.isLoop) {
            if (c < t.end &&
                t.end <= c + m &&
                _holds(t.conditionParameter, t.conditionMin, t.conditionMax)) {
              consider(t.end - c, t.destination);
            }
          } else if (t.isMarker) {
            if (t.start >= c &&
                t.start < c + m &&
                !(arrived && jumps > 0 && t.start == c) &&
                _holds(t.conditionParameter, t.conditionMin, t.conditionMax)) {
              consider(t.start - c, t.destination);
            }
          }
        }
        if (_pending case (final t, final at)) {
          if (at >= c && at < c + m) consider(at - c, t.destination);
        }
      }
      if (c + m > tl.length && jumpAt == null) m = tl.length - c;
      final run = jumpAt ?? m;
      _enterAsync(c, run, f, arrived);
      _renderLocked(c, run, f);
      f += run;
      if (jumpAt != null) {
        _leaveAsync(c + run, dest!);
        cursor = dest!;
        if (_pending?.$1.destination == dest) _pending = null;
        jumps++;
        arrived = true;
      } else {
        cursor = c + run;
        arrived = false;
        if (run == 0) break;
      }
    }
    // Async instruments the cursor ran past.
    for (final (k, p) in tl.placements.indexed) {
      if (!p.timelocked &&
          _asyncInside[k] &&
          !(cursor >= p.start && cursor < p.end)) {
        _asyncInside[k] = false;
        _cut(p);
      }
    }
  }

  /// Latches a quantized transition when its region holds the cursor and its
  /// condition holds; drops it when the condition stops holding.
  void _evaluateRegions() {
    final c = cursor;
    if (_pending case (final t, _)) {
      if (!_holds(t.conditionParameter, t.conditionMin, t.conditionMax)) {
        _pending = null;
      }
    }
    if (_pending != null) return;
    for (final t in def.timeline.transitions) {
      if (t.isLoop || t.isMarker) continue;
      if (c < t.start || c >= t.end) continue;
      if (!_holds(t.conditionParameter, t.conditionMin, t.conditionMax)) {
        continue;
      }
      final at = t.unit == 0 ? c : _grid(t, c + transitionLookahead);
      if (at < t.end) {
        _pending = (t, at);
        return;
      }
    }
  }

  /// The first quantization point of [t] at or after [x].
  int _grid(TransitionDef t, double x) {
    final markers = def.timeline.tempo;
    final m = markers.lastWhere(
      (m) => m.position <= x,
      orElse: () => markers.isEmpty ? _defaultTempo : markers.first,
    );
    final quarter = 60 / m.tempo * timelineRate;
    final unit = switch (t.unit) {
      1 => quarter * 4 / m.beatUnit * m.beatsPerBar,
      2 => quarter / 2,
      _ => quarter,
    };
    final step = unit * math.max(1, t.multiplier);
    final k = ((x - m.position) / step - 1e-9).ceil();
    return (m.position + k * step).round();
  }

  static final _defaultTempo = TempoMarker.fromJson(const {'tempo': 120});

  void _enterAsync(int c, int run, int at, bool arrived) {
    for (final (k, p) in def.timeline.placements.indexed) {
      if (p.timelocked) continue;
      final inside = c >= p.start && c < p.end;
      if (inside && !_asyncInside[k]) {
        _asyncInside[k] = true;
        _trigger(p.instrument, at, owner: p);
      } else if (!inside && p.start > c && p.start < c + run) {
        _asyncInside[k] = true;
        _trigger(p.instrument, at + p.start - c, owner: p);
      }
    }
  }

  /// A jump from [from] to [to]: async instruments left behind are cut (with
  /// cutoff) and re-arm.
  void _leaveAsync(int from, int to) {
    for (final (k, p) in def.timeline.placements.indexed) {
      if (p.timelocked || !_asyncInside[k]) continue;
      if (to >= p.start && to < p.end && from <= p.end) continue;
      _asyncInside[k] = false;
      _cut(p);
    }
  }

  /// Timelocked instruments over timeline [c, c + run) at block frame [at]:
  /// each plays from (position − box start), its waveform repeating, cut at
  /// its box end.
  void _renderLocked(int c, int run, int at) {
    if (run <= 0) return;
    for (final (k, p) in def.timeline.placements.indexed) {
      if (!p.timelocked) continue;
      final lo = math.max(c, p.start), hi = math.min(c + run, p.end);
      if (lo >= hi) {
        if (c >= p.end || c + run <= p.start) _locked[k] = null;
        continue;
      }
      final s = _locked[k] ??= _lock(p);
      if (s == null) continue;
      final n = hi - lo;
      Float32List? gains;
      final fade = p.instrument.property(4);
      if (fade != null && fade.automation.isNotEmpty) {
        gains = Float32List(n);
        for (var i = 0; i < n; i++) {
          final x = (lo + i).toDouble();
          gains[i] = _automated(fade, (a) => a.onTimeline ? x : _input(a))!;
        }
      }
      final (fk, down) = _format(s.reader.source, s.bus);
      // The waveform repeats to fill its box (a 3 s loop on a 10.2 s box
      // plays on without a gap) [O: FMOD 1.06, `SFX_Waterfall` plays
      // continuously, `SFX_metal_move_1` repeats its 0.41 s sound over its
      // 1.41 s box; loop_count is 0 on both].
      final len = s.reader.source.frames;
      var pos = (lo - p.start) * s.rate + s.seek;
      var done = 0;
      while (done < n) {
        var m = n - done;
        if (len > 0) {
          if (pos >= len) pos %= len;
          final fit = ((len - pos) / s.rate).ceil();
          if (fit < m) m = fit;
        }
        s.reader.addInto(
          s.bus.input,
          at + lo - c + done,
          m,
          pos,
          s.rate,
          g0: s.gain * fk,
          g1: s.gain * fk,
          gains: gains == null
              ? null
              : Float32List.sublistView(gains, done, done + m),
          downmix: down,
        );
        pos += m * s.rate;
        done += m;
      }
    }
  }

  _Locked? _lock(Placement p) {
    final inst = p.instrument;
    if (inst.kind != 'single') {
      player.problem('unsupported timelocked ${inst.kind} in ${def.path}');
      return null;
    }
    final w = inst.waveform;
    if (w == null) return null;
    final src = player.sample(bank, w);
    if (src == null) return null;
    final pitch = inst.pitch + _modulation(inst, 1);
    final volume = _automated(inst.property(0)) ?? inst.volume;
    final gain = dbToGain(volume + _modulation(inst, 0));
    return _Locked(
      SourceReader(src),
      _strips[inst.outputBus] ?? _master,
      src.sampleRate / timelineRate * libm.dpow(2, pitch / 12),
      gain,
      _seekFrames(src, _startOffset(inst)),
    );
  }
}

/// A source into a strip: mono into stereo upmixes; stereo into mono
/// downmixes (BusStrip's rule).
(double, bool) _format(PcmSource src, BusStrip bus) {
  final mono = src.channels == 1;
  if (mono && !bus.mono) return (upmixGain, false);
  if (!mono && bus.mono) return (1, true);
  return (1, false);
}

class _Locked {
  _Locked(this.reader, this.bus, this.rate, this.gain, this.seek);
  final SourceReader reader;
  final BusStrip bus;
  final double rate, gain;

  /// The start offset in source frames (property 9).
  final double seek;
}

/// Something an instrument trigger started: a sample voice, a nested event
/// or a scatterer.
abstract class _Sound {
  _Sound(this.owner, {required this.cutoff});
  final Object owner;
  final bool cutoff;
  bool ended = false;

  /// The instruments it was played through (a multi, then its entry…), for
  /// their polyphony.
  List<InstrumentDef> via = const [];

  /// Stopped by a polyphony limit (no longer counted), and the instance's
  /// raw pass it last rendered in.
  bool stolen = false;
  int pass = 0;

  /// Stopped by a polyphony limit at block frame [at] of [i]'s pass.
  void steal(EventInstance i, int at) => stolen = ended = true;

  /// Renders this block; false once finished.
  bool render(EventInstance i, int frames);

  /// Its instance finished.
  void dispose() {}

  /// Its trigger region was left.
  void untrigger() {
    if (cutoff) ended = true;
  }
}

/// A triggered (async, parameter-sheet or spawned) sample playing to its end.
class _Voice extends _Sound {
  _Voice(
    this.reader,
    this.bus, {
    required this.rate,
    required this.gain,
    required this.loop,
    required bool cutoff,
    required Object owner,
    required this.delay,
    this.pan,
  }) : super(owner, cutoff: cutoff);
  final SourceReader reader;
  final BusStrip bus;
  final double rate, gain;
  final bool loop;

  /// Left/right gains replacing the mono upmix (a spawned sound's 3D
  /// position), or null.
  final (double, double)? pan;
  int delay;
  double pos = 0;

  /// Semitones on top of [rate] this block: a scatterer's pitch envelope
  /// moving its spawn.
  double bend = 0;

  /// A stolen voice's declick: the pass frame it starts at (this pass or,
  /// once rendered, the next one's start) and the frames of it done.
  int? fadeFrom;
  int faded = 0;

  @override
  void steal(EventInstance i, int at) {
    stolen = true;
    // Not started yet: it never sounds.
    if (delay > at || !pcmReady(reader.source)) {
      ended = true;
      return;
    }
    fadeFrom = pass == i._pass ? 0 : at;
  }

  @override
  bool render(EventInstance i, int frames) {
    if (ended) return false;
    // Its data is still loading: it starts late, from its first sample.
    if (!pcmReady(reader.source)) {
      delay = math.max(0, delay - frames);
      return true;
    }
    final at = delay;
    delay = 0;
    if (at >= frames) {
      delay = at - frames;
      return true;
    }
    final r = bend == 0 ? rate : rate * libm.dpow(2, bend / 12);
    var (k, down) = _format(reader.source, bus);
    var gl = 1.0, gr = 1.0;
    if (pan case (final l, final r)) {
      if (bus.mono) {
        // A mono bus hears the distance only.
        k *= math.sqrt(l * l + r * r);
      } else {
        // Mono sources pan at constant power; stereo ones balance (×√2).
        final s = reader.source.channels == 1 ? 1.0 : math.sqrt2;
        k = 1;
        gl = l * s;
        gr = r * s;
      }
    }
    final from = fadeFrom;
    if (from != null) {
      // Up to the fade at full gain, then 64 frames down to silence (O:
      // FMOD's stolen spawns fade within ~2–3 ms) [I: linear].
      final f0 = math.max(at, from);
      if (f0 > at) {
        final next = reader.addInto(
          bus.input,
          at,
          f0 - at,
          pos,
          r,
          g0: gain * k,
          g1: gain * k,
          loop: loop,
          downmix: down,
          panL: gl,
          panR: gr,
        );
        if (next == null) return false;
        pos = next;
      }
      final n = math.min(frames - f0, _declick - faded);
      final next = reader.addInto(
        bus.input,
        f0,
        n,
        pos,
        r,
        g0: gain * k * (1 - faded / _declick),
        g1: gain * k * (1 - (faded + n) / _declick),
        loop: loop,
        downmix: down,
        panL: gl,
        panR: gr,
      );
      faded += n;
      fadeFrom = 0;
      if (next == null || faded >= _declick) return false;
      pos = next;
      return true;
    }
    final next = reader.addInto(
      bus.input,
      at,
      frames - at,
      pos,
      r,
      g0: gain * k,
      g1: gain * k,
      loop: loop,
      downmix: down,
      panL: gl,
      panR: gr,
    );
    if (next == null) return false;
    pos = next;
    return true;
  }
}

/// An event instrument's nested event, rendered into the instrument's bus;
/// its parameter stubs follow the instrument's automation.
class _Nested extends _Sound {
  _Nested(
    this.event,
    this.inst,
    this.bus, {
    required Object owner,
    required bool cutoff,
    required this.delay,
  }) : super(owner, cutoff: cutoff);
  final EventInstance event;
  final InstrumentDef inst;
  final BusStrip bus;
  int delay;
  Float32List _buf = Float32List(0);

  @override
  void untrigger() {
    // [I] an event instrument left with cutoff stops its event (fading).
    if (cutoff) event.stop();
  }

  @override
  void steal(EventInstance i, int at) {
    stolen = true;
    event.stop(fade: false);
  }

  @override
  bool render(EventInstance i, int frames) {
    if (ended) return false;
    if (delay >= frames) {
      delay -= frames;
      return true;
    }
    final at = delay;
    delay = 0;
    for (final (index, guid, _) in inst.parameterStubs) {
      final v = i._automated(inst.property(index));
      if (v != null) event.setParameterGuid(guid, v);
    }
    final n = frames - at;
    if (_buf.length != n * 2) {
      _buf = Float32List(n * 2);
    } else {
      _buf.fillRange(0, _buf.length, 0);
    }
    event.render(_buf, n);
    final input = bus.input;
    if (bus.mono) {
      for (var f = 0; f < n; f++) {
        final m = (_buf[f * 2] + _buf[f * 2 + 1]) * upmixGain;
        input[(at + f) * 2] += m;
        input[(at + f) * 2 + 1] += m;
      }
    } else {
      for (var f = 0; f < n * 2; f++) {
        input[at * 2 + f] += _buf[f];
      }
    }
    for (final MapEntry(:key, :value) in event.sendOutputs.entries) {
      final o = i.sendOutputs.putIfAbsent(key, () => Float32List(frames * 2));
      for (var f = 0; f < value.length; f++) {
        o[at * 2 + f] += value[f];
      }
    }
    return !event.isDone;
  }
}

/// A scatterer: spawns its playlist's entries, the first at once, then
/// after uniform random intervals (seconds), while triggered; at most
/// maxSpawnPolyphony spawned sounds live at a time (a spawn past it is
/// skipped [I]); spawnCount 0 spawns without limit. Spawned sounds play
/// on when it stops (O: `SFX_Bat_Scatter` respawns at once each time its
/// loop re-enters it; `Pig_Idle_Multi_Close` spawns 2.9–4.3 s apart for a
/// 2.8–4.6 s interval).
/// An event instrument on a snapshot: the snapshot applies to the mixer
/// while the instrument plays, at the instrument's snapshot intensity, with
/// its stubs (initial values, then their automation) and its automatic
/// parameters from the event's 3D position; it stops when the instrument
/// is cut or its event ends (107's InVR/OutOfVR, docs/formats/fmod-bank.md
/// "Snapshot instruments").
class _SnapshotSound extends _Sound {
  _SnapshotSound(
    this.inst,
    this.def, {
    required Object owner,
    required bool cutoff,
    required this.delay,
  }) : super(owner, cutoff: cutoff);
  final InstrumentDef inst;
  final EventDef def;
  int delay;
  SnapshotInstance? snap;

  void _end() {
    ended = true;
    snap?.stop();
  }

  @override
  void untrigger() {
    if (cutoff) _end();
  }

  @override
  void steal(EventInstance i, int at) {
    stolen = true;
    _end();
  }

  @override
  void dispose() => snap?.stop();

  @override
  bool render(EventInstance i, int frames) {
    if (ended) {
      snap?.stop();
      return false;
    }
    if (delay >= frames) {
      delay -= frames;
      return true;
    }
    delay = 0;
    var s = snap;
    if (s == null) {
      s = snap = i.player.startSnapshot?.call(def);
      if (s == null) return false;
      s.scale = inst.snapshotIntensity / 100;
      for (final (_, guid, initial) in inst.parameterStubs) {
        s.setParameterGuid(guid, initial);
      }
      if (i.spatial case (_, final d, final c)) s.setAuto(d, c);
    }
    for (final (index, guid, _) in inst.parameterStubs) {
      final v = i._automated(inst.property(index));
      if (v != null) s.setParameterGuid(guid, v);
    }
    return true;
  }
}

class _Scatter extends _Sound {
  _Scatter(this.inst, this.bus, {required Object owner, required this.delay})
    : super(owner, cutoff: false);
  final InstrumentDef inst;
  final BusStrip bus;
  final live = <_Sound>[];

  /// Frames from this block's start to the next spawn.
  int delay;
  int spawned = 0;
  bool stopped = false;

  /// An AHDSR on its pitch (`amb_Wool`), its property and the pitch it was
  /// played at (semitones); seconds since it started and into its release
  /// (null: not releasing), the level the release started from, and
  /// scatterer-time frames to the next spawn (null: not started).
  ModulatorDef? env;
  PropertyDef? pitchProp;
  double s0 = 0, age = 0, releaseFrom = 0;
  double? released, clock;

  /// The envelope's level now (percent of the pitch's UI span).
  double get _level {
    final e = env!, r = released;
    if (r == null) return EventInstance.ahdsrLevel(e, age);
    return releaseFrom * (1 - r / e.release);
  }

  @override
  void untrigger() {
    final e = env;
    if (e != null && e.release > 0) {
      if (released == null) {
        releaseFrom = _level;
        released = 0;
      }
      return;
    }
    stopped = true;
  }

  @override
  void steal(EventInstance i, int at) => stolen = stopped = true;

  @override
  bool render(EventInstance i, int frames) {
    if (stopped) return false;
    if (env != null) return _renderEnv(i, frames);
    while (delay < frames) {
      if (inst.spawnCount > 0 && spawned >= inst.spawnCount) {
        stopped = true;
        return false;
      }
      live.removeWhere((v) => v.ended || v.stolen);
      final max = inst.maxSpawnPolyphony;
      if (max > 0 && live.length >= max && inst.spawnPolyphonyBehavior == 2) {
        // O: `WLA_Crowd_Laugh_soft_disperse` at max 1 cuts the older
        // spawn as the new one starts (behaviour 0 skips the new one).
        live.removeAt(0).steal(i, delay);
      }
      if (max <= 0 || live.length < max) {
        spawned++;
        i._spawn(this, delay);
      }
      final s = i._rng.range(inst.spawnIntervalMin, inst.spawnIntervalMax);
      delay += math.max(1, (s * timelineRate).round());
    }
    delay -= frames;
    return true;
  }

  /// With a pitch AHDSR (O, the oracle's `amb_Wool` with the envelope
  /// patched: per-block playback positions): the level is percent of the
  /// pitch's UI span (−50 → −24 st), linear; it adds to the pitch the
  /// scatterer played at and the sum stays within the property's range
  /// (±24 st); it moves the live spawns as they play; the spawn clock runs
  /// at that pitch (spawns 7.2–9.6 s apart came 3.8–4.6 s apart at +11 st);
  /// leaving its region releases it from its level to 0 over the release
  /// time, spawning on, then it stops.
  bool _renderEnv(EventInstance i, int frames) {
    final e = env!;
    final r = released;
    if (r != null && r >= e.release) {
      stopped = true;
      return false;
    }
    final p = pitchProp!;
    final pts = p.mapping?.points ?? const <(double, double)>[];
    var st = s0 + EventInstance._uiOffset(p, _level);
    if (pts.isNotEmpty) st = st.clamp(pts.first.$2, pts.last.$2).toDouble();
    final bend = st - s0;
    final rate = libm.dpow(2, st / 12);
    if (delay >= frames && clock == null) {
      delay -= frames;
      return true;
    }
    var c = clock ?? delay * rate;
    final avail = frames * rate;
    while (c < avail) {
      if (inst.spawnCount > 0 && spawned >= inst.spawnCount) {
        stopped = true;
        return false;
      }
      final at = (c / rate).floor();
      live.removeWhere((v) => v.ended || v.stolen);
      final max = inst.maxSpawnPolyphony;
      if (max > 0 && live.length >= max && inst.spawnPolyphonyBehavior == 2) {
        live.removeAt(0).steal(i, at);
      }
      if (max <= 0 || live.length < max) {
        spawned++;
        i._spawn(this, at);
      }
      final s = i._rng.range(inst.spawnIntervalMin, inst.spawnIntervalMax);
      c += math.max(1, (s * timelineRate).round());
    }
    clock = c - avail;
    for (final v in i._voices) {
      if (v is _Voice && v.owner == this && !v.ended) v.bend = bend;
    }
    if (r == null) {
      age += frames / timelineRate;
    } else {
      released = r + frames / timelineRate;
    }
    return true;
  }
}

/// An event's output played at a pitch ratio: the event renders ahead by
/// the ratio, and each output (its bus and every send) is read back with
/// linear interpolation.
class _Pitched {
  _Pitched(this.ratio);
  final double ratio;

  /// Frames rendered but not yet consumed, per output ('' = the bus).
  final _held = <String, Float32List>{};
  int _count = 0;
  double _pos = 0;

  void render(EventInstance e, Float32List out, int frames) {
    final need = (_pos + (frames - 1) * ratio).floor() + 2;
    if (need > _count) {
      final n = need - _count;
      final main = Float32List(n * 2);
      e._renderRaw(main, n);
      _append('', main, n);
      for (final MapEntry(:key, :value) in e.sendOutputs.entries) {
        _append(key, value, n);
      }
      for (final k in _held.keys) {
        // Outputs this block didn't reach hold silence.
        if (_held[k]!.length < (_count + n) * 2) _append(k, null, n);
      }
      _count += n;
    }
    final sends = <String, Float32List>{};
    for (final MapEntry(:key, :value) in _held.entries) {
      final o = key.isEmpty ? out : (sends[key] = Float32List(frames * 2));
      var p = _pos;
      for (var f = 0; f < frames; f++) {
        final k = p.floor(), fr = p - k;
        for (var c = 0; c < 2; c++) {
          final a = value[k * 2 + c], b = value[(k + 1) * 2 + c];
          o[f * 2 + c] += a + (b - a) * fr;
        }
        p += ratio;
      }
    }
    e.sendOutputs
      ..clear()
      ..addAll(sends);
    final end = _pos + frames * ratio;
    final drop = math.min(end.floor(), _count);
    for (final k in _held.keys) {
      final v = _held[k]!;
      _held[k] = Float32List.sublistView(
        Float32List.fromList(v.sublist(drop * 2, _count * 2)),
      );
    }
    _count -= drop;
    _pos = end - drop;
  }

  void _append(String key, Float32List? data, int n) {
    final old = _held[key] ?? Float32List(_count * 2);
    final v = Float32List(old.length + n * 2)..setAll(0, old);
    if (data != null) v.setRange(old.length, old.length + n * 2, data);
    _held[key] = v;
  }
}
