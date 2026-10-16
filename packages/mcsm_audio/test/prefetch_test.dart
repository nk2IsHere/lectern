import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:test/test.dart';

import 'support/event_json.dart';

// Audio preload spec: an event asks for its in-memory waveforms (through
// multis, scatterers and nested events), never its streamed ones; each path once per
// scene.
void main() {
  final bank = EventBank.fromJson(
    {
      'events': [
        event(
          'event:/a',
          placements: [
            placed(single('one.ogg'), start: 0, length: 48000),
            placed(
              multi([single('two.ogg'), single('three.ogg')]),
              start: 0,
              length: 48000,
            ),
            placed(
              {...single('streamed.ogg'), 'legacyLoadingMode': 2},
              start: 0,
              length: 48000,
            ),
            placed(
              {
                ...single('x'),
                'kind': 'event',
                'waveform': null,
                'timeline': {
                  'placements': [
                    placed(single('nested.ogg'), start: 0, length: 48000),
                  ],
                },
              },
              start: 0,
              length: 48000,
            ),
            placed(
              {
                ...multi([single('spawn.ogg')]),
                'kind': 'scatterer',
                'spawnIntervalMin': 1.0,
                'spawnIntervalMax': 2.0,
              },
              start: 0,
              length: 48000,
              timelocked: false,
            ),
          ],
        ),
      ],
    },
    name: 'B',
    dir: '/bank',
  );

  test('an event asks for its in-memory waveforms, a line for its file, '
      'each once per scene', () {
    final asked = <String>[];
    final p = AudioPrefetch([bank], slice: '/s', want: asked.add);
    expect(p.event('event:/a'), isTrue);
    expect(asked.toSet(), {
      '/bank/one.ogg',
      '/bank/two.ogg',
      '/bank/three.ogg',
      '/bank/nested.ogg',
      '/bank/spawn.ogg',
    });
    p.voice('1.mp3');
    expect(asked.last, '/s/audio/voice/1.mp3');
    final n = asked.length;
    p
      ..event('event:/a')
      ..voice('1.mp3');
    expect(asked.length, n);
    p.sceneChanged();
    p.event('event:/a');
    expect(asked.length, n + 5);
    expect(p.event('event:/none'), isFalse);
  });
}
