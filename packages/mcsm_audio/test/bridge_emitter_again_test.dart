// An S2 event emitter whose agent is made again between two updates (its
// scene closed and opened in one frame) starts over, as Minecraft2.exe's
// module does (formats/s2/sound-frame.md, "An emitter's agent made again").
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

Map<String, Object?> emitter(String name, String sym) => {
  'name': name,
  'kind': 'other',
  'skeleton': null,
  'keys': {
    'Sound Event Emitter - Event Name': eventName(sym),
    'Sound Event Emitter - Play': true,
    'Sound Event Emitter - Event is Looping': true,
  },
  'props': ['module_soundevent_emitter.prop'],
};

void main() {
  useSliceFixture();

  test(
    'a made-again agent stops its instances a frame later and asks for '
    'its play at the list\'s tail, one per frame from the stops\' frame',
    () async {
      manifest([
        emitter('audioScene_eventEmitterA', 'dddd000000000001'),
        emitter('audioScene_eventEmitterB', 'dddd000000000004'),
      ]);
      final rt = Runtime(SliceIndex(fx.path))
        ..engine.rules = EngineRules.minecraft2;
      final r = Recorder();
      final serial = <String, int>{
        'audioScene_eventEmitterA': 1,
        'audioScene_eventEmitterB': 2,
      };
      final b = AudioBridge(
        rt,
        banks(),
        r,
        symbols: symbols,
        entryLive: (e) => serial.containsKey(e.name),
        entrySerial: (e) => serial[e.name],
      );
      Future<void> frame() async {
        await rt.tick(1 / 60);
        b.update();
      }

      for (var i = 0; i < 6; i++) {
        await frame();
      }
      final first = r.of<StartEvent>().map((s) => s.path).toList();
      expect(first, ['event:/amb', 'event:/torch']);
      expect(r.of<StopChannel>(), isEmpty);
      // The scene closes and opens again in one frame: new agents.
      serial
        ..['audioScene_eventEmitterA'] = 3
        ..['audioScene_eventEmitterB'] = 4;
      await frame();
      expect(r.of<StopChannel>(), isEmpty);
      await frame();
      final stops = r.of<StopChannel>().toList();
      expect(stops, hasLength(2));
      expect(stops.every((s) => s.immediate), isTrue);
      // The list's first turn is in the same sound frame as the stops.
      expect(r.of<StartEvent>().skip(2).map((s) => s.path), ['event:/amb']);
      await frame();
      expect(r.of<StartEvent>().skip(2).map((s) => s.path), [
        'event:/amb',
        'event:/torch',
      ]);
    },
  );

  test('without entrySerial, the same entry live across frames keeps its '
      'instances', () async {
    manifest([emitter('audioScene_eventEmitterA', 'dddd000000000001')]);
    final rt = Runtime(SliceIndex(fx.path))
      ..engine.rules = EngineRules.minecraft2;
    final r = Recorder();
    final b = AudioBridge(rt, banks(), r, symbols: symbols);
    await run(rt, b, 0.2);
    expect(r.of<StartEvent>(), hasLength(1));
    expect(r.of<StopChannel>(), isEmpty);
  });
}
