import 'package:prismarine_audio/prismarine_audio.dart';

/// An `events.json` record.
typedef Json = Map<String, Object?>;

double _d(Object? v, [double or = 0]) => v is num ? v.toDouble() : or;
int _i(Object? v, [int or = 0]) => v is num ? v.toInt() : or;
List<Json> _list(Object? v) => [
  for (final e in (v as List?) ?? const []) (e as Map).cast<String, Object?>(),
];

/// A polyphony limit that limits: FMOD stores "none" as 2147483647.
bool polyphonyLimited(int max) => max > 0 && max < 0x7fffffff;

/// FMOD's root bus, the master bus's path in the strings bank. An event
/// without an input bus plays into it.
const fmodRootBus = 'bus:/';

/// The bank format version from which a bank is FMOD 1.09's, 0x58 for S2's
/// banks against 0x3F for S1's 1.06 ones (formats/telltale/fmod-bank.md).
const fmod109Version = 0x58;

/// Reads FMOD Studio's records in a bank's `events.json` (fmod_bank
/// `resolveEvents`) into the engine's model. [v109] marks an FMOD 1.09 bank
/// (S2), whose behaviour differs from 1.06 in fields of the model, namely
/// `Placement.fill`, `EventDef.oneShot` and `DspEffect.passAtTop`
/// (docs/formats/telltale/fmod-runtime.md).
class FmodModel {
  FmodModel({
    required this.bank,
    this.dir,
    this.v109 = false,
    void Function(String message)? problem,
  }) : _problem = problem;

  /// The bank's name and directory (waveform `file`s are relative to it).
  final String bank;
  final String? dir;
  final bool v109;
  final void Function(String)? _problem;

  EventDef event(Json j) {
    final path = j['path'] as String?;
    final timeline = j['timeline'] == null
        ? TimelineDef.empty
        : this.timeline((j['timeline'] as Map).cast());
    final kind = j['kind'] as String? ?? 'event';
    final (max, mode) = _polyphony(
      _i(j['maxPolyphony']),
      _i(j['polyphonyLimitBehavior']),
      path,
    );
    return EventDef(
      guid: j['guid'] as String,
      path: path,
      kind: kind == 'snapshot' ? EventKind.mixState : EventKind.event,
      inputBus: j['inputBus'] == null
          ? null
          : bus((j['inputBus'] as Map).cast()),
      masterTrack: bus((j['masterTrack'] as Map).cast()),
      tracks: [for (final t in _list(j['tracks'])) bus(t)],
      returns: [for (final t in _list(j['returns'])) bus(t)],
      parameters: [for (final p in _list(j['parameters'])) parameter(p)],
      timeline: timeline,
      maxPolyphony: max,
      polyphonyMode: mode,
      oneShot: _oneShot(timeline),
      userProperties: {
        for (final u in _list(j['userProperties']))
          if (u['name'] case final String n) n: _d(u['value']),
      },
      mixState: kind == 'snapshot' ? mixState(j) : null,
    );
  }

  /// FMOD's isOneshot: the event can end by itself (no loop region and no
  /// endlessly looping instrument) [I]. In 1.09 a looping timelocked
  /// instrument ends with its box: S2's timelocked singles with loop count
  /// −1 leave their events one-shot [O: FMOD 1.09 isOneshot, `ui_press`,
  /// `sfx_punch_touch_poke_light_cloth_5`].
  bool _oneShot(TimelineDef t) =>
      !t.transitions.any((t) => t.isLoop) &&
      !t.placements.any(
        (p) => p.instrument.loopCount == -1 && !(p.timelocked && v109),
      );

  /// FMOD's event and instrument polyphony behaviours. 0 fails a new start
  /// and 2 stops the oldest (O, docs/formats/fmod-bank.md "Polyphony").
  /// Another behaviour admits every start and is reported.
  (int, PolyphonyMode) _polyphony(int max, int behaviour, String? path) {
    if (!polyphonyLimited(max)) return (0, PolyphonyMode.failNew);
    switch (behaviour) {
      case 0:
        return (max, PolyphonyMode.failNew);
      case 2:
        return (max, PolyphonyMode.stealOldest);
      default:
        _problem?.call('unsupported polyphony behaviour $behaviour in $path');
        return (0, PolyphonyMode.failNew);
    }
  }

