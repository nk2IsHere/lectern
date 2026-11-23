import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/session/switch_clock.dart';
import 'package:prismarine_render/prismarine_render.dart' show LoadTally;

void main() {
  test('a hold ends at the first picture of a plan asked for after it', () {
    final logged = <String>[];
    final c = SwitchClock(logged.add);
    final tally = LoadTally();
    c.painted(4, 10.0);
    c.request('cut', 'adv_a.scene', 10.0, asked: 5, tally: tally);
    c.section('sim.tick', 3);
    c.section('count.render.shown', 1);
    tally
      ..phaseNamed('prepare')
      ..add(LoadTally.texture, 2.5);
    c.tick();
    // A plan asked for before the request shows the old shot.
    c.painted(5, 10.05);
    expect(c.pending, isTrue);
    c.painted(6, 10.1);
    expect(c.pending, isFalse);
    final r = c.finished.single;
    expect(r['switch'], 'cut');
    expect(r['ticks'], 1);
    expect(r['held'], closeTo(0.1, 1e-9));
    expect(r['sections'], {'sim.tick': 3.0});
    expect(r['loads'], {
      'texture.prepare': [1, 2.5],
    });
    expect(logged, isEmpty);
  });

  test('a switch inside an open cut extends it to its own picture', () {
    final c = SwitchClock((_) {});
    c.request('cut', 'adv_a.scene', 1, asked: 1);
    c.request('scene', 'adv_b.scene', 1.1, asked: 3);
    c.painted(2, 1.2);
    expect(c.pending, isTrue);
    c.painted(4, 1.3);
    expect(c.finished.single['switch'], 'scene');
    expect(c.finished.single['scene'], 'adv_b.scene');
    expect(c.finished.single['t'], 1);
  });
}
