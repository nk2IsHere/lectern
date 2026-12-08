/// Lists what S1's (or S2's) banks use that mcsm_audio's event player has to
/// support: instrument kinds, built-in and plugin effects, modulators and
/// instrument trigger settings, each counted and with the events that use it.
///
/// usage: dart run tool/inventory.dart [s1|s2] [--names=N] [--params=5,6,Distortion]
///   (--params: also list the stored parameters of those effects)
library;

import 'dart:io';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';

/// FMOD_DSP_TYPE (fmod_dsp.h): 1.06's, and 1.09's additions from 33.
const dspNames = {
  1: 'mixer', 2: 'oscillator', 3: 'lowpass', 4: 'itlowpass', 5: 'highpass',
  6: 'echo', 7: 'fader', 8: 'flange', 9: 'distortion', 10: 'normalize',
  11: 'limiter', 12: 'parameq', 13: 'pitchshift', 14: 'chorus', //
  17: 'itecho', 18: 'compressor', 19: 'sfxreverb', 20: 'lowpass_simple',
  21: 'delay', 22: 'tremolo', 24: 'send', 25: 'return',
  26: 'highpass_simple', 27: 'pan', 28: 'three_eq', 29: 'fft',
  30: 'loudness_meter', 31: 'envelopefollower', 32: 'convolutionreverb',
  33: 'channelmix', 34: 'transceiver', 35: 'objectpan', 36: 'multiband_eq',
};