  MixStateDef mixState(Json j) {
    final s = (j['snapshot'] as Map?)?.cast<String, Object?>() ?? const {};
    final props = [for (final p in _list(s['properties'])) property(p)];
    return MixStateDef(
      priority: _i(s['priority']),
      intensity: _d(s['intensity'], 100) / 100,
      // An entry's automation is the property whose index is the entry's id.
      entries: [
        for (final e in _list(s['entries']))
          MixEntry(
            target: e['target'] as String,
            property: (e['propertyIndex'] as num).toInt(),
            value: (e['value'] as num).toDouble(),
            automation: props
                .where((p) => p.index == e['id'] && p.automation.isNotEmpty)
                .firstOrNull,
          ),
      ],
      intensityProperty: props
          .where((p) => p.index == Prop.intensity)
          .firstOrNull,
    );
  }

  StripDef bus(Json j) => StripDef(
    guid: j['guid'] as String,
    master: j['kind'] == 'MBUS',
    output: j['output'] as String?,
    outputPath: j['outputPath'] as String?,
    volume: _d(j['volume']),
    pitch: _d(j['pitch']),
    // FMOD_SPEAKERMODE of the bus's input: 2 mono, 3 stereo, 4 quad, 6 5.1.
    layout: switch (_i(j['inputChannelLayout'], 3)) {
      2 => ChannelLayout.mono,
      4 => ChannelLayout.quad,
      6 => ChannelLayout.surround51,
      _ => ChannelLayout.stereo,
    },
    effects: [for (final fx in _list(j['effects'])) effect(fx)],
    properties: [for (final p in _list(j['properties'])) property(p)],
  );

  EffectDef effect(Json fx) {
    final guid = fx['guid'] as String;
    final bypass = fx['bypass'] == true, prefader = fx['prefader'] == true;
    final props = [for (final p in _list(fx['properties'])) property(p)];
    final label = '${fx['dspType'] ?? fx['plugin'] ?? fx['name']}';
    switch (fx['kind']) {
      case 'send':
        return SendEffect(
          guid: guid,
          returnBus: fx['returnBus'] as String,
          returnPath: fx['returnPath'] as String?,
          level: _d(fx['level'], -80),
          bypass: bypass,
          prefader: prefader,
          properties: props,
        );
      case 'sidechain':
        return SidechainTap(
          guid: guid,
          targets: [...(fx['targets'] as List? ?? const []).cast<String>()],
          active: fx['active'] != false,
          label: label,
          bypass: bypass,
          prefader: prefader,
          properties: props,
        );
    }
    final ps = _list(fx['parameters']);
    final kind = _effectKind(fx);
    return DspEffect(
      guid: guid,
      kind: kind,
      label: label,
      params: [
        for (final p in ps)
          switch (p['type']) {
            0 || 1 => EffectParam.number((p['value'] as num).toDouble()),
            2 => EffectParam.toggle(p['value'] == true),
            _ => const EffectParam.none(),
          },
      ],
      // The compressor's sidechain blob: int enable.
      sidechainInput:
          kind == EffectKind.compressor &&
          ps.length > 5 &&
          ps[5]['type'] == 3 &&
          '${ps[5]['data']}'.startsWith('01'),
      // FMOD 1.06 bypasses the lowpass at 22000 Hz (O); 1.09 doesn't, so an
      // S2 event's "LowPass CutOff" at its default still filters [O: FMOD
      // 1.09, 22000 Hz renders as the two biquads to 1e-6].
      passAtTop: !v109,
      bypass: bypass,
      prefader: prefader,
      properties: props,
    );
  }

  /// FMOD_DSP_TYPE of a built-in effect, and the plugins with a built-in
  /// twin.
  static EffectKind? _effectKind(Json fx) => switch (fx['kind']) {
    'builtin' => switch (fx['dspType']) {
      3 => EffectKind.lowpass,
      5 => EffectKind.highpass,
      6 => EffectKind.echo,
      8 => EffectKind.flange,
      9 => EffectKind.distortion,
      11 => EffectKind.limiter,
      12 => EffectKind.parametricEq,
      14 => EffectKind.chorus,
      18 => EffectKind.compressor,
      19 => EffectKind.reverb,
      22 => EffectKind.tremolo,
      27 => EffectKind.pan,
      28 => EffectKind.threeBandEq,
      33 => EffectKind.channelMix,
      35 => EffectKind.objectPan,
      36 => EffectKind.multibandEq,
      _ => null,
    },
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Tremolo') =>
      EffectKind.tremolo,
    'plugin' when '${fx['plugin']} ${fx['name']}'.contains('Distortion') =>
      EffectKind.distortion,
    _ => null,
  };

