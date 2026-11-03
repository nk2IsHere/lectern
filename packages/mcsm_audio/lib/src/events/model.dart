import 'dart:convert';
import 'dart:io';

import 'curve.dart';

/// The 48 kHz timeline unit (docs/formats/fmod-bank.md, P).
const timelineRate = 48000;

typedef Json = Map<String, Object?>;

double _d(Object? v, [double or = 0]) => v is num ? v.toDouble() : or;
int _i(Object? v, [int or = 0]) => v is num ? v.toInt() : or;
List<Json> _list(Object? v) => [
  for (final e in (v as List?) ?? const []) (e as Map).cast<String, Object?>(),
];

/// One bank's `events.json` (fmod_bank `resolveEvents`), with its directory for
/// waveform files.
class EventBank {
  EventBank.fromJson(
    Json json, {
    required this.name,
    this.dir,
    this.formatVersion = 0x3F,
  }) : mixer = (json['mixer'] as Map?)?.cast<String, Object?>() {
    for (final e in _list(json['events'])) {
      final d = EventDef.fromJson(e);
      if (formatVersion >= 0x58) _mark109(d);
      byGuid[d.guid] = d;
      if (d.path != null) byPath[d.path!] = d;
    }
  }

  /// Loads `<dir>/events.json`, and the bank's format version from
  /// `<dir>/bank.json` when there is one.
  factory EventBank.load(String dir) {
    final json =
        jsonDecode(File('$dir/events.json').readAsStringSync()) as Json;
    var version = 0x3F;
    final info = File('$dir/bank.json');
    if (info.existsSync()) {
      final v = (jsonDecode(info.readAsStringSync()) as Json)['formatVersion'];
      if (v is List && v.isNotEmpty) version = (v.first as num).toInt();
    }
    return EventBank.fromJson(
      json,
      name: dir.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last,
      dir: dir,
      formatVersion: version,
    );
  }

  /// [d] and its nested events come from a 1.09 bank.
  static void _mark109(EventDef d) {
    d.fmod109 = true;
    void inst(InstrumentDef i) {
      if (i.nested case final n?) _mark109(n);
      for (final (_, e) in i.entries) {
        inst(e);
      }
    }

    for (final p in d.timeline.placements) {
      inst(p.instrument);
    }
    for (final pa in d.parameters) {
      for (final sp in pa.instruments) {
        inst(sp.instrument);
      }
    }
  }

  /// The bank's FileVersion: 0x3F for S1's FMOD 1.06 banks, 0x58 for S2's
  /// 1.09 ones (formats/telltale/fmod-bank.md).
  final int formatVersion;

  /// A timelocked waveform repeats to fill a longer box: always in 1.06
  /// [O: FMOD 1.06, `SFX_Waterfall`], in 1.09 only when it loops (loop
  /// count −1) [O: FMOD 1.09, `source_bat_idle3` plays its 0.11 s once on
  /// its 0.25 s box; I: the looping case, no S2 box is longer than its
  /// looping sound by more than 10 ms].
  bool fills(InstrumentDef inst) =>
      formatVersion < 0x58 || inst.loopCount == -1;

  final String name;

  /// The mixer graph (buses, VCAs, sidechains) this bank defines; the
  /// Master Bank's is the game's mixer.
  final Json? mixer;

  /// The bank's directory (waveform `file`s are relative to it).
  final String? dir;
  final byPath = <String, EventDef>{};
  final byGuid = <String, EventDef>{};
}

/// The event a LanguageRes plays when its speaker has no `Voice Speaker -
/// Dialog Event` (nor a 3D one in use). GameApp.exe then plays the line's sound
/// as a low-level 2D FMOD channel in the channel group of `bus:/Voice` (see
/// formats/telltale/sound-runtime.md, "Empty Dialog Event: a low-level
/// channel"). The port plays it as this synthetic event:
/// `event:/Langs/Character 2D`'s programmer instrument on its LangRes Trigger
/// sheet, with no effects, sends or parameters of its own, its input bus
/// feeding `bus:/Voice` (not `bus:/Voice/Langs`), so the line is mixed as the
/// low-level channel is: mono upmixed at √½ a side, the channel volume as the
/// fader, then bus:/Voice and on.
const lowLevelVoicePath = 'event:/~low-level/Voice';