void main(List<String> args) {
  final season = args.firstWhere(
    (a) => !a.startsWith('--'),
    orElse: () => 's1',
  );
  final names = int.parse(
    args
        .firstWhere((a) => a.startsWith('--names='), orElse: () => '--names=8')
        .substring(8),
  );
  final params = {
    for (final a in args.where((a) => a.startsWith('--params=')))
      for (final t in a.substring(9).split(',')) int.tryParse(t) ?? t,
  };
  final dir =
      Platform.environment['MCSM_${season.toUpperCase()}'] ??
      '${Directory.current.path}/../../$season';
  final vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
  final strings = () {
    final e = vfs.resolve('Master Bank.strings.bank')!;
    return FevBank.parse(e.open().read(0, e.entry.size)).strings!;
  }();
  final banks = [
    for (final c in vfs.allCopies())
      if (c.first.name.toLowerCase().endsWith('.bank')) c.first.name,
  ]..sort();
  final uses = <String, Map<String, int>>{};
  void use(String what, String who) {
    final m = uses.putIfAbsent(what, () => {});
    m[who] = (m[who] ?? 0) + 1;
  }

  for (final name in banks) {
    final e = vfs.resolve(name)!;
    final bytes = e.open().read(0, e.entry.size);
    final r = resolveEvents(
      BankModel.parse(bytes),
      pathOf: strings.pathOf,
      samples: FevBank.parse(bytes).fsb?.samples,
    );
    final bank = name.replaceAll('.bank', '');
    void effects(Map b, String who) {
      use('strip input layout ${b['inputChannelLayout']} (${b['kind']})', who);
      for (final fx in (b['effects'] as List? ?? const []).cast<Map>()) {
        final ps = (fx['parameters'] as List? ?? const []).cast<Map>();
        if (fx['dspType'] == 27 && ps.length > 20) {
          use(
            'pan mode ${ps[0]['value']} target speaker mode ${ps[20]['value']}'
            '${(ps[17]['value'] as num) > 0 ? ' (3D)' : ' (2D)'}',
            who,
          );
        }
        if (fx['dspType'] == 18 && ps.length > 6 && ps[6]['value'] == false) {
          use('compressor unlinked (1.09)', who);
        }
        final k = switch (fx['kind']) {
          'builtin' =>
            'dsp ${fx['dspType']} ${dspNames[fx['dspType']] ?? '?'}'
                '${fx['bypass'] == true ? ' (bypassed)' : ''}',
          'plugin' => 'plugin ${fx['plugin']} / ${fx['name']}',
          final k => 'effect $k',
        };
        use(k, who);
        if (params.contains(fx['dspType']) || params.contains(fx['name'])) {
          final v = [
            for (final p in (fx['parameters'] as List).cast<Map>())
              p['value'] is double
                  ? (p['value'] as double).toStringAsFixed(3)
                  : p['value'] ?? p['data'],
          ];
          use('  $k parameters $v', who);
        }
        for (final p in (fx['properties'] as List? ?? const []).cast<Map>()) {
          for (final m in (p['modulators'] as List? ?? const []).cast<Map>()) {
            use('modulator ${m['type']} on effect property', who);
          }
        }
      }
      for (final p in (b['properties'] as List? ?? const []).cast<Map>()) {
        for (final m in (p['modulators'] as List? ?? const []).cast<Map>()) {
          use('modulator ${m['type']} on bus property ${p['index']}', who);
        }
      }
    }

    void instrument(Map i, String who, String where) {
      use('instrument ${i['kind']} ($where)', who);
      for (final p in (i['properties'] as List? ?? const []).cast<Map>()) {
        for (final m in (p['modulators'] as List? ?? const []).cast<Map>()) {
          use(
            'modulator ${m['type']} on instrument property ${p['index']}',
            who,
          );
        }
        if ((p['automation'] as List? ?? const []).isNotEmpty) {
          // Indices past the property ids are nested-event parameter stubs.
          final k = (p['index'] as int) > 100000
              ? 'a nested-event parameter stub'
              : 'instrument property ${p['index']}';
          use('automation on $k', who);
        }
      }
      final chance = (i['triggerChancePercent'] as num?) ?? 100;
      if (chance < 100) use('instrument trigger chance < 100', who);
      final dMin = (i['triggerDelayMin'] as num?) ?? 0;
      final dMax = (i['triggerDelayMax'] as num?) ?? 0;
      if (dMin != 0 || dMax != 0) use('instrument trigger delay', who);
      final q = i['quantization'] as Map?;
      if (q != null && (q['unit'] ?? 0) != 0) {
        use('instrument quantization', who);
      }
      if (((i['initialSeekPosition'] as num?) ?? 0) != 0) {
        use('instrument initial seek', who);
      }
      for (final k in ['leftTrimOffset', 'initialSeekPercent']) {
        if (((i[k] as num?) ?? 0) != 0) {
          use('instrument $k (1.09) ($where)', who);
        }
      }
      if (((i['autopitchAtMinimum'] as num?) ?? 0) != 0) {
        use('instrument autopitchAtMinimum (1.09)', who);
      }
      if (i['kind'] == 'scatterer' && ((i['spawnRate'] as num?) ?? 1) != 1) {
        use('scatterer spawn rate ${i['spawnRate']} (1.09)', who);
      }
      if (((i['maxPolyphony'] as num?) ?? 0) > 0) {
        use(
          'instrument max polyphony ${i['maxPolyphony']}'
          ' behaviour ${i['polyphonyLimitBehavior']}',
          who,
        );
      }
      final lc = i['loopCount'] as int? ?? 0;
      if (lc != 0) use('instrument loopCount $lc ($where)', who);
      final pl = i['playlist'] as Map?;
      if (pl != null) {
        use(
          'playlist ${i['kind']} playMode ${pl['playMode']} selection ${pl['selectionMode']}',
          who,
        );
        for (final en in (pl['entries'] as List).cast<Map>()) {
          instrument(en['instrument'] as Map, who, 'playlist entry');
        }
      }
      if (i['kind'] == 'scatterer') {
        use(
          'scatterer spawn count ${i['spawnCount']} maxPoly ${i['maxSpawnPolyphony']}'
          ' behaviour ${i['spawnPolyphonyLimitBehavior']}',
          who,
        );
      }
      if (i['event'] case final Map sub when i['kind'] == 'event') {
        if (sub['missing'] == true) {
          use('event instrument -> missing event', who);
        } else {
          if ((i['parameterStubs'] as List? ?? const []).isNotEmpty) {
            use('event instrument with parameter stubs', who);
          }
          event(sub, who);
        }
      }
    }

    void Function(Map, String) ev = (_, _) {};
    ev = (Map d, String who) {
      use(
        'event max polyphony ${d['maxPolyphony']}'
        ' behaviour ${d['polyphonyLimitBehavior']}',
        who,
      );
      if (((d['triggerCooldown'] as num?) ?? 0) != 0) {
        use('event trigger cooldown (1.09)', who);
      }
      for (final k in const ['masterTrack', 'inputBus']) {
        if (d[k] case final Map b) effects(b, who);
      }
      for (final k in const ['tracks', 'returns']) {
        for (final b in (d[k] as List? ?? const []).cast<Map>()) {
          effects(b, who);
        }
      }
      for (final p in (d['properties'] as List? ?? const []).cast<Map>()) {
        for (final m in (p['modulators'] as List? ?? const []).cast<Map>()) {
          use('modulator ${m['type']} on event property ${p['index']}', who);
        }
      }
      final tl = d['timeline'] as Map?;
      for (final p in (tl?['instruments'] as List? ?? const []).cast<Map>()) {
        instrument(
          p['instrument'] as Map,
          who,
          p['timelocked'] == true ? 'timelocked' : 'async',
        );
      }
      for (final pa in (d['parameters'] as List? ?? const []).cast<Map>()) {
        if ((pa['type'] ?? 0) != 0) use('parameter type ${pa['type']}', who);
        if (((pa['seekSpeedDown'] as num?) ?? 0) != 0) {
          use('parameter seek speed down (1.09)', who);
        }
        for (final s in (pa['instruments'] as List? ?? const []).cast<Map>()) {
          instrument(s['instrument'] as Map, who, 'parameter sheet');
        }
      }
    };
    event = ev;
    for (final d in r.events) {
      if (d['kind'] == 'nested' || d['kind'] == 'unnamed') continue;
      ev(d, '${d['path'] ?? d['guid']} [$bank]');
    }
    for (final b in (r.mixer['buses'] as List).cast<Map>()) {
      effects(
        b,
        'mixer ${b['kind']} ${strings.pathOf(b['guid'] as String) ?? b['guid']} [$bank]',
      );
    }
  }
  final keys = uses.keys.toList()..sort();
  for (final k in keys) {
    final m = uses[k]!;
    final total = m.values.fold(0, (a, b) => a + b);
    print('$k: $total uses in ${m.length} events/buses');
    final who = m.keys.toList()..sort();
    for (final w in who.take(names)) {
      print('    $w${m[w]! > 1 ? ' ×${m[w]}' : ''}');
    }
    if (who.length > names) print('    … ${who.length - names} more');
  }
  vfs.close();
}

void Function(Map, String) event = (_, _) {};