  /// A PROP: automation curves (from parameters or the timeline) and
  /// modulators on one property index of its owner; type 1 is a volume.
  PropertyDef property(Json j) => PropertyDef(
    index: _i(j['index']),
    isVolume: _i(j['type']) == 1,
    mapping: j['mapping'] == null
        ? null
        : PiecewiseMap([
            for (final p in (j['mapping'] as List).cast<List>())
              (_d(p[0]), _d(p[1])),
          ]),
    automation: [
      for (final a in _list(j['automation']))
        AutomationDef(
          onTimeline: ((a['input'] as Map?)?['kind']) == 'timeline',
          parameterGuid: (a['input'] as Map?)?['guid'] as String?,
          parameterName: (a['input'] as Map?)?['name'] as String?,
          curve: Curve.fromJson(_list(a['curve'])),
        ),
    ],
    modulators: [
      for (final m in _list(j['modulators']))
        ModulatorDef(
          type: m['type'] as String? ?? '?',
          minimum: _d(m['minimum']),
          maximum: _d(m['maximum']),
          initial: _d(m['initial']),
          peak: _d(m['peak']),
          sustain: _d(m['sustain']),
          attack: _d(m['attack']),
          hold: _d(m['hold']),
          decay: _d(m['decay']),
          release: _d(m['release']),
        ),
    ],
  );

  WaveformDef waveform(Json j, {required bool streamed}) {
    final file = j['file'] as String?;
    final label = '${file ?? j['name']}';
    return WaveformDef(
      key: '$bank/$label${streamed ? '#stream' : ''}',
      path: file != null && dir != null ? '$dir/$file' : null,
      label: '$label ($bank)',
      frames: _i(j['frames']),
      rate: _i(j['rate'], timelineRate),
      channels: _i(j['channels'], 1),
      streamed: streamed,
    );
  }

  InstrumentDef instrument(Json j) {
    // FMOD's instrument kinds by the engine's names.
    final kind = switch (j['kind'] as String) {
      'single' => 'sample',
      'multi' => 'playlist',
      'programmer' => 'slot',
      final k => k,
    };
    final (max, mode) = _polyphony(
      _i(j['maxPolyphony']),
      _i(j['polyphonyLimitBehavior']),
      null,
    );
    return InstrumentDef(
      guid: j['guid'] as String,
      kind: kind,
      volume: _d(j['volume']),
      pitch: _d(j['pitch']),
      loopCount: _i(j['loopCount']),
      // Flag bit 0: cutoff (stops when its trigger region is left) [I].
      cutoff: _i(j['flags']) & 1 != 0,
      outputBus: (j['output'] as Map?)?['bus'] as String?,
      properties: [for (final p in _list(j['properties'])) property(p)],
      // WAIB loading mode 2: FMOD streams it (formats/telltale/fmod-bank.md).
      waveform: j['waveform'] is Map
          ? waveform(
              (j['waveform'] as Map).cast(),
              streamed: j['legacyLoadingMode'] == 2,
            )
          : null,
      triggerChance: _d(j['triggerChancePercent'], 100),
      triggerDelayMin: _d(j['triggerDelayMin']),
      triggerDelayMax: _d(j['triggerDelayMax']),
      offset3dDistance: _d(j['offset3dDistance']),
      initialSeekPosition: _d(j['initialSeekPosition']),
      leftTrim: _i(j['leftTrimOffset']),
      mixStateIntensity: _d(j['snapshotIntensity'], 100),
      spawnIntervalMin: _d(j['spawnIntervalMin']),
      spawnIntervalMax: _d(j['spawnIntervalMax']),
      spawnCount: _i(j['spawnCount']),
      maxSpawnPolyphony: _i(j['maxSpawnPolyphony']),
      // A spawn past the limit: 2 stops the oldest live spawn, any other
      // behaviour skips the spawn (O).
      spawnPolyphonyMode: _i(j['spawnPolyphonyLimitBehavior']) == 2
          ? PolyphonyMode.stealOldest
          : PolyphonyMode.failNew,
      maxPolyphony: max,
      polyphonyMode: mode,
      nested: j['event'] is Map && (j['event'] as Map)['masterTrack'] != null
          ? event((j['event'] as Map).cast())
          : null,
      parameterStubs: [
        for (final st in _list(j['parameterStubs']))
          (
            _i(st['stubIndex']),
            st['parameter'] as String? ?? '',
            _d(st['initialValue'] ?? st['initial']),
          ),
      ],
      shuffle: _i((j['playlist'] as Map?)?['playMode']) == 2,
      entries: [
        for (final e in _list((j['playlist'] as Map?)?['entries']))
          (_d(e['weight'], 1), instrument((e['instrument'] as Map).cast())),
      ],
    );
  }

