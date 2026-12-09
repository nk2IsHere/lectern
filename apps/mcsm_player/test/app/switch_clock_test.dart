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

  test(
    'a pause menu over the hidden scene ends its hold at its first frame',
    () {
      final logged = <String>[];
      var now = 0;
      final c = SwitchClock(logged.add, clockUs: () => now);
      c.painted(9, 692.9);
      now = 16667;
      c.request('cut', 'adv_a.scene', 692.97, asked: 10);
      // Each frame of the menu's 30 s, about 1,800 of them at 60 Hz, draws no
      // picture and shows at once.
      for (var seq = 11, t = 692.97; seq < 1811; seq++, t += 1 / 60) {
        now += 16667;
        c.tick();
        c.section('render.gpu', 5);
        c.painted(seq, t);
      }
      final r = c.finished.single;
      expect(r['ms'], closeTo(16.7, 0.1));
      expect(r['ticks'], 1);
      expect(r['sections'], {'render.gpu': 5.0});
      expect(logged, isEmpty);
    },
  );

  test('time off screen does not count toward a hold', () {
    final logged = <String>[];
    var now = 0;
    final c = SwitchClock(logged.add, clockUs: () => now);
    c.painted(1, 1);
    c.request('scene', 'adv_a.scene', 1, asked: 1);
    now = 100000;
    // Minimised for 30 s with the switch open.
    c.away(true);
    now += 30000000;
    c.away(false);
    now += 50000;
    c.painted(2, 31.2);
    final r = c.finished.single;
    expect(r['ms'], 150.0);
    expect(r['frozen'], 150.0);
    expect(r['away'], 30000.0);
    expect(logged, isEmpty);
    // Off screen before the next hold starts counts from its request.
    c.away(true);
    now += 1000000;
    c.request('cut', 'adv_a.scene', 32, asked: 2);
    now += 2000000;
    c.away(false);
    now += 300000;
    c.painted(3, 34.4);
    expect(c.finished.last['ms'], 300.0);
    expect(logged.single, startsWith('slow switch: cut at 32.000 s'));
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
