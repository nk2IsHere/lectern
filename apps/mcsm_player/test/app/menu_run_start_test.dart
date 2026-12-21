import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';

void main() {
  test('a game point started in a menu run ends at the menu', () {
    final start = {'kind': 'debug', 'script': 'EllieInterior'};
    expect(menuRunStart(start, fromMenu: true), {
      'kind': 'debug',
      'script': 'EllieInterior',
      'mainMenu': true,
    });
  });

  test('a run the menu did not begin keeps its start', () {
    final start = {'kind': 'continue'};
    expect(menuRunStart(start, fromMenu: false), same(start));
  });

  test('a route replay keeps the start of its header', () {
    expect(menuRunStart(null, fromMenu: true), isNull);
  });
}
