import 'dart:typed_data';

import '../fsb5.dart';
import 'bank_model.dart';

/// A bank's events resolved down to their samples (docs/formats/fmod-bank.md
/// "Relationships"), as JSON-ready maps.
class ResolvedEvents {
  ResolvedEvents(
    this.events,
    this.problems,
    this.tally,
    this.instrumentKinds,
    this.mixer,
  );
  final List<Map<String, Object?>> events;

  /// Buses no event owns, VCAs and sidechains: `{buses, vcas, sidechains}`.
  final Map<String, Object?> mixer;

  /// Broken references and invariants, `'<check>: <guid>'`. Empty when the bank is sound.
  final List<String> problems;

  /// `'<kind>|<status>'` → events.
  final Map<String, int> tally;

  /// Instrument kind → instrument objects in the bank.
  final Map<String, int> instrumentKinds;
}

typedef _Rec = Map<String, Object?>;

const _zero = '00000000-0000-0000-0000-000000000000';

/// Instrument item LIST type → (body chunk, kind).
const _instruments = {
  'WAIT': ('WAIB', 'single'),
  'MUIT': ('MUIB', 'multi'),
  'SPIT': ('SPIB', 'scatterer'),
  'PRIT': ('PRIB', 'programmer'),
  'EVIT': ('EVIB', 'event'),
};

/// Item LIST type → the body chunk whose `guid` names the item.
const _bodies = {
  'WAIT': 'WAIB',
  'MUIT': 'MUIB',
  'SPIT': 'SPIB',
  'PRIT': 'PRIB',
  'EVIT': 'EVIB', //
  'IBUS': 'IBSB',
  'GBUS': 'GBSB',
  'RBUS': 'RBSB',
  'MBUS': 'MBSB',
  'BEFF': 'BEFB',
  'PEFF': 'PEFB',
  'SEFF': 'SEFB',
  'EVNT': 'EVTB',
  'TMLN': 'TLNB',
  'PMLO': 'PMLB',
  'PARM': 'PRMB',
  'SNAP': 'SNAB',
  'VCA ': 'VCAB',
  'MODU': 'MODB',
  'TRAN': 'TRNB',
};

/// What a snapshot entry may target (S1/S2 Master Bank: BEFF, GBUS, SEFF, RBUS).
const _mixerObjects = [
  'BEFF', 'PEFF', 'SEFF', 'SCEF', 'IBUS', 'GBUS', 'RBUS', 'MBUS', 'VCA ', //
];

const _propertyNames = {0: 'volume', 1: 'pitch', 4: 'fadeGain'};
const _modulatorTypes = {0: 'ahdsr', 1: 'random', 2: 'envelope', 3: 'lfo'};

/// An item LIST as a map: body and other record chunks under their ids, collections
/// under their type (a list of records or item maps), empty raw chunks as null.
_Rec _item(BankList it) => {
  for (final c in it.children)
    switch (c) {
      BankRecord() => c.id,
      BankList() => c.type,
      BankRaw() => c.id,
    }: switch (c) {
      BankRecord() => c.record,
      BankList() => [
        for (final i in c.children)
          if (i.key != 'LCNT')
            switch (i) {
              BankRecord() => i.record,
              BankList() => _item(i),
              BankRaw() => null,
            },
      ],
      BankRaw() => null,
    },
};

/// Per-kind GUID tables (CTRL/CURV and PMLO/PARM share GUIDs, hence one per kind).
class _Index {
  _Index(BankModel bank) {
    for (final c in bank.project.children) {
      if (c is! BankList) continue;
      for (final it in c.children) {
        final String kind;
        final _Rec value;
        switch (it) {
          case BankList():
            kind = it.type;
            value = _item(it);
          case BankRecord() when it.id != 'LCNT':
            kind = it.id;
            value = it.record;
          default:
            continue;
        }
        final body = it is BankList ? value[_bodies[kind]] as _Rec? : value;
        final guid = body?['guid'] as String?;
        if (guid == null) continue;
        final t = by.putIfAbsent(kind, () => {});
        if (t.containsKey(guid)) problems.add('duplicate $kind: $guid');
        t[guid] = value;
      }
    }
  }

