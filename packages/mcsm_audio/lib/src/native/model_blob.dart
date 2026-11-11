import 'dart:convert';
import 'dart:typed_data';

import '../engine/slice_audio.dart';
import '../events/curve.dart';
import '../events/formats.dart';
import '../events/model.dart';
import '../mixer/dsp_reverb.dart';

/// The slice's audio model for the native mixer (mcsm_audio_out
/// `native/mixer`, src/model.rs reads it): the banks as this package parsed
/// them, so defaults, sort orders and lookup rules stay Dart's. Strings are
/// interned; little-endian; lists are a count then their items.
///
/// Events come in [EventPlayer]'s lookup order (the first bank with a path
/// wins), snapshots in [MixerGraph]'s (the last wins), waveforms once per
/// [EventPlayer.sample] key, the mixer's buses with their strings-bank paths.
Uint8List nativeModelBlob(SliceAudio audio) => _Writer(audio).build();

class _Writer {
  _Writer(this.audio);
  final SliceAudio audio;

  final _strings = <String, int>{};
  final _body = BytesBuilder();
  final _scratch = ByteData(8);
  final _waves = <String, int>{};
  final _waveOut = BytesBuilder();
  EventBank? _bank;

  int str(String? s) =>
      s == null ? -1 : _strings.putIfAbsent(s, () => _strings.length);

  void i32(int v, [BytesBuilder? b]) {
    _scratch.setInt32(0, v, Endian.little);
    (b ?? _body).add(_scratch.buffer.asUint8List(0, 4));
  }

  void i64(int v, [BytesBuilder? b]) {
    _scratch.setInt64(0, v, Endian.little);
    (b ?? _body).add(_scratch.buffer.asUint8List(0, 8));
  }

  void f64(double v, [BytesBuilder? b]) {
    _scratch.setFloat64(0, v, Endian.little);
    (b ?? _body).add(_scratch.buffer.asUint8List(0, 8));
  }

  void u8(bool v, [BytesBuilder? b]) => (b ?? _body).addByte(v ? 1 : 0);

  void s(String? v) => i32(str(v));

  void list<T>(List<T> items, void Function(T) f) {
    i32(items.length);
    items.forEach(f);
  }

  Uint8List build() {
    // Names the engine looks up.
    for (final n in ['stop trigger', 'bus:/', 'MBUS']) {
      str(n);
    }
    final taps = SfxReverb.earlyTaps;
    final events = <String, (EventBank, EventDef)>{};
    for (final b in audio.banks) {
      for (final MapEntry(:key, :value) in b.byPath.entries) {
        events.putIfAbsent(key, () => (b, value));
      }
    }
    final snaps = <String, (EventBank, EventDef)>{};
    for (final b in audio.banks) {
      for (final d in b.byPath.values) {
        if (d.kind == 'snapshot' && d.path != null) {
          snaps.putIfAbsent(d.path!, () => (b, d));
        }
      }
    }
    // Body: taps, events, snapshots, buses (waveforms are collected on the
    // way and written before them).
    list(taps, (t) {
      f64(t.$1);
      f64(t.$2);
      f64(t.$3);
    });
    i32(events.length);
    for (final MapEntry(:key, value: (b, d)) in events.entries) {
      s(key);
      _bank = b;
      event(d);
    }
    i32(snaps.length);
    for (final MapEntry(:key, value: (b, d)) in snaps.entries) {
      s(key);
      _bank = b;
      event(d);
    }
    final buses = (audio.mixerBank?.mixer?['buses'] as List? ?? const [])
        .cast<Map>();
    i32(buses.length);
    for (final j in buses) {
      final def = BusDef.fromJson(j.cast());
      bus(
        def,
        path: audio.names[def.guid],
        v109: (audio.mixerBank?.formatVersion ?? 0) >= 0x58,
      );
    }
    final out = BytesBuilder();
    i32(0x584D434D, out);
    i32(1, out);
    i32(_strings.length, out);
    for (final k in _strings.keys) {
      final b = utf8.encode(k);
      i32(b.length, out);
      out.add(b);
    }
    i32(_waves.length, out);
    out.add(_waveOut.takeBytes());
    out.add(_body.takeBytes());
    return out.takeBytes();
  }

