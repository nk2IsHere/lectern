import 'dart:typed_data';

import 'fev_writer.dart';
import 'fsb5_writer.dart';

const _v = 0x3F;
const zero = '00000000-0000-0000-0000-000000000000';
String gid(int n) =>
    '00000000-0000-0000-0000-${n.toRadixString(16).padLeft(12, '0')}';

final ib = gid(1), mb = gid(2), gb = gid(3);
final evA = gid(0xA), evB = gid(0xB), evC = gid(0xC), snap = gid(0x5);
final snapBody = gid(0x55);
final tA = gid(0xA1), tB = gid(0xB1), tC = gid(0xC1), tS = gid(0x51);
final sA = gid(0xA2), eiA = gid(0xA3), mA = gid(0xA4), ctlFade = gid(0xA5);
final mB = gid(0xB2), s1 = gid(0xB3), s2 = gid(0xB4), prB = gid(0xB5);
final ctlP = gid(0xB6), pB = gid(0xB7), pA = gid(0xA6), sZ = gid(0xA7);
final wav0 = gid(0xF0);
final fxEq = gid(0xE1), fxSend = gid(0xE2), rb = gid(0xE3), sc = gid(0xE4);
final ctlFx = gid(0xE5);

int f32Bits(double x) =>
    (ByteData(4)..setFloat32(0, x, Endian.little)).getUint32(0, Endian.little);

Uint8List _prps(List<Uint8List> props) => collection('PRPS', props);

Uint8List _bus(
  String type,
  String head,
  String guid, {
  String output = zero,
  List<String> effects = const [],
  int layout = 3,
}) => list(type, [
  record(head, _v, {
    'guid': guid,
    if (head != 'MBSB')
      'routable': {'output': output, 'channelLayout': 0, 'channelMask': 0},
  }),
  record('BUS ', _v, {
    'inputChannelLayout': layout,
    'postFaderEffects': effects,
  }),
  _prps(const []),
]);

Uint8List _event(
  String guid,
  String timeline, {
  String snapshot = zero,
  String? input,
  String? master,
  List<String> params = const [],
}) => list('EVNT', [
  record('EVTB', _v, {
    'guid': guid,
    'snapshot': snapshot,
    'timeline': timeline,
    'inputBus': input ?? ib,
    'masterTrack': master ?? mb,
    'parameterLayouts': params,
  }),
  _prps(const []),
]);

Map<String, Object?> _box(String inst, int start, int length) => {
  'instrument': inst,
  'start': start,
  'length': length,
};

Uint8List _timeline(
  String guid,
  String event, {
  List<Map<String, Object?>> async = const [],
  List<Map<String, Object?>> timelocked = const [],
  List<Map<String, Object?>> markers = const [],
  List<Uint8List> transitions = const [],
  List<String> controllers = const [],
}) => list('TMLN', [
  record('TLNB', _v, {
    'guid': guid,
    'legacyParent': event,
    'triggerBoxes': async,
    'timelockedTriggerBoxes': timelocked,
    'namedMarkers': markers,
  }),
  collection('TRNS', transitions),
  record('CTRO', _v, {'controllers': controllers}),
]);

Uint8List _inst(String timeline, {String output = zero}) => record('INST', _v, {
  'timeline': timeline,
  'routable': {'output': output, 'channelLayout': 2, 'channelMask': 1},
});

Uint8List _single(
  String guid,
  String waveform, {
  String timeline = zero,
  String output = zero,
  List<Uint8List> props = const [],
}) => list('WAIT', [
  record('WAIB', _v, {'guid': guid, 'waveform': waveform}),
  _inst(timeline, output: output),
  _prps(props),
]);

Uint8List _prop(
  int index,
  List<String> controllers, {
  int method = 2,
  int type = 0,
}) => record('PROP', _v, {
  'index': index,
  'method': method,
  'type': type,
  'controllers': controllers,
});

Uint8List _ctrl(String guid, String owner, String input, int index) =>
    record('CTRL', _v, {
      'guid': guid,
      'propertyOwner': owner,
      'input': input,
      'curve': guid,
      'propertyIndex': index,
    });