  final by = <String, Map<String, _Rec>>{};
  final problems = <String>[];

  Map<String, _Rec> table(String kind) => by[kind] ?? const {};

  List<_Rec> props(String kind, String guid) =>
      ((table(kind)[guid]?['PRPS'] as List?) ?? const []).cast<_Rec>();

  (String, _Rec)? instrument(String guid) {
    for (final type in _instruments.keys) {
      final v = table(type)[guid];
      if (v != null) return (type, v);
    }
    return null;
  }
}

/// What one top-level event reaches, nested events included.
class _Acc {
  final kinds = <String, int>{};
  final waveforms = <(int, int)>{};
  var unresolved = 0, programmer = 0, transitionInstruments = 0;

  String get status => unresolved > 0 || transitionInstruments > 0
      ? 'unresolved'
      : waveforms.isNotEmpty && programmer > 0
      ? 'waveforms+programmer'
      : waveforms.isNotEmpty
      ? 'waveforms'
      : programmer > 0
      ? 'programmer'
      : kinds.isNotEmpty
      ? 'no_audio_instruments'
      : 'no_instruments';
}

Object _f32OfBits(int bits) {
  final d = ByteData(4)..setUint32(0, bits, Endian.little);
  final v = d.getFloat32(0, Endian.little);
  return v.isFinite ? v : 'f32:${bits.toRadixString(16).padLeft(8, '0')}';
}

class _Resolver {
  _Resolver(this.ix, this.pathOf, this.samples, this.sampleFile) {
    for (final v in ix.table('EVIT').values) {
      final e = (v['EVIB'] as _Rec)['event'] as String;
      nested[e] = (nested[e] ?? 0) + 1;
    }
    for (final v in ix.table('EVNT').values) {
      masters.add((v['EVTB'] as _Rec)['masterTrack'] as String);
    }
    for (final (kind, into) in [('GBUS', tracksOf), ('RBUS', returnsOf)]) {
      for (final MapEntry(:key, :value) in ix.table(kind).entries) {
        final out =
            ((value[_bodies[kind]] as _Rec)['routable'] as _Rec)['output']
                as String;
        // A return bus is an event's own only when it feeds the master track.
        if (into == returnsOf && !masters.contains(out)) continue;
        (into[out] ??= []).add(key);
      }
    }
    mixerBank = ix.table('MBUS').keys.any((g) => !masters.contains(g));
  }

  final _Index ix;
  final String? Function(String guid)? pathOf;
  final List<Fsb5Sample>? samples;
  final String? Function(int subsound)? sampleFile;
  final problems = <String>[];
  final nested = <String, int>{};
  final tracksOf = <String, List<String>>{};

  /// Event master track → the event's return buses (S1 101/102: Echo returns).
  final returnsOf = <String, List<String>>{};
  final masters = <String>{};

  /// Whether the bank defines the mixer: an MBUS no event uses as its master
  /// track (Master Bank).
  late final bool mixerBank;

  void check(bool ok, String what, Object? guid) {
    if (!ok) problems.add('$what: $guid');
  }

  _Rec inputOf(String g) {
    final p = ix.table('PARM')[g];
    if (p != null) {
      return {
        'kind': 'parameter',
        'guid': g,
        'name': (p['PRMB'] as _Rec)['name'],
      };
    }
    if (ix.table('TMLN').containsKey(g)) return {'kind': 'timeline', 'guid': g};
    return {'kind': 'unknown', 'guid': g};
  }

  List<_Rec> properties(String kind, String g) => [
    for (final p in ix.props(kind, g)) property(p, g),
  ];

