import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

void main() {
  // S1's first choice row drawn at S2's top left button: the drawn rect
  // and the hidden one, in shares of the view.
  const drawn = Rect.fromLTRB(0.3, 0.70, 0.5, 0.76);
  const hidden = Rect.fromLTRB(0.4, 0.62, 0.6, 0.66);

  test('a point in a drawn control goes to the same share of its agent', () {
    final q = pointerByRects([(drawn, hidden)], const Offset(0.35, 0.73))!;
    expect(q.dx, closeTo(0.45, 1e-9));
    expect(q.dy, closeTo(0.64, 1e-9));
  });

  test('a point on a hidden agent that no control covers leaves it', () {
    final q = pointerByRects([(drawn, hidden)], const Offset(0.55, 0.63))!;
    expect(hidden.contains(q), isFalse);
    expect(q.dx, 0.55);
  });

  test('a point elsewhere is not moved', () {
    expect(pointerByRects([(drawn, hidden)], const Offset(0.1, 0.1)), isNull);
  });

  test('an open screen that asks hurries the game, a closed one does not', () {
    var asks = true;
    UiHurry.register({'hurryTest': (_) => asks});
    final m = UiModel()..open('hurryTest');
    final ui = UiReplica()..apply(m.takeDelta()!);
    expect(UiHurry.wanted([('ui', ui)]), isTrue);
    asks = false;
    expect(UiHurry.wanted([('ui', ui)]), isFalse);
    asks = true;
    m.close('hurryTest');
    ui.apply(m.takeDelta()!);
    expect(UiHurry.wanted([('ui', ui)]), isFalse);
    expect(UiHurry.wanted(const []), isFalse);
  });
}