/// Adds the [lowLevelVoicePath] event to the bank holding `event:/Langs/
/// Character 2D`, its input bus feeding the bus [voiceBus] (`bus:/Voice`'s
/// GUID). Does nothing when either is missing.
void addLowLevelVoice(List<EventBank> banks, String? voiceBus) {
  if (voiceBus == null) return;
  for (final b in banks) {
    final c2d = b.byPath['event:/Langs/Character 2D'];
    if (c2d == null || b.byPath.containsKey(lowLevelVoicePath)) continue;
    final c = jsonDecode(jsonEncode(c2d.json)) as Json;
    const ibus = 'f1000000-0000-4000-8000-00000000107b';
    const master = 'f2000000-0000-4000-8000-00000000107b';
    final tracks = _list(c['tracks']);
    // The instrument's track (Character 2D's carries its 2D panner) without
    // effects; with no track, the master.
    final track = tracks.isEmpty
        ? master
        : 'f3000000-0000-4000-8000-00000000107b';
    final lang = [
      for (final p in _list(c['parameters']))
        if (p['name'] == 'LangRes Trigger')
          {
            ...p,
            'instruments': [
              for (final i in _list(p['instruments']))
                {
                  ...i,
                  'instrument': {
                    ...(i['instrument']! as Map).cast<String, Object?>(),
                    'output': {
                      ...((i['instrument']! as Map)['output'] as Map)
                          .cast<String, Object?>(),
                      'bus': track,
                    },
                  },
                },
            ],
          },
    ];
    Json bus(Object? from, String guid, Json more) => {
      ...(from! as Map).cast<String, Object?>(),
      'guid': guid,
      'effects': const <Object?>[],
      'sends': const <Object?>[],
      'properties': const <Object?>[],
      ...more,
    };
    final d = EventDef.fromJson({
      ...c,
      'guid': 'f0000000-0000-4000-8000-00000000107b',
      'path': lowLevelVoicePath,
      'userProperties': const <Object?>[],
      'inputBus': bus(c['inputBus'], ibus, {
        'output': voiceBus,
        'outputPath': 'bus:/Voice',
      }),
      'masterTrack': bus(c['masterTrack'], master, {}),
      'tracks': [
        if (tracks.isNotEmpty) bus(tracks.first, track, {'output': master}),
      ],
      'returns': const <Object?>[],
      'properties': const <Object?>[],
      'parameters': lang,
    });
    b.byPath[lowLevelVoicePath] = d;
    b.byGuid[d.guid] = d;
    return;
  }
}

class EventDef {
  EventDef.fromJson(Json j)
    : guid = j['guid'] as String,
      path = j['path'] as String?,
      kind = j['kind'] as String? ?? 'event',
      inputBus = j['inputBus'] == null
          ? null
          : BusDef.fromJson((j['inputBus'] as Map).cast()),
      masterTrack = BusDef.fromJson((j['masterTrack'] as Map).cast()),
      tracks = [for (final t in _list(j['tracks'])) BusDef.fromJson(t)],
      returns = [for (final t in _list(j['returns'])) BusDef.fromJson(t)],
      properties = [
        for (final p in _list(j['properties'])) PropertyDef.fromJson(p),
      ],
      parameters = [
        for (final p in _list(j['parameters'])) ParameterDef.fromJson(p),
      ],
      timeline = j['timeline'] == null
          ? TimelineDef.empty
          : TimelineDef.fromJson((j['timeline'] as Map).cast()),
      maxPolyphony = _i(j['maxPolyphony']),
      polyphonyBehavior = _i(j['polyphonyLimitBehavior']),
      json = j;

  final String guid;
  final String? path;