  _Rec property(_Rec p, String owner) {
    final index = p['index'] as int;
    final mapping = p['mapping'] as String;
    final map = ix.table('MAP ')[mapping];
    check(map != null || mapping == _zero, 'PROP.mapping -> MAP', mapping);
    final automation = <_Rec>[];
    for (final cg in (p['controllers'] as List).cast<String>()) {
      final c = ix.table('CTRL')[cg], curve = ix.table('CURV')[cg];
      check(c != null && curve != null, 'PROP.controller -> CTRL+CURV', cg);
      if (c == null || curve == null) continue;
      check(
        c['propertyOwner'] == owner,
        'CTRL.propertyOwner == PRPS owner',
        cg,
      );
      check(
        (c['propertyIndex'] as int) & 0xFFFFFFFF == index,
        'CTRL.propertyIndex == PROP.index',
        cg,
      );
      check(
        c['curve'] == cg && curve['owner'] == cg,
        'CTRL.curve == CTRL.guid == CURV.owner',
        cg,
      );
      final input = inputOf(c['input'] as String);
      check(input['kind'] != 'unknown', 'CTRL.input -> PARM|TMLN', cg);
      final onTimeline = input['kind'] == 'timeline';
      automation.add({
        'input': input,
        'curve': [
          for (final q in (curve['points'] as List).cast<_Rec>())
            {
              'x': onTimeline ? q['xBits'] : _f32OfBits(q['xBits'] as int),
              'y': q['y'],
              'shape': q['shape'],
              'type': q['type'],
            },
        ],
      });
    }
    final modulators = <_Rec>[];
    for (final mg in (p['modulators'] as List).cast<String>()) {
      final raw = ix.table('MODU')[mg];
      check(raw != null, 'PROP.modulator -> MODU', mg);
      if (raw == null) continue;
      final m = (raw['MODB'] as _Rec?) ?? raw;
      check(m['owner'] == owner, 'MODU.owner == PRPS owner', mg);
      check(
        (m['propertyIndex'] as int) & 0xFFFFFFFF == index,
        'MODU.propertyIndex == PROP.index',
        mg,
      );
      modulators.add({
        'type': _modulatorTypes[m['type']] ?? 'type${m['type']}',
        ...m['body'] as _Rec,
      });
    }
    return {
      'index': index,
      'name':
          _propertyNames[index] ??
          (index >= 1000 && index < 1100 ? 'effectParam${index - 1000}' : null),
      'method': p['method'],
      'type': p['type'],
      'mapping': map == null
          ? null
          : [
              for (final q in (map['points'] as List).cast<_Rec>())
                [q['x'], q['y']],
            ],
      'automation': automation,
      'modulators': modulators,
    };
  }

  /// Instruments on the current resolution path (playlists can nest instruments).
  final _onPath = <String>{};

  _Rec instrument(String g, String? placedOn, _Acc acc, List<String> stack) {
    if (!_onPath.add(g)) {
      problems.add('instrument cycle: $g');
      acc.unresolved++;
      return {'guid': g, 'kind': 'missing'};
    }
    try {
      return _instrument(g, placedOn, acc, stack);
    } finally {
      _onPath.remove(g);
    }
  }