Uint8List _curve(String guid, List<(int, double)> points) =>
    record('CURV', _v, {
      'guid': guid,
      'owner': guid,
      'points': [
        for (final (x, y) in points)
          {'xBits': x, 'y': y, 'shape': 0.0, 'type': 1},
      ],
    });

/// A 0x3F bank with:
/// - event A: timeline with a timelocked single (0 + 67200, fade-in automated on the
///   timeline) and an async event instrument → C; one loop region at 67200 → marker 0;
/// - event B: async multi of two singles; parameter "LangRes Trigger" with a
///   programmer instrument on [0, 1.00001) whose volume is automated at x = 0.5;
/// - event C: nested, empty; snapshot S.
/// [waveA] replaces single A's waveform; [nestedTarget] the event instrument's event.
/// [distanceCondition] gives event A a parameter "Distance" whose legacy box lists
/// timeline single A on [0, 30): a trigger condition (S2 201 Music has two).
/// [unplacedCondition] points that box at single Z instead, which claims A's
/// timeline but isn't placed on it. [selfPlaylist] makes multi B list itself.
Uint8List eventBank({
  String? waveA,
  String? nestedTarget,
  bool distanceCondition = false,
  bool unplacedCondition = false,
  bool selfPlaylist = false,
  String? snapshotTarget,
}) {
  final fsb = writeFsb5(
    codec: 15,
    samples: [
      (
        rate: 48000,
        channels: 1,
        numSamples: 67200,
        data: Uint8List(32),
        chunks: const [],
        name: 'a',
      ),
    ],
  );
  return bankBytes([
    record('BNKI', _v, {'guid': gid(0x99)}),
    collection('IBSS', [_bus('IBUS', 'IBSB', ib)]),
    collection('GBSS', [
      _bus('GBUS', 'GBSB', gb, output: mb, effects: [fxSend, sc]),
    ]),
    collection('RBSS', [_bus('RBUS', 'RBSB', rb, output: mb)]),
    collection('MBSS', [
      _bus('MBUS', 'MBSB', mb, effects: [fxEq], layout: 2),
    ]),
    collection('BEFX', [
      list('BEFF', [
        record('BEFB', _v, {'guid': fxEq, 'dspType': 28}),
        record('PMEF', _v, {
          'parameters': [
            {'type': 0, 'value': 1.5},
            {'type': 2, 'value': true},
          ],
        }),
        _prps([
          _prop(1000, [ctlFx]),
        ]),
      ]),
    ]),
    collection('SEFX', [
      list('SEFF', [
        record('SEFB', _v, {'guid': fxSend, 'returnBus': rb, 'level': 0.7}),
        _prps(const []),
      ]),
    ]),
    collection('SCFX', [
      record('SCEF', _v, {
        'guid': sc,
        'active': true,
        'targets': [gb],
      }),
    ]),
    collection('EVTS', [
      _event(evA, tA, params: [if (distanceCondition) pA]),
      _event(evB, tB, params: [pB]),
      _event(evC, tC),
      _event(snap, tS, snapshot: snapBody, input: zero),
    ]),
    collection('TLNS', [
      _timeline(
        tA,
        evA,
        timelocked: [_box(sA, 0, 67200)],
        async: [_box(eiA, 0, 1000)],
        markers: [
          {'guid': mA, 'position': 0, 'name': ''},
        ],
        transitions: [
          list('TRAN', [
            record('TRNB', _v, {
              'guid': mA,
              'destination': mA,
              'start': 67200,
              'end': 67200,
            }),
            record('TRTL', _v),
          ]),
        ],
        controllers: [ctlFade],
      ),
      _timeline(tB, evB, async: [_box(mB, 0, 48000)]),
      _timeline(tC, evC),
      _timeline(tS, snap),
    ]),
    collection('PMLS', [
      if (distanceCondition)
        list('PMLO', [
          record('PMLB', _v, {
            'guid': pA,
            'parameter': pA,
            'legacyParent': evA,
            'triggerBoxes': [
              {
                'instrument': unplacedCondition ? sZ : sA,
                'start': 0.0,
                'length': 30.0,
              },
            ],
          }),
          record('CTRO', _v),
        ]),
      list('PMLO', [
        record('PMLB', _v, {
          'guid': pB,
          'parameter': pB,
          'legacyParent': evB,
          'triggerBoxes': [
            {'instrument': prB, 'start': 0.0, 'length': 1.00001},
          ],
        }),
        record('CTRO', _v, {
          'controllers': [ctlP],
        }),
      ]),
    ]),
    collection('PRMS', [
      if (distanceCondition)
        list('PARM', [
          record('PRMB', _v, {
            'guid': pA,
            'name': 'Distance',
            'maximum': 35.0,
            'legacyGuids': [pA],
          }),
          _prps(const []),
        ]),
      list('PARM', [
        record('PRMB', _v, {
          'guid': pB,
          'name': 'LangRes Trigger',
          'legacyGuids': [pB],
        }),
        _prps(const []),
      ]),
    ]),
    collection('CTRS', [
      _ctrl(ctlFade, sA, tA, 4),
      _ctrl(ctlP, prB, pB, 0),
      _ctrl(ctlFx, fxEq, pB, 1000),
    ]),
    collection('CRVS', [
      _curve(ctlFade, [(0, 0.0), (67200, 1.0)]),
      _curve(ctlP, [(f32Bits(0.5), -6.0)]),
      _curve(ctlFx, [(f32Bits(0.0), 0.0), (f32Bits(1.0), 6.0)]),
    ]),
    collection('MUIS', [
      list('MUIT', [
        record('MUIB', _v, {'guid': mB}),
        record('PLST', _v, {
          'playMode': 2,
          'selectionMode': 1,
          'entries': [
            if (selfPlaylist)
              {'instrument': mB, 'weight': 1.0}
            else ...[
              {'instrument': s1, 'weight': 1.0},
              {'instrument': s2, 'weight': 1.0},
            ],
          ],
        }),
        _inst(tB, output: mb),
        _prps(const []),
      ]),
    ]),
    collection('PRIS', [
      list('PRIT', [
        record('PRIB', _v, {'guid': prB, 'name': 'Language Resource'}),
        _inst(zero),
        _prps([
          _prop(0, [ctlP], type: 1),
        ]),
      ]),
    ]),
    collection('EVIS', [
      list('EVIT', [
        record('EVIB', _v, {'guid': eiA, 'event': nestedTarget ?? evC}),
        _inst(tA, output: mb),
        _prps(const []),
      ]),
    ]),
    collection('WAIS', [
      _single(
        sA,
        waveA ?? wav0,
        timeline: tA,
        output: mb,
        props: [
          _prop(4, [ctlFade], method: 4),
        ],
      ),
      _single(s1, wav0),
      _single(s2, wav0),
      if (unplacedCondition) _single(sZ, wav0, timeline: tA, output: mb),
    ]),
    collection('WAVS', [
      record('WAV ', _v, {
        'guid': wav0,
        'soundBankIndex': 0,
        'subsoundIndex': 0,
      }),
    ]),
    collection('SNAS', [
      list('SNAP', [
        record('SNAB', _v, {
          'guid': snapBody,
          'entries': [
            {
              'id': 9,
              'target': snapshotTarget ?? rb,
              'propertyIndex': 1000,
              'value': 0.5,
            },
          ],
        }),
        _prps(const []),
      ]),
    ]),
  ], fsb: fsb);
}

