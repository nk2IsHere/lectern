import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

import '../support/event_bank.dart';

double f32(double x) => (ByteData(4)..setFloat32(0, x)).getFloat32(0);

void main() {
  final paths = {evA: 'event:/a', evB: 'event:/b', snap: 'snapshot:/s'};
  ResolvedEvents resolve(Uint8List b) => resolveEvents(
    BankModel.parse(b),
    pathOf: (g) => paths[g],
    samples: FevBank.parse(b).fsb!.samples,
    sampleFile: (i) => i == 0 ? 'a.ogg' : null,
  );
  Map<String, Object?> byGuid(ResolvedEvents r, String g) =>
      r.events.singleWhere((e) => e['guid'] == g);

  test(
    'events resolve to samples, fades, loops, parameter sheets, nesting',
    () {
      final r = resolve(eventBank());
      expect(r.problems, isEmpty);

      final a = byGuid(r, evA);
      expect(a['kind'], 'event');
      expect(a['path'], 'event:/a');
      final tl = a['timeline'] as Map;
      final placed = tl['instruments'] as List;
      expect(
        [for (final p in placed) (p['timelocked'], p['instrument']['kind'])],
        [(true, 'single'), (false, 'event')],
      );
      final single = placed[0]['instrument'] as Map;
      expect(single['waveform'], {
        'guid': wav0,
        'fsb': 0,
        'subsound': 0,
        'name': 'a',
        'frames': 67200,
        'rate': 48000,
        'channels': 1,
        'file': 'a.ogg',
      });
      final fade = (single['properties'] as List).single as Map;
      expect(fade['name'], 'fadeGain');
      expect(
        [
          for (final p in (fade['automation'] as List).single['curve'] as List)
            p['x'],
        ],
        [0, 67200],
      );
      expect(single['fades'], [
        {
          'start': 0,
          'end': 67200,
          'gainFrom': 0.0,
          'gainTo': 1.0,
          'shape': 0.0,
        },
      ]);
      expect([for (final t in tl['transitions'] as List) t['kind']], ['loop']);
      expect(((placed[1]['instrument'] as Map)['event'] as Map)['guid'], evC);
      expect(a['status'], 'waveforms');

      final b = byGuid(r, evB);
      final param = (b['parameters'] as List).single as Map;
      expect(param['name'], 'LangRes Trigger');
      final sheet = (param['instruments'] as List).single as Map;
      expect(sheet['start'], 0.0);
      expect(sheet['length'], f32(1.00001));
      final prog = sheet['instrument'] as Map;
      expect(prog['kind'], 'programmer');
      expect(prog['name'], 'Language Resource');
      final auto =
          ((prog['properties'] as List).single['automation'] as List).single;
      expect(auto['input'], {
        'kind': 'parameter',
        'guid': pB,
        'name': 'LangRes Trigger',
      });
      expect((auto['curve'] as List).single['x'], 0.5);
      final multi =
          ((b['timeline'] as Map)['instruments'] as List).single['instrument']
              as Map;
      expect(
        [
          for (final e in (multi['playlist'] as Map)['entries'] as List)
            e['instrument']['waveform']['file'],
        ],
        ['a.ogg', 'a.ogg'],
      );
      expect(b['status'], 'waveforms+programmer');

      expect(byGuid(r, evC)['kind'], 'nested');
      expect(byGuid(r, evC)['referencedBy'], 1);
      expect(byGuid(r, snap)['kind'], 'snapshot');
      expect(byGuid(r, snap).containsKey('inputBus'), isFalse);
      expect(r.tally, {
        'event|waveforms': 1,
        'event|waveforms+programmer': 1,
        'nested|no_instruments': 1,
        'snapshot|no_instruments': 1,
      });
      expect(r.instrumentKinds, {
        'single': 3,
        'multi': 1,
        'programmer': 1,
        'event': 1,
      });
    },
  );

  test('a timeline instrument in a parameter box is a trigger condition', () {
    final r = resolve(eventBank(distanceCondition: true));
    expect(r.problems, isEmpty);
    final a = byGuid(r, evA);
    final param = (a['parameters'] as List).single as Map;
    expect(param['name'], 'Distance');
    expect(param['instruments'], isEmpty);
    expect(param['conditions'], [
      {'instrument': sA, 'start': 0.0, 'length': 30.0},
    ]);
    final placed = ((a['timeline'] as Map)['instruments'] as List).first as Map;
    expect(placed['parameterConditions'], [
      {'parameter': pA, 'name': 'Distance', 'start': 0.0, 'length': 30.0},
    ]);
    expect(a['status'], 'waveforms');
    expect(r.tally['event|waveforms'], 1);
  });

  test('a single with the zero waveform GUID is empty, not broken', () {
    final r = resolve(eventBank(waveA: zero));
    expect(r.problems, isEmpty);
    final a = byGuid(r, evA);
    final single =
        (((a['timeline'] as Map)['instruments'] as List).first
                as Map)['instrument']
            as Map;
    expect(single['kind'], 'single');
    expect(single['waveform'], isNull);
    expect(a['status'], 'no_audio_instruments');
  });

  test(
    'a playlist listing itself is a cycle problem, not a stack overflow',
    () {
      final r = resolve(eventBank(selfPlaylist: true));
      expect(r.problems, contains('instrument cycle: $mB'));
      expect(byGuid(r, evB)['status'], 'unresolved');
    },
  );

  test('a condition instrument never placed on its timeline is a problem', () {
    final r = resolve(
      eventBank(distanceCondition: true, unplacedCondition: true),
    );
    expect(
      r.problems,
      contains(
        'parameter condition instrument is not placed on the timeline: $sZ',
      ),
    );
  });

  test('event nesting deeper than 8 is a problem, not a crash', () {
    final r = resolveEvents(BankModel.parse(nestedChainBank(12)));
    expect(r.problems, isNotEmpty);
    expect(
      r.problems.every((p) => p.startsWith('event instrument cycle: ')),
      isTrue,
    );
    expect(r.events, hasLength(12));
  });

  test(
    'mixer graph: effect parameters and automation, sends, returns, sidechains, snapshots',
    () {
      final r = resolve(eventBank());
      expect(r.problems, isEmpty);
      final a = byGuid(r, evA);
      // A bus's input format (FMOD_SPEAKERMODE: 2 mono, 3 stereo) decides
      // its panner's law.
      expect((a['masterTrack'] as Map)['inputChannelLayout'], 2);
      expect(((a['tracks'] as List).single as Map)['inputChannelLayout'], 3);
      final eq = ((a['masterTrack'] as Map)['effects'] as List).single as Map;
      expect(eq['kind'], 'builtin');
      expect(eq['dspType'], 28);
      expect(eq['bypass'], false);
      expect(eq['parameters'], [
        {'type': 0, 'value': 1.5},
        {'type': 2, 'value': true},
      ]);
      final auto =
          ((eq['properties'] as List).single['automation'] as List).single
              as Map;
      expect((auto['input'] as Map)['name'], 'LangRes Trigger');
      final track = (a['tracks'] as List).single as Map;
      expect(track['sends'], [
        {'returnBus': rb, 'returnPath': null, 'level': closeTo(0.7, 1e-6)},
      ]);
      // A sidechain effect in a bus chain (S1 Master Bank: dialog ducking).
      expect((track['effects'] as List).firstWhere((e) => e['guid'] == sc), {
        'guid': sc,
        'kind': 'sidechain',
        'active': true,
        'targets': [gb],
        'prefader': false,
      });
      // rb outputs to the event's master track: the event's own return.
      expect([for (final b in a['returns'] as List) b['guid']], [rb]);
      expect(r.mixer['buses'], isEmpty);
      expect(r.mixer['sidechains'], [
        {
          'guid': sc,
          'active': true,
          'targets': [gb],
        },
      ]);
      final s = byGuid(r, snap)['snapshot'] as Map;
      expect(s['entries'], [
        {'id': 9, 'target': rb, 'propertyIndex': 1000, 'value': 0.5},
      ]);
    },
  );

  test('the mixer bank: unowned buses, VCAs, typed parameters, sidechains', () {
    final r = resolveEvents(BankModel.parse(mixerBank()));
    expect(r.problems, isEmpty);
    final buses = {
      for (final b in r.mixer['buses'] as List) (b as Map)['guid']: b,
    };
    // sm is snapshot M's master track, so it is the snapshot's, not the mixer's.
    expect(buses.keys.toSet(), {mgDialog, mgMusic, mr, mm});
    final music = buses[mgMusic] as Map;
    final fx = music['effects'] as List;
    expect((fx[0] as Map)['parameters'], [
      {'type': 0, 'value': -20.0},
      {'type': 3, 'data': '01000000'},
    ]);
    expect((fx[1] as Map)['parameters'], [
      {'type': 1, 'value': 255},
    ]);
    expect(((fx[1] as Map)['parameters'] as List).single['value'], isA<int>());
    expect(music['sends'], [
      {'returnBus': mr, 'returnPath': null, 'level': 0.5},
    ]);
    final plug = ((buses[mm] as Map)['effects'] as List).single as Map;
    expect(
      (plug['kind'], plug['plugin'], plug['name'], plug['bypass']),
      ('plugin', 'acme_limiter', 'Limiter', true),
    );
    expect(plug['parameters'], [
      {'type': 2, 'value': false},
    ]);
    expect(r.mixer['vcas'], [
      {
        'guid': vca,
        'strips': [mgMusic],
        'volume': 0.0,
        'pitch': 0.0,
      },
    ]);
    expect(r.mixer['sidechains'], [
      {
        'guid': scD,
        'active': true,
        'targets': [fxComp],
      },
    ]);
  });

  test(
    'a snapshot entry with an undefined target is a problem only in the mixer bank',
    () {
      final bad = gid(0xBAD);
      expect(
        resolveEvents(BankModel.parse(mixerBank(snapshotTarget: bad))).problems,
        ['SNAB entry target -> mixer object: $bad'],
      );
      // An event bank's snapshots target Master Bank objects.
      expect(resolve(eventBank(snapshotTarget: bad)).problems, isEmpty);
    },
  );

  test('a broken waveform reference is a problem; the event is unresolved', () {
    final r = resolve(eventBank(waveA: gid(0xDEAD)));
    expect(r.problems, [contains('WAIB.waveform -> WAV')]);
    expect(byGuid(r, evA)['status'], 'unresolved');
  });

  test('an event instrument reaching its own event is a cycle problem', () {
    final r = resolve(eventBank(nestedTarget: evA));
    expect(r.problems, contains('event instrument cycle: $evA'));
    expect(byGuid(r, evA)['status'], 'unresolved');
  });
}
