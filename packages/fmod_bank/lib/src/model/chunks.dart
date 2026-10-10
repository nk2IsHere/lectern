import 'schema.dart';

/// Bank FileVersions whose layouts are proven on our bytes (S1 0x3F, S2 0x58).
const supportedBankVersions = {0x3F, 0x58};

const _zeroGuid = '00000000-0000-0000-0000-000000000000';

P _u8(String n) => P(n, Prim.u8);
P _b8(String n, {int? since, int? until}) =>
    P(n, Prim.b8, since: since, until: until);
P _u16(String n) => P(n, Prim.u16);
P _u32(String n, {int? since, int? until}) =>
    P(n, Prim.u32, since: since, until: until);
P _i32(String n, {int? since, int? until}) =>
    P(n, Prim.i32, since: since, until: until);
P _f32(String n, {int? since, int? until}) =>
    P(n, Prim.f32, since: since, until: until);
P _guid(String n) => P(n, Prim.guid);
P _str(String n) => P(n, Prim.string);
FixedList _guids(String n, {int? since, int? until}) =>
    FixedList(n, const [P('', Prim.guid)], since: since, until: until);
final _routable = Sized('routable', [
  _guid('output'),
  _u32('channelLayout'),
  _u32('channelMask'),
]);
final _mixerStrip = Sized('mixerStrip', [_f32('volume'), _f32('pitch')]);
final _quantization = S('quantization', [_u32('unit'), _i32('multiplier')]);
final _box = [_guid('instrument'), _u32('start'), _u32('length')];
final _condition = [_guid('parameter'), _f32('minimum'), _f32('maximum')];
final _ahdsr = [
  for (final n in [
    'initial',
    'peak',
    'sustain',
    'attack',
    'hold',
    'decay',
    'release',
    'attackShape',
    'decayShape',
    'releaseShape',
  ])
    _f32(n),
];
final _lfo = [
  _u32('shape'),
  _u32('flags'),
  _f32('rate'),
  _f32('amount'),
  _f32('phase'),
  _f32('direction'),
];

