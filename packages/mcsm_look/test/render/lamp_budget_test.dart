import 'package:mcsm_look/src/render/builder/lamp_budget.dart';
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
}