  _Rec _instrument(String g, String? placedOn, _Acc acc, List<String> stack) {
    final hit = ix.instrument(g);
    check(hit != null, 'instrument reference -> instrument', g);
    if (hit == null) {
      acc.unresolved++;
      return {'guid': g, 'kind': 'missing'};
    }
    final (type, v) = hit;
    final (bodyId, kind) = _instruments[type]!;
    final inst = v['INST'] as _Rec;
    acc.kinds[kind] = (acc.kinds[kind] ?? 0) + 1;
    check(
      inst['timeline'] == (placedOn ?? _zero),
      'INST.timeline == placing timeline',
      g,
    );
    final routable = inst['routable'] as _Rec;
    final d = <String, Object?>{
      'guid': g,
      'kind': kind,
      for (final k in const [
        'volume', 'pitch', 'loopCount', 'flags', 'triggerChancePercent', //
        'triggerDelayMin',
        'triggerDelayMax',
        'quantization',
        'initialSeekPosition',
        'autopitchReference', 'offset3dDistance', 'maxPolyphony',
        'polyphonyLimitBehavior', 'controlParameter', 'leftTrimOffset',
        'initialSeekPercent', 'autopitchAtMinimum',
      ])
        if (inst.containsKey(k)) k: inst[k],
      'output': {
        'bus': routable['output'],
        'channelLayout': routable['channelLayout'],
        'channelMask': routable['channelMask'],
      },
      'properties': properties(type, g),
    };
    final fades = [
      for (final p in d['properties'] as List<_Rec>)
        if (p['index'] == 4)
          for (final a in (p['automation'] as List).cast<_Rec>())
            if ((a['input'] as _Rec)['kind'] == 'timeline' &&
                (a['curve'] as List).length == 2)
              {
                'start': (a['curve'] as List)[0]['x'],
                'end': (a['curve'] as List)[1]['x'],
                'gainFrom': (a['curve'] as List)[0]['y'],
                'gainTo': (a['curve'] as List)[1]['y'],
                'shape': (a['curve'] as List)[0]['shape'],
              },
    ];
    if (fades.isNotEmpty) d['fades'] = fades;
    final b = v[bodyId] as _Rec;
    switch (kind) {
      case 'single':
        if (b.containsKey('legacyLoadingMode')) {
          d['legacyLoadingMode'] = b['legacyLoadingMode'];
        }
        // The zero GUID is an empty single (no audio in the bank; S2 has 168).
        final wg = b['waveform'] as String;
        d['waveform'] = wg == _zero ? null : waveform(wg, acc);
      case 'multi' || 'scatterer':
        final pl = v['PLST'] as _Rec;
        d['playlist'] = {
          'playMode': pl['playMode'],
          'selectionMode': pl['selectionMode'],
          'entries': [
            for (final e in (pl['entries'] as List).cast<_Rec>())
              {
                'weight': e['weight'],
                'instrument': instrument(
                  e['instrument'] as String,
                  null,
                  acc,
                  stack,
                ),
              },
          ],
        };
        if (kind == 'scatterer') {
          for (final k in const [
            'maxSpawnPolyphony',
            'spawnCount',
            'spawnIntervalMin',
            'spawnIntervalMax', //
            'legacyRange0',
            'legacyRange1',
            'spawnPolyphonyLimitBehavior',
            'spawnRate',
          ]) {
            if (b.containsKey(k)) d[k] = b[k];
          }
        }
      case 'programmer':
        d['name'] = b['name'];
        acc.programmer++;
      case 'event':
        d['snapshotIntensity'] = b['snapshotIntensity'];
        final eg = b['event'] as String;
        final ev = ix.table('EVNT')[eg];
        check(ev != null, 'EVIB.event -> event in the same bank', eg);
        if (ev == null) {
          acc.unresolved++;
          d['event'] = {'guid': eg, 'missing': true};
        } else if (stack.contains(eg) || stack.length > 8) {
          problems.add('event instrument cycle: $eg');
          acc.unresolved++;
          d['event'] = {'guid': eg, 'missing': true};
        } else {
          final sub = event(ev, acc, [...stack, eg]);
          final params = {
            for (final p in (sub['parameters'] as List).cast<_Rec>()) p['guid'],
          };
          final stubs = (b['parameterStubs'] as List).cast<_Rec>();
          d['parameterStubs'] = [
            for (final st in stubs) {...st},
          ];
          for (final st in stubs) {
            check(
              params.contains(st['parameter']),
              'EVIB stub parameter -> nested event parameter',
              st['parameter'],
            );
          }
          d['event'] = sub;
        }
    }
    return d;
  }

  _Rec waveform(String wg, _Acc acc) {
    final w = ix.table('WAV ')[wg];
    check(w != null, 'WAIB.waveform -> WAV', wg);
    if (w == null) {
      acc.unresolved++;
      return {'guid': wg, 'missing': true};
    }
    final fsb = w['soundBankIndex'] as int, sub = w['subsoundIndex'] as int;
    final s = samples;
    // Without samples, the WAV is taken as is; with them, the subsound must exist.
    final ok = s == null || (fsb == 0 && sub >= 0 && sub < s.length);
    check(ok, 'WAV -> existing FSB5 subsound', wg);
    if (!ok) {
      acc.unresolved++;
    } else {
      acc.waveforms.add((fsb, sub));
    }
    final sample = ok && s != null ? s[sub] : null;
    final file = ok ? sampleFile?.call(sub) : null;
    return {
      'guid': w['guid'],
      'fsb': fsb,
      'subsound': sub,
      if (sample != null) ...{
        'name': sample.name,
        'frames': sample.numSamples,
        'rate': sample.frequency,
        'channels': sample.channels,
      },
      'file': ?file,
    };
  }