/// A 0x3F bank of [n] events chained by event instruments: event i's timeline holds an
/// event instrument → event i + 1.
Uint8List nestedChainBank(int n) {
  String ev(int i) => gid(0x1000 + i);
  String tl(int i) => gid(0x2000 + i);
  String ei(int i) => gid(0x3000 + i);
  return bankBytes([
    record('BNKI', _v, {'guid': gid(0x99)}),
    collection('IBSS', [_bus('IBUS', 'IBSB', ib)]),
    collection('MBSS', [_bus('MBUS', 'MBSB', mb)]),
    collection('EVTS', [for (var i = 0; i < n; i++) _event(ev(i), tl(i))]),
    collection('TLNS', [
      for (var i = 0; i < n; i++)
        _timeline(tl(i), ev(i), async: [if (i + 1 < n) _box(ei(i), 0, 10)]),
    ]),
    collection('EVIS', [
      for (var i = 0; i + 1 < n; i++)
        list('EVIT', [
          record('EVIB', _v, {'guid': ei(i), 'event': ev(i + 1)}),
          _inst(tl(i), output: mb),
          _prps(const []),
        ]),
    ]),
  ]);
}

final mm = gid(0x100), mgDialog = gid(0x101), mgMusic = gid(0x102);
final mr = gid(0x103), sm = gid(0x104), vca = gid(0x105), snapM = gid(0x106);
final snapMBody = gid(0x107), tSM = gid(0x108);
final fxComp = gid(0x110), fxPan = gid(0x111), fxPlug = gid(0x112);
final fxSend2 = gid(0x113), scD = gid(0x114);