  int wave(WaveformDef w) {
    final b = _bank!;
    final key = '${b.name}/${w.file ?? w.name}${w.streamed ? '#stream' : ''}';
    final known = _waves[key];
    if (known != null) return known;
    final o = _waveOut;
    final f = w.file;
    final has = f != null && b.dir != null;
    i32(str(has ? '${b.dir}/$f' : ''), o);
    i32(str('${w.file ?? w.name}'), o);
    i32(str(b.name), o);
    u8(has, o);
    u8(w.streamed, o);
    u8(f != null && f.toLowerCase().endsWith('.ogg'), o);
    i64(w.frames, o);
    i64(w.rate, o);
    i64(w.channels, o);
    return _waves[key] = _waves.length;
  }

  void curve(Curve c) => list(c.points, (p) {
    f64(p.$1);
    f64(p.$2);
    f64(p.$3);
  });

  void prop(PropertyDef p) {
    i64(p.index);
    i64(p.type);
    i64(p.method);
    final m = p.mapping;
    u8(m != null);
    if (m != null) {
      list(m.points, (q) {
        f64(q.$1);
        f64(q.$2);
      });
    }
    list(p.automation, (a) {
      u8(a.onTimeline);
      s(a.parameterGuid);
      s(a.parameterName?.toLowerCase());
      curve(a.curve);
    });
    list(p.modulators, (m) {
      i32(switch (m.type) {
        'random' => 0,
        'ahdsr' => 1,
        _ => 2,
      });
      s(m.type);
      for (final v in [
        m.minimum,
        m.maximum,
        m.initial,
        m.peak,
        m.sustain,
        m.attack,
        m.hold,
        m.decay,
        m.release,
      ]) {
        f64(v);
      }
    });
  }

  /// createDsp's choice (mcsm_mixer dsp::* kinds), −1 for none.
  static int dspKind(Json fx) => switch (fx['kind']) {
    'builtin' => switch (fx['dspType']) {
      3 => 0,
      5 => 1,
      6 => 2,
      8 => 3,
      14 => 12,
      9 => 4,
      12 => 5,
      11 => 6,
      18 => 7,
      19 => 8,
      22 => 9,
      27 => 10,
      28 => 11,
      36 => 13,
      33 => 14,
      35 => 15,
      _ => -1,
    },
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Tremolo') => 9,
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Distortion') => 4,
    _ => -1,
  };

  void effect(Json fx) {
    i32(switch (fx['kind']) {
      'send' => 0,
      'sidechain' => 1,
      'builtin' => 2,
      'plugin' => 3,
      _ => 4,
    });
    s(fx['guid'] as String);
    u8(fx['bypass'] == true);
    u8(fx['prefader'] == true);
    u8(fx['active'] == false);
    i64((fx['dspType'] as num?)?.toInt() ?? -1);
    i32(dspKind(fx));
    s('${fx['dspType'] ?? fx['plugin'] ?? fx['name']}');
    s(fx['returnBus'] as String?);
    s(fx['returnPath'] as String?);
    f64(((fx['level'] as num?) ?? -80).toDouble());
    list((fx['targets'] as List? ?? const []).cast<String>(), s);
    list((fx['parameters'] as List? ?? const []).cast<Map>(), (p) {
      i64((p['type'] as num?)?.toInt() ?? -1);
      final v = p['value'];
      u8(v is num);
      f64(v is num ? v.toDouble() : 0);
      u8(v == true);
      u8('${p['data']}'.startsWith('01'));
    });
    list([
      for (final j in (fx['properties'] as List? ?? const []).cast<Map>())
        PropertyDef.fromJson(j.cast()),
    ], prop);
  }

  /// [format]: the channel format an S2 event strip runs in
  /// (EventFormats; 0: its layout's).
  /// [v109]: from an FMOD 1.09 bank (S2).
  void bus(BusDef b, {String? path, int format = 0, bool v109 = false}) {
    s(b.guid);
    s(b.kind);
    s(b.output);
    s(b.outputPath);
    s(path);
    f64(b.volume);
    f64(b.pitch);
    i64(b.inputChannelLayout);
    i64(format);
    u8(v109);
    list(b.effects, effect);
    list(b.properties, prop);
  }