  _Rec bus(String kind, String g) {
    final v = ix.table(kind)[g];
    if (v == null) return {'guid': g, 'missing': true};
    final b = v['BUS '] as _Rec;
    final head = v[_bodies[kind]] as _Rec;
    final strip = b['mixerStrip'] as _Rec;
    final pre = (b['preFaderEffects'] as List).cast<String>();
    final post = (b['postFaderEffects'] as List).cast<String>();
    final effects = <_Rec>[];
    final sends = <_Rec>[];
    List<Object?> params(_Rec e) =>
        ((e['PMEF'] as _Rec?)?['parameters'] as List?) ?? const [];
    for (final fx in [...pre, ...post]) {
      final prefader = pre.contains(fx);
      if (ix.table('BEFF')[fx] case final e?) {
        final body = e['BEFB'] as _Rec;
        effects.add({
          'guid': fx,
          'kind': 'builtin',
          'dspType': body['dspType'],
          'bypass': body['bypass'],
          'prefader': prefader,
          'parameters': params(e),
          'properties': properties('BEFF', fx),
        });
      } else if (ix.table('PEFF')[fx] case final e?) {
        final body = e['PEFB'] as _Rec;
        effects.add({
          'guid': fx,
          'kind': 'plugin',
          'plugin': body['plugin'],
          'name': body['name'],
          'bypass': body['bypass'],
          'prefader': prefader,
          'parameters': params(e),
          'properties': properties('PEFF', fx),
        });
      } else if (ix.table('SEFF')[fx] case final e?) {
        final body = e['SEFB'] as _Rec;
        final rb = body['returnBus'] as String;
        final send = {
          'returnBus': rb,
          'returnPath': pathOf?.call(rb),
          'level': body['level'],
        };
        sends.add(send);
        effects.add({
          'guid': fx,
          'kind': 'send',
          ...send,
          'bypass': body['bypass'],
          'prefader': prefader,
          'properties': properties('SEFF', fx),
        });
      } else if (ix.table('SCEF')[fx] case final e?) {
        // A sidechain in the chain feeds its targets' compressors (dialog ducking).
        effects.add({
          'guid': fx,
          'kind': 'sidechain',
          'active': e['active'],
          'targets': e['targets'],
          'prefader': prefader,
        });
      } else {
        check(false, 'bus effect -> BEFF|PEFF|SEFF|SCEF', fx);
      }
    }
    final routable = head['routable'] as _Rec?;
    return {
      'guid': g,
      'kind': kind,
      if (routable != null) ...{
        'output': routable['output'],
        'outputPath': pathOf?.call(routable['output'] as String),
      },
      'volume': strip['volume'],
      'pitch': strip['pitch'],
      // FMOD_SPEAKERMODE: 2 mono, 3 stereo (decides the panner's law).
      'inputChannelLayout': b['inputChannelLayout'],
      'effects': effects,
      'sends': sends,
      'properties': properties(kind, g),
    };
  }

  _Rec _vca(_Rec body) => {
    'guid': body['guid'],
    'strips': body['strips'],
    'volume': (body['mixerStrip'] as _Rec)['volume'],
    'pitch': (body['mixerStrip'] as _Rec)['pitch'],
  };

  /// The bank's mixer: buses no event owns (returns, group buses, the master
  /// bus), VCAs and sidechains (see formats/telltale/fmod-bank.md, "Buses,
  /// effects and mixer").
  _Rec mixer() {
    final owned = <String>{};
    for (final v in ix.table('EVNT').values) {
      final master = (v['EVTB'] as _Rec)['masterTrack'] as String;
      owned
        ..add(master)
        ..addAll(tracksOf[master] ?? const [])
        ..addAll(returnsOf[master] ?? const []);
    }
    return {
      'buses': [
        for (final kind in const ['GBUS', 'RBUS', 'MBUS'])
          for (final g in ix.table(kind).keys)
            if (!owned.contains(g)) bus(kind, g),
      ],
      'vcas': [
        for (final v in ix.table('VCA ').values)
          _vca((v['VCAB'] as _Rec?) ?? v),
      ],
      'sidechains': [
        for (final v in ix.table('SCEF').values)
          {'guid': v['guid'], 'active': v['active'], 'targets': v['targets']},
      ],
    };
  }

