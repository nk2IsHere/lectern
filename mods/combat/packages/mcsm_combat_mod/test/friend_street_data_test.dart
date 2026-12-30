@Tags(['slicedata'])
library;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'street.dart';

/// Jack in the street of Ep202.
void main() {
  setUpAll(() {
    registerStreet();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = null);
  setUp(errors.clear);

  test('a friend without a ring fights along from the beginning', () {
    final g = inFight(), f = fightOf(g)!, p = f.friends.all.single;
    final sword = g.scenes.findAgent(p.values.holds.single)!;
    expect((p.state, p.agent!.name), (FriendState.fights, 'Jack'));
    expect(isShown(g, g.handle(sword)), isTrue);
    var blows = 0;
    for (var i = 0; i < 60 * 60 && fightOf(g) != null; i++) {
      final busy = p.isBusy;
      play(g);
      if (!busy && p.isBusy) blows++;
      if (f.hearts < 4) {
        g.propsOf(f.player.live).set(symbolOfLua('Health - Current'), 10.0);
      }
    }
    expect(blows, greaterThan(5));
    expect(f.stage.dead, greaterThan(4));
    expect(f.friends.kills, lessThanOrEqualTo(0.2 * (f.stage.dead + 1)));
    // The game has him and his sword back.
    expect(fightOf(g), isNull);
    expect(isShown(g, g.handle(sword)), isFalse);
    expect(errors, isEmpty);
  }, skip: noStreet);
}