  /// `event`, `snapshot`, `nested` or `unnamed`.
  final String kind;
  final BusDef? inputBus;
  final BusDef masterTrack;
  final List<BusDef> tracks, returns;
  final List<PropertyDef> properties;
  final List<ParameterDef> parameters;
  final TimelineDef timeline;
  final Json json;

  /// Instances that may play at once (FMOD's "max instances"; 0 or
  /// 2147483647: no limit) and what a start past it does: 0 fails, 2 stops
  /// the oldest (O: docs/formats/fmod-bank.md "Polyphony").
  final int maxPolyphony, polyphonyBehavior;

  /// The event's user property `IgnorePlayerOrigin` is set: Telltale plays
  /// it at its own position, not moved by the listener's player origin (see
  /// formats/telltale/sound-runtime.md, "Player origin").
  late final bool ignorePlayerOrigin = _list(
    json['userProperties'],
  ).any((u) => u['name'] == 'IgnorePlayerOrigin' && _d(u['value']) != 0);

  /// Whether the event's sound depends on its 3D position: an automatic
  /// parameter (FMOD_STUDIO_PARAMETER_TYPE 1 distance, 2 cone angle), a 3D
  /// panner (PAN in surround mode with 3D pan blend > 0) on any of its
  /// buses, or a nested event that does.
  late final bool spatial =
      parameters.any((p) => p.type != 0) ||
      [masterTrack, ...tracks, ...returns].any((b) => b.effects.any(_pan3d)) ||
      timeline.placements.any((p) => _nestedSpatial(p.instrument)) ||
      parameters.any(
        (p) => p.instruments.any((s) => _nestedSpatial(s.instrument)),
      );

  static bool _pan3d(Json fx) {
    if (fx['dspType'] != 27 || fx['bypass'] == true) return false;
    final ps = _list(fx['parameters']);
    if (ps.length < 18) return false;
    return _d(ps[0]['value']) == 2 && _d(ps[17]['value']) > 0;
  }

  static bool _nestedSpatial(InstrumentDef i) =>
      (i.nested?.spatial ?? false) ||
      i.entries.any((e) => _nestedSpatial(e.$2));

  /// The event comes from an FMOD 1.09 bank (S2).
  bool fmod109 = false;

  /// FMOD's isOneshot: the event can end by itself (no loop region and no
  /// endlessly looping instrument) [I]. In 1.09 a looping timelocked
  /// instrument ends with its box: S2's timelocked singles with loop count
  /// −1 leave their events one-shot [O: FMOD 1.09 isOneshot, `ui_press`,
  /// `sfx_punch_touch_poke_light_cloth_5`].
  bool get isOneshot =>
      !timeline.transitions.any((t) => t.isLoop) &&
      !timeline.placements.any(
        (p) => p.instrument.loopCount == -1 && !(p.timelocked && fmod109),
      );
}

/// A track, master track, return or input bus.
class BusDef {
  BusDef.fromJson(Json j)
    : guid = j['guid'] as String,
      kind = j['kind'] as String,
      output = j['output'] as String?,
      outputPath = j['outputPath'] as String?,
      volume = _d(j['volume']),
      pitch = _d(j['pitch']),
      inputChannelLayout = _i(j['inputChannelLayout'], 3),
      effects = _list(j['effects']),
      sends = _list(j['sends']),
      properties = [
        for (final p in _list(j['properties'])) PropertyDef.fromJson(p),
      ];

  final String guid, kind;
  final String? output, outputPath;

  /// Mixer strip volume (dB) and pitch.
  final double volume, pitch;

  /// FMOD_SPEAKERMODE of the bus's input: 2 mono, 3 stereo.
  final int inputChannelLayout;

  /// Effect records as exported (DSP processing is the mixer's, plan Task 5).
  final List<Json> effects, sends;
  final List<PropertyDef> properties;

  PropertyDef? property(int index) =>
      properties.where((p) => p.index == index).firstOrNull;
}