  void inst(InstrumentDef d) {
    s(d.guid);
    i32(switch (d.kind) {
      'single' => 0,
      'multi' => 1,
      'scatterer' => 2,
      'programmer' => 3,
      'event' => 4,
      _ => 5,
    });
    s(d.kind);
    f64(d.volume);
    f64(d.pitch);
    i64(d.loopCount);
    i64(d.flags);
    s(d.outputBus);
    list(d.properties, prop);
    final w = d.waveform;
    i32(w == null ? -1 : wave(w));
    f64(d.triggerChance);
    f64(d.triggerDelayMin);
    f64(d.triggerDelayMax);
    f64(d.offset3dDistance);
    f64(d.initialSeekPosition);
    i64(d.leftTrim);
    f64(d.snapshotIntensity);
    f64(d.spawnIntervalMin);
    f64(d.spawnIntervalMax);
    i64(d.spawnCount);
    i64(d.maxSpawnPolyphony);
    i64(d.spawnPolyphonyBehavior);
    i64(polyphonyLimited(d.maxPolyphony) ? d.maxPolyphony : 0);
    i64(d.polyphonyBehavior);
    i64(d.playMode);
    final n = d.nested;
    u8(n != null);
    if (n != null) event(n);
    list(d.parameterStubs, (st) {
      i64(st.$1);
      s(st.$2);
      f64(st.$3);
    });
    list(d.entries, (e) {
      f64(e.$1);
      inst(e.$2);
    });
  }

  void event(EventDef d) {
    s(d.guid);
    s(d.path);
    s(d.kind);
    u8(d.kind == 'snapshot');
    u8(d.isOneshot);
    i64(polyphonyLimited(d.maxPolyphony) ? d.maxPolyphony : 0);
    i64(d.polyphonyBehavior);
    final ib = d.inputBus;
    final f = d.stripFormats;
    final v = d.fmod109;
    u8(ib != null);
    if (ib != null) bus(ib, format: f[ib.guid] ?? 0, v109: v);
    bus(d.masterTrack, format: f[d.masterTrack.guid] ?? 0, v109: v);
    list(d.tracks, (b) => bus(b, format: f[b.guid] ?? 0, v109: v));
    list(d.returns, (b) => bus(b, format: f[b.guid] ?? 0, v109: v));
    list(d.parameters, (p) {
      s(p.guid);
      s(p.name.toLowerCase());
      f64(p.minimum);
      f64(p.maximum);
      f64(p.defaultValue);
      i32(p.type);
      list(p.instruments, (sp) {
        f64(sp.start);
        f64(sp.length);
        inst(sp.instrument);
      });
    });
    final tl = d.timeline;
    list(tl.placements, (p) {
      i64(p.start);
      i64(p.length);
      u8(p.timelocked);
      u8(_bank!.fills(p.instrument));
      inst(p.instrument);
    });
    i64(tl.end);
    i64(tl.length);
    list(tl.tempo, (t) {
      i64(t.position);
      f64(t.tempo);
      i64(t.beatsPerBar);
      i64(t.beatUnit);
    });
    list(tl.transitions, (t) {
      u8(t.isLoop);
      u8(t.isMarker);
      i64(t.start);
      i64(t.end);
      i64(t.destination);
      s(t.conditionParameter);
      f64(t.conditionMin);
      f64(t.conditionMax);
      i64(t.unit);
      i64(t.multiplier);
    });
    // SnapshotInstance's view (empty for events).
    final snap =
        (d.json['snapshot'] as Map?)?.cast<String, Object?>() ?? const {};
    i64((snap['priority'] as num?)?.toInt() ?? 0);
    f64(((snap['intensity'] as num?)?.toDouble() ?? 100) / 100);
    final snapProps = [
      for (final p in (snap['properties'] as List? ?? const []).cast<Map>())
        PropertyDef.fromJson(p.cast()),
    ];
    list((snap['entries'] as List? ?? const []).cast<Map>(), (e) {
      s(e['target'] as String);
      i64((e['propertyIndex'] as num).toInt());
      f64((e['value'] as num).toDouble());
      // SnapshotInstance.automation.
      final auto = snapProps
          .where((p) => p.index == e['id'] && p.automation.isNotEmpty)
          .firstOrNull;
      u8(auto != null);
      if (auto != null) prop(auto);
    });
    final intensity = snapProps.where((p) => p.index == 3).firstOrNull;
    u8(intensity != null);
    if (intensity != null) prop(intensity);
    final byName = <String, int>{};
    for (final (i, p) in d.parameters.indexed) {
      byName[p.name.toLowerCase()] = i;
    }
    list(byName.entries.toList(), (e) {
      s(e.key);
      i32(e.value);
    });
  }
}
