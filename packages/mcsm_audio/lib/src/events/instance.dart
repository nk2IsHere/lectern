import 'dart:math' as math;
import 'dart:typed_data';

import '../mixer/strip.dart';
import '../pcm_source.dart';
import 'curve.dart';
import 'model.dart';
import 'player.dart';
import 'rng.dart';
import 'voice.dart';

/// Quantized transitions take a grid point only when their condition holds at
/// least this long before it (O: 0.459–0.502 s on `mus_autoChickenFarm`).
const transitionLookahead = 0.48 * timelineRate;

/// The pitch span (semitones) a random pitch modulator's percent refers to
/// (O: ±4.1667 → ±2 st).
const _pitchSpan = 48.0;

const _declick = 64;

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
  }

  final EventPlayer player;
  final EventBank bank;
  final EventDef def;
  final Rng _rng;

  /// The sound programmer instruments play (a voice line).
  final PcmSource? programmer;

  /// The timeline position in 48 kHz samples.
  int cursor;
  bool _stopping = false, _done = false;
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
  final _voices = <_Voice>[];
  final _asyncInside = <bool>[];
  final _locked = <_Locked?>[];
  final _sheetInside = <SheetPlacement>{};
  final _playlists = <String, int>{};
  (TransitionDef, int)? _pending;

  String get outputPath => def.inputBus?.outputPath ?? 'bus:/';

  /// EventInstance volume (linear), ramped over a block.
  double volume = 1;
  double? _volume;
  bool get isDone => _done;

  /// Seconds left on the programmer sound (a dialog channel's length and
  /// position are its sound's: REPORT-bridge §2): its whole length before it
  /// starts, 0 once it has finished; null without one.
  double? get programmerLeft {
    final src = programmer;
    if (src == null) return null;
    for (final v in _voices) {
      if (identical(v.reader.source, src)) {
        return math.max(0, src.frames - v.pos) / src.sampleRate;
      }
    }
    return _programmerStarted ? 0 : src.frames / src.sampleRate;
  }

  bool _programmerStarted = false;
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

  /// Stops after a short declick (no AHDSR in S1's slice: [fade] changes
  /// nothing yet).
  void stop({bool fade = true}) {
    if (_stopping || _done) return;
    _stopping = true;
    _stopAt = 0;
  }

  bool _holds(String? guid, double lo, double hi) {
    if (guid == null) return true;
    final v = _params[guid];
    return v != null && v >= lo && v <= hi;
  }

  /// Adds [frames] stereo frames of the event's output into [out]; sends to
  /// mixer returns land in [sendOutputs].
  void render(Float32List out, int frames) {
    sendOutputs.clear();
    if (_done || paused) return;
    for (final b in _strips.values) {
      b.begin(frames);
    }
    _inputBus?.begin(frames);
    _triggerSheets();
    _timeline(frames);
    for (final v in [..._voices]) {
      if (!v.render(this, frames)) _voices.remove(v);
    }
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
    final v0 = _volume ?? volume, v1 = volume;
    _volume = volume;
    for (var i = 0; i < frames; i++) {
      var k = up * (v0 + (v1 - v0) * (i / frames));
      if (_stopping) {
        final left = _declick - _stopAt - i;
        k *= left <= 0 ? 0 : left / _declick;
      }
      out[i * 2] += m[i * 2] * k;
      out[i * 2 + 1] += m[i * 2 + 1] * k;
    }
    if (_stopping) {
      _stopAt += frames;
      if (_stopAt >= _declick) _finish();
      return;
    }
    if (cursor >= def.timeline.length && _voices.isEmpty && _pending == null) {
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

  void _cut(Object owner) {
    for (final v in _voices) {
      if (v.owner == owner && v.cutoff) v.ended = true;
    }
    _voices.removeWhere((v) => v.ended);
  }

  /// Starts [inst] (a single, multi or programmer) at block frame [at].
  void _trigger(InstrumentDef inst, int at, {required Object owner}) {
    final bus = _strips[inst.outputBus] ?? _master;
    var volume = inst.volume + _modulation(inst, 0);
    var pitch = inst.pitch + _modulation(inst, 1);
    var play = inst;
    switch (inst.kind) {
      case 'multi':
        final e = _pick(inst);
        if (e == null) return;
        play = e;
        volume += e.volume + _modulation(e, 0);
        pitch += e.pitch + _modulation(e, 1);
      case 'single' || 'programmer':
        break;
      default:
        player.problem('unsupported instrument ${inst.kind} in ${def.path}');
        return;
    }
    final PcmSource? src;
    if (play.kind == 'programmer') {
      // Without a sound (non-dialog channels get none) it plays nothing.
      src = programmer;
      if (src == null) return;
      _programmerStarted = true;
    } else if (play.kind == 'single') {
      final w = play.waveform;
      if (w == null) return; // an empty single
      src = player.sample(bank, w);
      if (src == null) return;
    } else {
      player.problem('unsupported instrument ${play.kind} in ${def.path}');
      return;
    }
    _voices.add(
      _Voice(
        SourceReader(src),
        bus,
        rate: src.sampleRate / timelineRate * math.pow(2, pitch / 12),
        gain: dbToGain(volume),
        loop: inst.loopCount == -1 || play.loopCount == -1,
        cutoff: inst.cutoff,
        owner: owner,
        delay: at,
      ),
    );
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
  /// each plays from (position − box start), cut at its box end.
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
      s.reader.addInto(
        s.bus.input,
        at + lo - c,
        n,
        (lo - p.start) * s.rate,
        s.rate,
        g0: s.gain * fk,
        g1: s.gain * fk,
        gains: gains,
        downmix: down,
      );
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
    return _Locked(
      SourceReader(src),
      _strips[inst.outputBus] ?? _master,
      src.sampleRate / timelineRate * math.pow(2, pitch / 12),
      dbToGain(volume + _modulation(inst, 0)),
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
  _Locked(this.reader, this.bus, this.rate, this.gain);
  final SourceReader reader;
  final BusStrip bus;
  final double rate, gain;
}

/// A triggered (async or parameter-sheet) instrument playing to its end.
class _Voice {
  _Voice(
    this.reader,
    this.bus, {
    required this.rate,
    required this.gain,
    required this.loop,
    required this.cutoff,
    required this.owner,
    required this.delay,
  });
  final SourceReader reader;
  final BusStrip bus;
  final double rate, gain;
  final bool loop, cutoff;
  final Object owner;
  int delay;
  double pos = 0;
  bool ended = false;

  /// False once finished.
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
    final (k, down) = _format(reader.source, bus);
    final next = reader.addInto(
      bus.input,
      at,
      frames - at,
      pos,
      rate,
      g0: gain * k,
      g1: gain * k,
      loop: loop,
      downmix: down,
    );
    if (next == null) return false;
    pos = next;
    return true;
  }
}
