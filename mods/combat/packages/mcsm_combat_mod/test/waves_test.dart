import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final values = rules('''
- scene: a
  more:
    lost:
      - {after: 2, add: {Zombie: 2}}
      - {left: 1, add: {Stray: 1, Zombie: 1}}
''').more['lost']!;

  /// The kinds that come in [seconds] while [alive] others live.
  List<String> play(Waves w, double seconds, int alive) {
    final came = <String>[];
    for (var i = 0; i < seconds * 60; i++) {
      final kind = w.update(1 / 60, alive);
      if (kind == null) continue;
      came.add(kind);
      w.came(0.1);
    }
    return came;
  }

  test('a wave comes by the time and the next one by those who are left', () {
    final w = Waves(values, 1);
    expect(play(w, 1.9, 2), isEmpty);
    expect(play(w, 1, 2), ['Zombie', 'Zombie']);
    expect(w.open, isTrue);
    expect(play(w, 9, 4), isEmpty);
    expect(play(w, 1, 1), ['Stray', 'Zombie']);
    expect(w.open, isFalse);
  });

  test('a wave comes as soon as nobody is left', () {
    expect(play(Waves(values, 1), 0.1, 0), isNotEmpty);
  });

  test('no more than eight live at once', () {
    final w = Waves(values, 1);
    expect(play(w, 4, Waves.most), isEmpty);
    expect(w.open, isTrue);
    expect(play(w, 0.5, 7), hasLength(2));
  });

  test('the setting has its factor', () {
    expect(Waves(values, 0).open, isFalse);
    expect(play(Waves(values, 0), 9, 0), isEmpty);
    expect(play(Waves(values, 1.5), 9, 2), hasLength(3));
  });

  test('a snapshot goes on in the same way', () {
    final a = Waves(values, 1)..update(2, 5);
    final reg = SnapRegistry(), w = SnapWriter(reg);
    a.snapWrite(w);
    w.finish();
    final b = Waves(values, 1)..snapRead(SnapReader(reg, w.takeBytes()));
    expect(play(b, 9, 5), ['Zombie', 'Zombie']);
    expect(play(b, 9, 1), hasLength(2));
  });
}