  /// A timelocked waveform repeats to fill a longer box: always in 1.06
  /// [O: FMOD 1.06, `SFX_Waterfall`], in 1.09 only when it loops (loop
  /// count −1) [O: FMOD 1.09, `source_bat_idle3` plays its 0.11 s once on
  /// its 0.25 s box; I: the looping case, no S2 box is longer than its
  /// looping sound by more than 10 ms].
  bool fills(InstrumentDef inst) => !v109 || inst.loopCount == -1;

  TimelineDef timeline(Json j) => TimelineDef(
    placements: [
      for (final p in _list(j['instruments']))
        () {
          final inst = instrument((p['instrument'] as Map).cast());
          return Placement(
            start: _i(p['start']),
            length: _i(p['length']),
            timelocked: p['timelocked'] == true,
            fill: fills(inst),
            instrument: inst,
          );
        }(),
    ],
    end: _i(j['end']),
    tempo: [
      for (final t in _list(j['tempoMarkers']))
        TempoMarker(
          position: _i(t['position']),
          tempo: _d(t['tempo'], 120),
          beatsPerBar: _i(t['timeSignatureA'], 4),
          beatUnit: _i(t['timeSignatureB'], 4),
        ),
    ],
    transitions: [
      for (final t in _list(j['transitions']))
        TransitionDef(
          isLoop: (t['kind'] as String? ?? 'transition') == 'loop',
          start: _i(t['start']),
          end: _i(t['end']),
          destination: _i(t['destinationPosition']),
          conditionParameter: (t['condition'] as Map?)?['parameter'] as String?,
          conditionMin: _d((t['condition'] as Map?)?['minimum']),
          conditionMax: _d((t['condition'] as Map?)?['maximum'], 1),
          unit: _i((t['quantization'] as Map?)?['unit']),
          multiplier: _i((t['quantization'] as Map?)?['multiplier']),
          chancePercent: _d(t['chancePercent'], 100),
        ),
    ],
  );

  /// FMOD_STUDIO_PARAMETER_TYPE: 0 game-controlled, 1 distance, 2 cone
  /// angle.
  ParameterDef parameter(Json j) => ParameterDef(
    guid: j['guid'] as String,
    name: j['name'] as String? ?? '',
    kind: switch (_i(j['type'])) {
      0 => ParameterKind.game,
      1 => ParameterKind.distance,
      2 => ParameterKind.cone,
      _ => ParameterKind.other,
    },
    minimum: _d(j['minimum']),
    maximum: _d(j['maximum'], 1),
    defaultValue: _d(j['defaultValue']),
    seekSpeed: _d(j['seekSpeed']),
    instruments: [
      for (final s in _list(j['instruments']))
        SheetPlacement(
          start: _d(s['start']),
          length: _d(s['length']),
          instrument: instrument((s['instrument'] as Map).cast()),
        ),
    ],
  );

  /// The Master Bank's mixer (events.json `mixer`), with the strings bank's
  /// paths by GUID.
  MixerDef mixer(Json mixer, Map<String, String> paths) {
    for (final v in _list(mixer['vcas'])) {
      if (_d(v['volume']) != 0) {
        _problem?.call('VCA ${v['guid']} at ${v['volume']} dB is not applied');
      }
    }
    return MixerDef(
      buses: [for (final b in _list(mixer['buses'])) bus(b)],
      paths: paths,
    );
  }
}

/// One `events.json` event record as the model, outside a bank.
EventDef fmodEvent(Json j, {bool v109 = false}) =>
    FmodModel(bank: '', v109: v109).event(j);

/// The file a waveform of a bank's record came from, as its key holds it.
String fmodWaveformFile(WaveformDef w) {
  final k = w.key.substring(w.key.indexOf('/') + 1);
  return k.endsWith('#stream') ? k.substring(0, k.length - 7) : k;
}
