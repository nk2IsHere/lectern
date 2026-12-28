import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// The levels of [count] shadows of [size] texels in [layers] layers.
List<int> _levels(int count, int size, {int layers = 16}) {
  final sizes = List.filled(count, size), levels = List.filled(count, 0);
  fitShadows(sizes, levels, layers: layers);
  return levels;
}

int _cells(List<int> levels) =>
    levels.fold(0, (sum, level) => sum + (16 >> level * 2));

/// The levels of the shadows in the atlas of the corrections.
void main() {
  test('shadows that fit keep their levels', () {
    expect(_levels(16, 900), everyElement(0));
  });

  test('two shadows too many make the last three coarser', () {
    final levels = _levels(18, 900);
    expect(levels.take(15), everyElement(0));
    expect(levels.skip(15), everyElement(1));
    expect(_cells(levels), lessThanOrEqualTo(256));
  });

  test('the shadow that asks for the fewest texels goes first', () {
    final sizes = [900, 520, 900], levels = [0, 0, 0];
    fitShadows(sizes, levels, layers: 2);
    expect(levels, [0, 1, 1]);
  });

  test('a level that is coarse already goes on only after the others', () {
    final levels = _levels(80, 900);
    expect(_cells(levels), lessThanOrEqualTo(256));
    expect(levels, everyElement(greaterThan(0)));
  });

  test('more shadows than cells end at the coarsest level', () {
    expect(_levels(300, 900), everyElement(2));
  });
}