final Map<String, List<Field>> _layouts = {
  'FMT ': [_u32('fileVersion'), _u32('compatVersion')],
  'BNKI': [
    _guid('guid'),
    _u32('hashLow'),
    _u32('hashHigh'),
    _i32('topLevelEventCount', since: 0x41),
    _i32('exportFlags', since: 0x4D),
  ],
  'LCNT': [_u32('count')],
  'SNDH': [
    FixedList('sounds', [_u32('offset'), _u32('size')]),
  ],
  'IBSB': [_guid('guid'), _routable],
  'GBSB': [_guid('guid'), _routable],
  'RBSB': [_guid('guid'), _routable],
  'MBSB': [_guid('guid'), Sized('routable', _routable.fields, since: 0x49)],
  'BUS ': [
    _u8('flags'),
    _u32('inputChannelLayout'),
    _guids('preFaderEffects'),
    _guids('postFaderEffects'),
    _mixerStrip,
    _i32('maxPolyphony', since: 0x42),
    _i32('polyphonyLimitBehavior', since: 0x42),
  ],
  'BEFB': [
    _guid('guid'),
    _u32('inputChannelLayout'),
    _u32('dspType'),
    _b8('bypass'),
  ],
  'PEFB': [
    _guid('guid'),
    _u32('inputChannelLayout'),
    _str('plugin'),
    _str('name'),
    _b8('bypass'),
  ],
  'PMEF': [
    CountedList('parameters', [
      _i32('type'),
      Switch('type', {
        0: [_f32('value')],
        1: [_i32('value')], // FMOD_DSP_PARAMETER_TYPE_INT
        2: [_b8('value')],
        3: [const Blob('data')],
      }),
    ]),
  ],
  'SEFB': [
    _guid('guid'),
    _u32('inputChannelLayout'),
    _guid('returnBus'),
    _f32('level'),
    _b8('bypass'),
  ],
  'EVTB': [
    _guid('guid'),
    _guid('snapshot'),
    _guid('timeline'),
    _guid('inputBus'),
    _guid('masterTrack'),
    _i32('maxPolyphony'),
    _i32('priority'),
    _u8('legacyU8'),
    _i32('schedulingMode'),
    _guids('parameterLayouts'),
    VersionedList('userFloats', [_str('name'), _f32('value')]),
    VersionedList('userStrings', [_str('key'), _str('value')]),
    _f32('dopplerScale'),
    _i32('polyphonyLimitBehavior'),
    _f32('triggerCooldown', since: 0x4E),
  ],
  'TLNB': [
    _guid('guid'),
    _guid('legacyParent'),
    FixedList('triggerBoxes', _box),
    FixedList('timelockedTriggerBoxes', _box),
    FixedList('legacyU32s', const [P('', Prim.u32)]),
    VersionedList('namedMarkers', [
      _guid('guid'),
      _u32('position'),
      _str('name'),
    ]),
    FixedList('tempoMarkers', [
      _guid('guid'),
      _u32('timeSignatureA'),
      _u32('timeSignatureB'),
      _u32('position'),
      _f32('tempo'),
    ]),
  ],
  'CTRO': [_guids('controllers')],
  'TRNB': [
    _guid('guid'),
    _guid('destination'),
    _u32('start'),
    _u32('end'),
    S('condition', _condition, until: 0x43),
    FixedList('conditions', _condition, since: 0x43),
    _quantization,
    _f32('chancePercent'),
    _u32('flags'),
    _b8('legacyBool'),
  ],
  'TRTL': [
    _u32('length'),
    FixedList('fadeOverrides', [_guid('controller'), _guid('curve')]),
    FixedList('timelockedTriggerBoxes', _box),
    FixedList('triggeredTriggerBoxes', _box),
    _u32('leadIn'),
    _u32('leadOut'),
    FixedList('leadInCurves', [_guid('bus'), _guid('curve')]),
    FixedList('leadOutCurves', [_guid('bus'), _guid('curve')]),
    _guid('curveMapping'),
  ],
  'PMLB': [
    _guid('guid'),
    _guid('parameter'),
    _guid('legacyParent'),
    FixedList('triggerBoxes', [
      _guid('instrument'),
      _f32('start'),
      _f32('length'),
    ]),
  ],
  'PRMB': [
    _guid('guid'),
    _b8('legacyBoolA'),
    _u32('type'),
    _str('name'),
    _f32('minimum'),
    _f32('maximum'),
    _f32('defaultValue'),
    _f32('velocity'),
    _f32('seekSpeed'),
    _b8('legacyBoolB'),
    _guids('legacyGuids'),
    _f32('seekSpeedDown', since: 0x53),
    _b8('legacyBoolC', since: 0x53),
  ],
  'CTRL': [
    _guid('guid'),
    _guid('propertyOwner'),
    _guid('input'),
    _guid('curve'),
    _i32('propertyIndex'),
  ],
  'CURV': [
    _guid('guid'),
    _guid('owner'),
    FixedList('points', [
      _u32('xBits'),
      _f32('y'),
      _f32('shape'),
      _u32('type'),
    ]),
  ],
  'MAP ': [
    _guid('guid'),
    FixedList('points', [_f32('x'), _f32('y')]),
  ],
  'PROP': [
    _u32('index'),
    _u16('method'),
    _u16('type'),
    _guid('mapping'),
    _guids('controllers'),
    _guids('modulators'),
  ],
  'MODU': [
    _guid('guid'),
    _guid('owner'),
    _i32('propertyIndex'),
    _i32('type'),
    Sized('body', [
      Switch('type', {
        0: _ahdsr,
        1: [_f32('minimum'), _f32('maximum')],
        2: [
          _f32('minimum'),
          _f32('maximum'),
          _f32('thresholdMin'),
          _f32('thresholdMax'),
          _guid('effect'),
        ],
        3: _lfo,
      }),
    ]),
  ],
  'MODB': [
    Sized('', [
      _guid('guid'),
      _guid('owner'),
      _i32('propertyIndex'),
      _i32('type'),
      _i32('propertyType'),
    ]),
    S('body', [
      Switch('type', {
        0: _ahdsr,
        1: [_f32('amount')],
        2: [
          _f32('amount'),
          _f32('thresholdMin'),
          _f32('thresholdMax'),
          _f32('attack'),
          _f32('release'),
        ],
        3: _lfo,
      }),
    ]),
  ],
  'INST': [
    _guid('timeline'),
    _f32('volume'),
    _f32('pitch'),
    _i32('loopCount'),
    _u8('flags'),
    _f32('offset3dDistance'),
    _f32('triggerChancePercent'),
    _f32('triggerDelayMin'),
    _f32('triggerDelayMax'),
    _quantization,
    _guid('controlParameter'),
    _f32('autopitchReference'),
    _f32('initialSeekPosition'),
    _i32('maxPolyphony'),
    _routable,
    _i32('polyphonyLimitBehavior'),
    _u32('leftTrimOffset', since: 0x47),
    _f32('initialSeekPercent', since: 0x48),
    _f32('autopitchAtMinimum', since: 0x50),
  ],
  'WAIB': [
    _guid('guid'),
    _u32('legacyLoadingMode', until: 0x46),
    _guid('waveform'),
  ],
  'MUIB': [_guid('guid')],
  'SPIB': [
    _guid('guid'),
    _i32('maxSpawnPolyphony'),
    _i32('spawnCount'),
    _f32('spawnIntervalMin'),
    _f32('spawnIntervalMax'),
    _f32('legacyRange0'),
    _f32('legacyRange1'),
    _i32('spawnPolyphonyLimitBehavior'),
    _f32('spawnRate', since: 0x5E),
  ],
  'PRIB': [_guid('guid'), _str('name')],
  'EVIB': [
    _guid('guid'),
    _guid('event'),
    _f32('snapshotIntensity'),
    FixedList('parameterStubs', [
      _u32('stubIndex'),
      _guid('parameter'),
      _f32('initialValue'),
    ]),
  ],
  'PLST': [
    _i32('playMode'),
    _i32('selectionMode'),
    FixedList('entries', [_guid('instrument'), _f32('weight')]),
  ],
  'WAV ': [
    _guid('guid'),
    Sized('', [
      _i32('soundBankIndex'),
      _i32('subsoundIndex'),
      _u32('loadingMode', since: 0x46),
    ]),
  ],
  'SCEF': [
    _guid('guid'),
    _b8('active'),
    _guids('targets'),
    _u32('inputChannelLayout', since: 0x4A, until: 0x5B),
    _guids('modulators', since: 0x53),
  ],
  'VCA ': [_guid('guid'), _guids('strips'), _mixerStrip],
  'VCAB': [_guid('guid'), _guids('strips'), _mixerStrip],
  'SNAB': [
    _guid('guid'),
    _i32('priority'),
    FixedList('entries', [
      _u32('id'),
      _guid('target'),
      _u32('propertyIndex'),
      _f32('value'),
    ]),
    _b8('blending'),
    _u32('resolutionMethod'),
    _f32('intensity'),
  ],
};