  _Rec event(_Rec v, _Acc acc, List<String> stack) {
    final e = v['EVTB'] as _Rec;
    final g = e['guid'] as String;
    final path = pathOf?.call(g);
    final snapshot = e['snapshot'] as String;
    final kind = snapshot != _zero
        ? 'snapshot'
        : path != null
        ? 'event'
        : nested.containsKey(g)
        ? 'nested'
        : 'unnamed';
    final d = <String, Object?>{
      'guid': g,
      'path': path,
      'kind': kind,
      'referencedBy': nested[g] ?? 0,
      for (final k in const [
        'maxPolyphony',
        'priority',
        'schedulingMode',
        'polyphonyLimitBehavior', //
        'dopplerScale', 'legacyU8', 'triggerCooldown',
      ])
        if (e.containsKey(k)) k: e[k],
      'userProperties': [
        ...e['userFloats'] as List,
        ...e['userStrings'] as List,
      ],
    };
    if (kind == 'snapshot') {
      check(ix.table('SNAP').containsKey(snapshot), 'EVTB.snapshot -> SNAP', g);
      if (ix.table('SNAP')[snapshot]?['SNAB'] case final _Rec sn) {
        d['snapshot'] = {
          'guid': snapshot,
          for (final k in const [
            'priority',
            'entries',
            'blending',
            'resolutionMethod',
            'intensity', //
          ])
            k: sn[k],
          'properties': properties('SNAP', snapshot),
        };
        // Snapshots elsewhere target Master Bank objects; in it, every target is local.
        if (mixerBank) {
          for (final en in (sn['entries'] as List).cast<_Rec>()) {
            final t = en['target'];
            check(
              _mixerObjects.any((k) => ix.table(k).containsKey(t)),
              'SNAB entry target -> mixer object',
              t,
            );
          }
        }
      }
      check(e['inputBus'] == _zero, 'snapshot EVTB.inputBus == zero', g);
    } else {
      check(
        ix.table('IBUS').containsKey(e['inputBus']),
        'EVTB.inputBus -> IBUS',
        g,
      );
      d['inputBus'] = bus('IBUS', e['inputBus'] as String);
    }
    final master = e['masterTrack'] as String;
    check(ix.table('MBUS').containsKey(master), 'EVTB.masterTrack -> MBUS', g);
    d['masterTrack'] = bus('MBUS', master);
    final tracks = [...?tracksOf[master]]..sort();
    d['tracks'] = [for (final t in tracks) bus('GBUS', t)];
    d['returns'] = [
      for (final t in [...?returnsOf[master]]..sort()) bus('RBUS', t),
    ];
    final trackSet = {...tracks, master};
    d['properties'] = properties('EVNT', g);

    final params = <_Rec>[];
    final paramSet = <String>{};
    // A parameter box whose instrument sits on a timeline is a trigger condition on
    // that timeline placement, not a second placement (S2 201 Music, docs/formats/
    // fmod-bank.md). Instrument GUID → its conditions.
    final conditionsOf = <String, List<_Rec>>{};
    for (final pg in (e['parameterLayouts'] as List).cast<String>()) {
      final pl = ix.table('PMLO')[pg], pr = ix.table('PARM')[pg];
      check(pl != null && pr != null, 'EVTB.parameterLayouts -> PMLO+PARM', pg);
      if (pl == null || pr == null) {
        acc.unresolved++;
        continue;
      }
      final p = pl['PMLB'] as _Rec, r = pr['PRMB'] as _Rec;
      check(p['parameter'] == pg, 'PMLB.parameter == PMLB.guid', pg);
      check(p['legacyParent'] == g, 'PMLB.legacyParent == owning event', pg);
      final legacy = r['legacyGuids'] as List;
      check(
        legacy.length == 1 && legacy.single == pg,
        'PRMB.legacyGuids == [itself]',
        pg,
      );
      final ctro = ((pl['CTRO'] as _Rec)['controllers'] as List).cast<String>();
      for (final cg in ctro) {
        check(
          ix.table('CTRL')[cg]?['input'] == pg,
          'PMLO.CTRO controller input == parameter',
          cg,
        );
      }
      final sheet = <_Rec>[], conditions = <_Rec>[];
      for (final bx in (p['triggerBoxes'] as List).cast<_Rec>()) {
        final ig = bx['instrument'] as String;
        final on = (ix.instrument(ig)?.$2['INST'] as _Rec?)?['timeline'];
        if (on != null && on != _zero) {
          check(
            on == e['timeline'],
            'parameter condition instrument is on the event timeline',
            ig,
          );
          conditions.add({
            'instrument': ig,
            'start': bx['start'],
            'length': bx['length'],
          });
          (conditionsOf[ig] ??= []).add({
            'parameter': pg,
            'name': r['name'],
            'start': bx['start'],
            'length': bx['length'],
          });
        } else {
          sheet.add({
            'start': bx['start'],
            'length': bx['length'],
            'instrument': instrument(ig, null, acc, stack),
          });
        }
      }
      params.add({
        'guid': pg,
        for (final k in const [
          'name', 'type', 'minimum', 'maximum', 'defaultValue', 'velocity', //
          'seekSpeed', 'seekSpeedDown',
        ])
          if (r.containsKey(k)) k: r[k],
        'controllers': ctro.length,
        'properties': properties('PARM', pg),
        'instruments': sheet,
        if (conditions.isNotEmpty) 'conditions': conditions,
      });
      paramSet.add(pg);
    }
    d['parameters'] = params;

    final t = ix.table('TMLN')[e['timeline']];
    check(t != null, 'EVTB.timeline -> TMLN', g);
    if (t == null) {
      acc.unresolved++;
      return d;
    }
    final tb = t['TLNB'] as _Rec;
    final tg = tb['guid'] as String;
    check(tb['legacyParent'] == g, 'TLNB.legacyParent == owning event', g);
    for (final cg
        in ((t['CTRO'] as _Rec)['controllers'] as List).cast<String>()) {
      check(
        ix.table('CTRL')[cg]?['input'] == tg,
        'TMLN.CTRO controller input == timeline',
        cg,
      );
    }
    final placed = <(int, _Rec)>[];
    var end = 0;
    for (final (boxes, timelocked) in [
      (tb['triggerBoxes'] as List, false),
      (tb['timelockedTriggerBoxes'] as List, true),
    ]) {
      for (final bx in boxes.cast<_Rec>()) {
        final ig = bx['instrument'] as String;
        final start = bx['start'] as int, length = bx['length'] as int;
        final inst = instrument(ig, tg, acc, stack);
        check(
          trackSet.contains((inst['output'] as _Rec?)?['bus']),
          'timeline instrument output -> event track/master track',
          ig,
        );
        for (final f in ((inst['fades'] as List?) ?? const []).cast<_Rec>()) {
          final fs = f['start'] as int, fe = f['end'] as int;
          check(
            start <= fs && fs <= fe && fe <= start + length + 1,
            'fade curve lies inside its placement',
            ig,
          );
        }
        placed.add((
          placed.length,
          {
            'start': start,
            'length': length,
            'timelocked': timelocked,
            'instrument': inst,
            'parameterConditions': ?conditionsOf[ig],
          },
        ));
        if (start + length > end) end = start + length;
      }
    }
    // By start; timelocked before async at the same start; otherwise file order.
    placed.sort((a, b) {
      final s = (a.$2['start'] as int).compareTo(b.$2['start'] as int);
      if (s != 0) return s;
      final l = (a.$2['timelocked'] == true ? 0 : 1).compareTo(
        b.$2['timelocked'] == true ? 0 : 1,
      );
      return l != 0 ? l : a.$1.compareTo(b.$1);
    });
    final markers = {
      for (final m in (tb['namedMarkers'] as List).cast<_Rec>()) m['guid']: m,
    };
    final transitions = <_Rec>[];
    for (final x in (t['TRNS'] as List).cast<_Rec>()) {
      final r = x['TRNB'] as _Rec, tt = x['TRTL'] as _Rec?;
      final dest = r['destination'] as String;
      check(
        markers.containsKey(dest),
        'TRNB.destination -> named marker of the timeline',
        r['guid'],
      );
      final conditions = r['conditions'] as List?;
      check(
        (conditions?.length ?? 0) <= 1,
        'TRNB has at most one condition',
        r['guid'],
      );
      final cond = (r['condition'] ?? conditions?.firstOrNull) as _Rec?;
      final condParam = cond?['parameter'];
      check(
        condParam == null || condParam == _zero || paramSet.contains(condParam),
        'TRNB.condition.parameter -> event parameter',
        r['guid'],
      );
      if (tt != null) {
        final n =
            (tt['timelockedTriggerBoxes'] as List).length +
            (tt['triggeredTriggerBoxes'] as List).length;
        if (n > 0) {
          acc.transitionInstruments += n;
          problems.add(
            'transition timeline instruments are not resolved: ${r['guid']}',
          );
        }
      }
      transitions.add({
        'guid': r['guid'],
        'kind': dest == r['guid'] ? 'loop' : 'transition',
        'start': r['start'],
        'end': r['end'],
        'destination': dest,
        'destinationPosition': markers[dest]?['position'],
        'condition': condParam == null || condParam == _zero ? null : cond,
        'quantization': r['quantization'],
        'chancePercent': r['chancePercent'],
        'flags': r['flags'],
        'legacyBool': r['legacyBool'],
        'transitionTimeline': tt,
      });
    }
    final placedGuids = {
      for (final p in placed) (p.$2['instrument'] as _Rec)['guid'],
    };
    for (final ig in conditionsOf.keys) {
      if (!placedGuids.contains(ig)) {
        problems.add(
          'parameter condition instrument is not placed on the timeline: $ig',
        );
      }
    }
    d['timeline'] = {
      'guid': tg,
      'instruments': [for (final p in placed) p.$2],
      'end': end,
      'markers': tb['namedMarkers'],
      'tempoMarkers': tb['tempoMarkers'],
      'legacyU32s': tb['legacyU32s'],
      'transitions': transitions,
    };
    return d;
  }
}