/// A PROP: automation curves (from parameters or the timeline) and
/// modulators on one property index of its owner.
class PropertyDef {
  PropertyDef.fromJson(Json j)
    : index = _i(j['index']),
      type = _i(j['type']),
      method = _i(j['method']),
      mapping = j['mapping'] == null
          ? null
          : PiecewiseMap([
              for (final p in (j['mapping'] as List).cast<List>())
                (_d(p[0]), _d(p[1])),
            ]),
      automation = [
        for (final a in _list(j['automation'])) AutomationDef.fromJson(a),
      ],
      modulators = [
        for (final m in _list(j['modulators'])) ModulatorDef.fromJson(m),
      ];

  /// 0 volume, 1 pitch, 4 fade gain, 1000 + n effect parameter n.
  final int index, type, method;

  /// UI units → property units (null: identity).
  final PiecewiseMap? mapping;
  final List<AutomationDef> automation;
  final List<ModulatorDef> modulators;

  /// Volume-type (dB): several curves add.
  bool get isVolume => type == 1;
}

class AutomationDef {
  AutomationDef.fromJson(Json j)
    : onTimeline = ((j['input'] as Map?)?['kind']) == 'timeline',
      parameterGuid = (j['input'] as Map?)?['guid'] as String?,
      parameterName = (j['input'] as Map?)?['name'] as String?,
      curve = Curve.fromJson(_list(j['curve']));

  /// x is a timeline sample position, not a parameter value.
  final bool onTimeline;
  final String? parameterGuid, parameterName;
  final Curve curve;
}

class ModulatorDef {
  ModulatorDef.fromJson(Json j)
    : type = j['type'] as String? ?? '?',
      minimum = _d(j['minimum']),
      maximum = _d(j['maximum']),
      initial = _d(j['initial']),
      peak = _d(j['peak']),
      sustain = _d(j['sustain']),
      attack = _d(j['attack']),
      hold = _d(j['hold']),
      decay = _d(j['decay']),
      release = _d(j['release']);
  final String type;

  /// Random: the range drawn from at each start.
  final double minimum, maximum;

  /// AHDSR: levels in the property's UI units, times in seconds (O: the
  /// 1.0 s and 5.93 s releases of `AMB_FieldNightLoop` and
  /// `AMB_templeHubInterior`).
  final double initial, peak, sustain, attack, hold, decay, release;
}

class WaveformDef {
  WaveformDef.fromJson(Json j, {this.streamed = false})
    : file = j['file'] as String?,
      name = j['name'] as String?,
      frames = _i(j['frames']),
      rate = _i(j['rate'], timelineRate),
      channels = _i(j['channels'], 1);
  final String? file, name;
  final int frames, rate, channels;

  /// Its instrument's WAIB loading mode is 2: FMOD streams it rather than
  /// loading its data (see formats/telltale/fmod-bank.md).
  final bool streamed;
}

