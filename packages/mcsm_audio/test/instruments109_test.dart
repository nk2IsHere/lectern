import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

/// FMOD 1.09's instrument rules for S2's banks (format version 0x58),
/// measured with S2's FMOD 1.09.04 (formats/telltale/fmod-runtime.md "FMOD
/// 1.09 (S2)"); S1's 1.06 banks keep theirs.
void main() {
  test('a 1.09 timelocked waveform plays once on a longer box (O: '
      'source_bat_idle3); 1.06 repeats it', () {
    for (final (v, refill) in [(0x58, false), (0x3F, true)]) {
      final p = player(
        [
          event(
            'event:/once',
            placements: [placed(single('r'), start: 0, length: 70000)],
          ),
        ],
        {'r': ramp(30000)},
        formatVersion: v,
      );
      final l = renderLeft(p.start('event:/once')!, 80000);
      expect(l[29999], closeTo(29999 / 30000, 1e-6));
      expect(l[30010] != 0, refill, reason: 'version $v');
    }
  });

  test('a looping timelocked single fills its box in 1.09 too', () {
    final p = player(
      [
        event(
          'event:/loop',
          placements: [
            placed(single('r', loopCount: -1), start: 0, length: 70000),
          ],
        ),
      ],
      {'r': ramp(30000)},
      formatVersion: 0x58,
    );
    final l = renderLeft(p.start('event:/loop')!, 80000);
    expect(l[30010], closeTo(10 / 30000, 1e-6));
  });

  test('the left trim starts the waveform that far in', () {
    final s = single('r')..['leftTrimOffset'] = 12000;
    final p = player(
      [
        event('event:/trim', placements: [placed(s, start: 0, length: 18000)]),
      ],
      {'r': ramp(30000)},
      formatVersion: 0x58,
    );
    final l = renderLeft(p.start('event:/trim')!, 20000);
    expect(l[0], closeTo(12000 / 30000, 1e-6));
    expect(l[100], closeTo(12100 / 30000, 1e-6));
  });

  test('a timelocked multi plays one entry for its box', () {
    final p = player(
      [
        event(
          'event:/tmulti',
          placements: [
            placed(multi([single('a'), single('b')]), start: 0, length: 10000),
          ],
        ),
      ],
      {'a': constant(0.25, 48000), 'b': constant(0.5, 48000)},
      formatVersion: 0x58,
    );
    final l = renderLeft(p.start('event:/tmulti')!, 12000);
    expect(l[10] == 0.25 || l[10] == 0.5, isTrue);
    expect(l.sublist(0, 10000).every((v) => v == l[10]), isTrue);
    expect(l.sublist(10000).every((v) => v == 0), isTrue);
  });

  test('a 1.09 looping timelocked single leaves its event one-shot', () {
    for (final (v, oneshot) in [(0x58, true), (0x3F, false)]) {
      final b = EventBank.fromJson(
        {
          'events': [
            event(
              'event:/os',
              placements: [
                placed(single('r', loopCount: -1), start: 0, length: 1000),
              ],
            ),
          ],
        },
        name: 'T',
        formatVersion: v,
      );
      expect(b.byPath['event:/os']!.isOneshot, oneshot, reason: 'version $v');
    }
  });
}