/// Resolves every event of [bank]: its timeline, parameter sheets and instruments,
/// down to the FSB5 subsound of each waveform.
/// - [pathOf] names events and buses (the strings bank), so an event is `event`
///   when named, `nested` when an event instrument uses it, `unnamed` otherwise, or
///   `snapshot`.
/// - [samples] (the bank's FSB5) adds sample facts and checks each subsound exists.
/// - [sampleFile] gives the converted file of a subsound.
ResolvedEvents resolveEvents(
  BankModel bank, {
  String? Function(String guid)? pathOf,
  List<Fsb5Sample>? samples,
  String? Function(int subsound)? sampleFile,
}) {
  final ix = _Index(bank);
  final r = _Resolver(ix, pathOf, samples, sampleFile);
  final events = <Map<String, Object?>>[];
  final tally = <String, int>{};
  for (final v in ix.table('EVNT').values) {
    final acc = _Acc();
    final g = (v['EVTB'] as _Rec)['guid'] as String;
    final d = r.event(v, acc, [g])
      ..['status'] = acc.status
      ..['waveformCount'] = acc.waveforms.length;
    final key = '${d['kind']}|${d['status']}';
    tally[key] = (tally[key] ?? 0) + 1;
    events.add(d);
  }
  final kinds = <String, int>{
    for (final MapEntry(:key, :value) in _instruments.entries)
      if (ix.table(key).isNotEmpty) value.$2: ix.table(key).length,
  };
  final mixer = r.mixer();
  return ResolvedEvents(
    events,
    [...ix.problems, ...r.problems],
    tally,
    kinds,
    mixer,
  );
}
