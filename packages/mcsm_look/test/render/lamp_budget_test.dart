import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/lamp_budget.dart';
import 'package:mcsm_look/src/render/frame_source.dart';
import 'package:test/test.dart';

final class _Lamp with LampShare {
  _Lamp(double score) {
    this.score = score;
  }
}

void main() {
  test('the strongest lamps light and the first of them have shadows', () {
    final all = [
      for (final s in [1.0, 5.0, 0.0, 3.0]) _Lamp(s),
    ];
    chooseLamps(all, 2, 1);
    expect([for (final l in all) l.goal], [0, 1, 0, 1]);
    expect([for (final l in all) l.shadows], [false, true, false, false]);
  });

  test('a lamp keeps its shadow while it is among twice the number', () {
    final a = _Lamp(5), b = _Lamp(4);
    chooseLamps([a, b], 2, 1);
    expect(a.shadows, isTrue);
    a
      ..goal = 0
      ..score = 4;
    b
      ..goal = 0
      ..score = 5;
    chooseLamps([a, b], 2, 1);
    // The new first one takes the only shadow that there is.
    expect((a.shadows, b.shadows), (false, true));
  });

  test('a new lamp waits for the place of one that fades', () {
    final a = _Lamp(1)..level = 1, b = _Lamp(4)..level = 1, c = _Lamp(5);
    void choose() {
      for (final l in [a, b, c]) {
        l.goal = 0;
      }
      chooseLamps([a, b, c], 2, 0, room: 2);
      for (final l in [a, b, c]) {
        fadeLamp(l, 0.2, snap: false);
      }
    }

    for (final l in [a, b, c]) {
      l.seen = true;
    }
    choose();
    expect([a.level, b.level, c.level], [0.5, 1, 0]);
    choose();
    expect([a.level, b.level, c.level], [0, 1, 0]);
    choose();
    expect([a.level, b.level, c.level], [0, 1, 0.5]);
  });

  test('of the lamps that move only the first has a shadow', () {
    final all = [
      for (final s in [5.0, 4.0, 3.0, 2.0]) _Lamp(s)..moves = s > 2.5,
    ];
    chooseLamps(all, 4, 4);
    expect([for (final l in all) l.goal], [1, 1, 1, 1]);
    expect([for (final l in all) l.shadows], [true, false, false, true]);
  });

  test('a lamp fades at the border and shows at once in a new view', () {
    final l = _Lamp(1)..goal = 1;
    expect(fadeLamp(l, 0.1, snap: false), isTrue);
    expect(l.level, 1);
    l.goal = 0;
    expect(fadeLamp(l, 0.1, snap: false), isTrue);
    expect(l.level, closeTo(0.75, 1e-9));
    l
      ..score = 0
      ..shadows = true;
    expect(fadeLamp(l, 0.1, snap: false), isFalse);
    expect((l.level, l.shadows), (0, false));
  });

  test('a shadow fades when it comes or goes within a shot', () {
    final l = _Lamp(1)
      ..goal = 1
      ..shadows = true;
    fadeLamp(l, 0.1, snap: false);
    expect(l.dark, 1);
    l.shadows = false;
    fadeLamp(l, 0.1, snap: false);
    expect(l.dark, closeTo(0.75, 1e-9));
    for (var i = 0; i < 3; i++) {
      fadeLamp(l, 0.1, snap: false);
    }
    expect(l.dark, 0);
    l.shadows = true;
    fadeLamp(l, 0.1, snap: false);
    expect(l.dark, closeTo(0.25, 1e-9));
    fadeLamp(l, 0.1, snap: true);
    expect(l.dark, 1);
  });

  test('a lamp beside a character near the camera wins over a large one', () {
    final people = LampPeople()..begin(0, 0, 0, 0, 0, 1);
    SceneAgent at(double z) => SceneAgent(
      name: 'person $z',
      position: [0, 0, z],
      rotation: const [0, 0, 0, 1],
      keys: (_) => null,
      world: Float32List(16)..[14] = z,
      bones: (_) => null,
    );
    for (var z = 40.0; z > 0; z -= 4) {
      people.add(at(z));
    }
    // One behind the camera does not count.
    people.add(at(-2));
    expect(people.count, 8);
    final near = people.scoreOf(2, 1, 4, 7, 1);
    expect(near, greaterThan(people.scoreOf(2, 1, 32, 7, 1)));
    expect(people.scoreOf(0, 1, -5, 7, 1), 0);
    final street = _Lamp(0)..rate(9, 2, 100);
    expect(near, greaterThan(street.score));
  });
}