class InstrumentDef {
  InstrumentDef.fromJson(Json j)
    : guid = j['guid'] as String,
      kind = j['kind'] as String,
      volume = _d(j['volume']),
      pitch = _d(j['pitch']),
      loopCount = _i(j['loopCount']),
      flags = _i(j['flags']),
      outputBus = (j['output'] as Map?)?['bus'] as String?,
      properties = [
        for (final p in _list(j['properties'])) PropertyDef.fromJson(p),
      ],
      waveform = j['waveform'] is Map
          ? WaveformDef.fromJson(
              (j['waveform'] as Map).cast(),
              streamed: j['legacyLoadingMode'] == 2,
            )
          : null,
      triggerChance = _d(j['triggerChancePercent'], 100),
      triggerDelayMin = _d(j['triggerDelayMin']),
      triggerDelayMax = _d(j['triggerDelayMax']),
      offset3dDistance = _d(j['offset3dDistance']),
      initialSeekPosition = _d(j['initialSeekPosition']),
      leftTrim = _i(j['leftTrimOffset']),
      snapshotIntensity = _d(j['snapshotIntensity'], 100),
      spawnIntervalMin = _d(j['spawnIntervalMin']),
      spawnIntervalMax = _d(j['spawnIntervalMax']),
      spawnCount = _i(j['spawnCount']),
      maxSpawnPolyphony = _i(j['maxSpawnPolyphony']),
      spawnPolyphonyBehavior = _i(j['spawnPolyphonyLimitBehavior']),
      maxPolyphony = _i(j['maxPolyphony']),
      polyphonyBehavior = _i(j['polyphonyLimitBehavior']),
      nested = j['event'] is Map && (j['event'] as Map)['masterTrack'] != null
          ? EventDef.fromJson((j['event'] as Map).cast())
          : null,
      parameterStubs = [
        for (final st in _list(j['parameterStubs']))
          (
            _i(st['stubIndex']),
            st['parameter'] as String? ?? '',
            _d(st['initialValue'] ?? st['initial']),
          ),
      ],
      playMode = _i((j['playlist'] as Map?)?['playMode']),
      entries = [
        for (final e in _list((j['playlist'] as Map?)?['entries']))
          (
            _d(e['weight'], 1),
            InstrumentDef.fromJson((e['instrument'] as Map).cast()),
          ),
      ];

  final String guid;

  /// `single`, `multi`, `scatterer`, `programmer`, `event` or `missing`.
  final String kind;

  /// dB and semitones.
  final double volume, pitch;

  /// −1 loops forever.
  final int loopCount;

  /// Bit 0: cutoff (stops when its trigger region is left) [I].
  final int flags;

  /// The track (GBUS) or master track the instrument plays into; null in
  /// playlist entries (they play into their multi's).
  final String? outputBus;
  final List<PropertyDef> properties;
  final WaveformDef? waveform;
  final int playMode;
  final List<(double, InstrumentDef)> entries;

  /// Trigger chance (%) and a random delay (ms) drawn at each trigger.
  final double triggerChance, triggerDelayMin, triggerDelayMax;

  /// The instrument's 3D offset distance (the base of property 7).
  final double offset3dDistance;

  /// The start offset in ms (the base of property 9).
  final double initialSeekPosition;

  /// FMOD 1.09's left trim (S2): the waveform frames a timelocked placement
  /// skips; its box starts that far into the waveform [O: FMOD 1.09,
  /// `MUS_Season1Medley_134to098_A`'s 54,000-frame trim; 103 timelocked
  /// singles in the treasure room's banks have one].
  final int leftTrim;

  /// An event instrument on a snapshot: the snapshot's intensity, percent.
  final double snapshotIntensity;

  /// Scatterer: seconds between spawns (uniform), spawns per trigger (0:
  /// no limit), live spawned sounds at most.
  final double spawnIntervalMin, spawnIntervalMax;
  final int spawnCount, maxSpawnPolyphony;

  /// What a spawn past [maxSpawnPolyphony] does: 0 is skipped, 2 stops the
  /// oldest live spawn (O).
  final int spawnPolyphonyBehavior;

  /// Sounds this instrument may play at once in one event instance (0 or
  /// 2147483647: no limit; FMOD counts per instance, O) and what a trigger
  /// past it does (0 fails, 2 stops the oldest, as for events [I]).
  final int maxPolyphony, polyphonyBehavior;

  /// Event instrument: the nested event, and its parameter stubs (property
  /// index on this instrument, the nested parameter's GUID, initial value).
  final EventDef? nested;
  final List<(int, String, double)> parameterStubs;

  bool get cutoff => flags & 1 != 0;
  PropertyDef? property(int index) =>
      properties.where((p) => p.index == index).firstOrNull;
}

/// A polyphony limit that limits: FMOD stores "none" as 2147483647.
bool polyphonyLimited(int max) => max > 0 && max < 0x7fffffff;