/// A Master Bank-like 0x3F bank: mixer master `mm` (no event's master track);
/// group buses dialog (a sidechain onto the music compressor) and music
/// (compressor, pan, send → return `mr`); a plugin effect on `mm`; a VCA over
/// music; snapshot M with its own master track `sm`, whose entry targets the
/// compressor (or [snapshotTarget]).
Uint8List mixerBank({String? snapshotTarget}) => bankBytes([
  record('BNKI', _v, {'guid': gid(0x98)}),
  collection('GBSS', [
    _bus('GBUS', 'GBSB', mgDialog, output: mm, effects: [scD]),
    _bus(
      'GBUS',
      'GBSB',
      mgMusic,
      output: mm,
      effects: [fxComp, fxPan, fxSend2],
    ),
  ]),
  collection('RBSS', [_bus('RBUS', 'RBSB', mr, output: mm)]),
  collection('MBSS', [
    _bus('MBUS', 'MBSB', mm, effects: [fxPlug]),
    _bus('MBUS', 'MBSB', sm),
  ]),
  collection('BEFX', [
    list('BEFF', [
      record('BEFB', _v, {'guid': fxComp, 'dspType': 18}),
      record('PMEF', _v, {
        'parameters': [
          {'type': 0, 'value': -20.0},
          {'type': 3, 'data': '01000000'},
        ],
      }),
      _prps(const []),
    ]),
    list('BEFF', [
      record('BEFB', _v, {'guid': fxPan, 'dspType': 27}),
      record('PMEF', _v, {
        'parameters': [
          {'type': 1, 'value': 255},
        ],
      }),
      _prps(const []),
    ]),
  ]),
  collection('PEFX', [
    list('PEFF', [
      record('PEFB', _v, {
        'guid': fxPlug,
        'plugin': 'acme_limiter',
        'name': 'Limiter',
        'bypass': true,
      }),
      record('PMEF', _v, {
        'parameters': [
          {'type': 2, 'value': false},
        ],
      }),
      _prps(const []),
    ]),
  ]),
  collection('SEFX', [
    list('SEFF', [
      record('SEFB', _v, {'guid': fxSend2, 'returnBus': mr, 'level': 0.5}),
      _prps(const []),
    ]),
  ]),
  collection('SCFX', [
    record('SCEF', _v, {
      'guid': scD,
      'active': true,
      'targets': [fxComp],
    }),
  ]),
  collection('VCAS', [
    record('VCA ', _v, {
      'guid': vca,
      'strips': [mgMusic],
    }),
  ]),
  collection('EVTS', [
    _event(snapM, tSM, snapshot: snapMBody, input: zero, master: sm),
  ]),
  collection('TLNS', [_timeline(tSM, snapM)]),
  collection('SNAS', [
    list('SNAP', [
      record('SNAB', _v, {
        'guid': snapMBody,
        'entries': [
          {
            'id': 1,
            'target': snapshotTarget ?? fxComp,
            'propertyIndex': 0,
            'value': -6.0,
          },
        ],
      }),
      _prps(const []),
    ]),
  ]),
]);