/// Every chunk id with a record layout.
Iterable<String> get chunkIds => _layouts.keys;

/// The record layout of chunk [id] at bank [version], or null.
List<Field>? chunkLayout(String id, int version) {
  if (!supportedBankVersions.contains(version)) return null;
  if (id == 'MODU' && version >= 0x55) return null; // a LIST item from 0x55
  if (id == 'MODB' && version < 0x55) return null;
  return _layouts[id];
}

/// The all-defaults record of [layout] at [version] (tests and tools).
Map<String, Object?> defaultRecord(List<Field> layout, int version) {
  Object? value(Field f) => switch (f) {
    P(type: Prim.b8) => false,
    P(type: Prim.f32) => 0.0,
    P(type: Prim.guid) => _zeroGuid,
    P(type: Prim.string) => '',
    P() => 0,
    S(:final fields) || Sized(:final fields) => defaultRecord(fields, version),
    FixedList() || VersionedList() || CountedList() => <Object?>[],
    Blob() => '',
    Switch() => null,
  };
  final m = <String, Object?>{};
  for (final f in layout) {
    if (!f.presentAt(version)) continue;
    if (f is Switch) {
      m.addAll(
        defaultRecord(f.cases[m[f.on]] ?? f.cases.values.first, version),
      );
    } else if (f.name.isEmpty && (f is S || f is Sized)) {
      m.addAll(value(f) as Map<String, Object?>);
    } else {
      m[f.name] = value(f);
    }
  }
  return m;
}