/// An instrument on the timeline: [start]/[length] in timeline samples.
class Placement {
  Placement.fromJson(Json j)
    : start = _i(j['start']),
      length = _i(j['length']),
      timelocked = j['timelocked'] == true,
      instrument = InstrumentDef.fromJson((j['instrument'] as Map).cast());
  final int start, length;
  final bool timelocked;
  final InstrumentDef instrument;
  int get end => start + length;
}

/// An instrument on a parameter sheet: [start]/[length] in parameter units.
class SheetPlacement {
  SheetPlacement.fromJson(Json j)
    : start = _d(j['start']),
      length = _d(j['length']),
      instrument = InstrumentDef.fromJson((j['instrument'] as Map).cast());
  final double start, length;
  final InstrumentDef instrument;
  bool contains(double v) => v >= start && v < start + length;
}

class ParameterDef {
  ParameterDef.fromJson(Json j)
    : guid = j['guid'] as String,
      name = j['name'] as String? ?? '',
      type = _i(j['type']),
      minimum = _d(j['minimum']),
      maximum = _d(j['maximum'], 1),
      defaultValue = _d(j['defaultValue']),
      seekSpeed = _d(j['seekSpeed']),
      instruments = [
        for (final s in _list(j['instruments'])) SheetPlacement.fromJson(s),
      ];
  final String guid, name;

  /// 0 game-controlled.
  final int type;
  final double minimum, maximum, defaultValue, seekSpeed;
  final List<SheetPlacement> instruments;
}

class TempoMarker {
  TempoMarker.fromJson(Json j)
    : position = _i(j['position']),
      tempo = _d(j['tempo'], 120),
      beatsPerBar = _i(j['timeSignatureA'], 4),
      beatUnit = _i(j['timeSignatureB'], 4);
  final int position;
  final double tempo;
  final int beatsPerBar, beatUnit;
}

class TransitionDef {
  TransitionDef.fromJson(Json j)
    : kind = j['kind'] as String? ?? 'transition',
      start = _i(j['start']),
      end = _i(j['end']),
      destination = _i(j['destinationPosition']),
      conditionParameter = (j['condition'] as Map?)?['parameter'] as String?,
      conditionMin = _d((j['condition'] as Map?)?['minimum']),
      conditionMax = _d((j['condition'] as Map?)?['maximum'], 1),
      unit = _i((j['quantization'] as Map?)?['unit']),
      multiplier = _i((j['quantization'] as Map?)?['multiplier']),
      chancePercent = _d(j['chancePercent'], 100);

  /// `loop`: [start] == [end] is the loop end, [destination] its start.
  final String kind;
  final int start, end, destination;
  final String? conditionParameter;
  final double conditionMin, conditionMax;

  /// Quantization: unit 1 = bar, 2 = eighth note, interval = multiplier ×
  /// unit (O: the oracle, docs/formats/fmod-bank.md); unit 0 = none.
  final int unit, multiplier;
  final double chancePercent;

  bool get isLoop => kind == 'loop';
  bool get isMarker => !isLoop && start == end;
}

class TimelineDef {
  TimelineDef.fromJson(Json j)
    : placements = [
        for (final p in _list(j['instruments'])) Placement.fromJson(p),
      ],
      end = _i(j['end']),
      tempo = [
        for (final t in _list(j['tempoMarkers'])) TempoMarker.fromJson(t),
      ]..sort((a, b) => a.position.compareTo(b.position)),
      transitions = [
        for (final t in _list(j['transitions'])) TransitionDef.fromJson(t),
      ];
  TimelineDef._empty()
    : placements = const [],
      end = 0,
      tempo = const [],
      transitions = const [];
  static final empty = TimelineDef._empty();

  final List<Placement> placements;

  /// The last placement's end (timeline samples).
  final int end;

  /// Where the cursor stops: the last placement, loop region or transition
  /// (a loop past the last instrument still holds the cursor).
  late final int length = transitions.fold(
    end,
    (e, t) => [e, t.start, t.end].reduce((a, b) => a > b ? a : b),
  );
  final List<TempoMarker> tempo;
  final List<TransitionDef> transitions;
}
