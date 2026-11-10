import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  // Crafting.lua plays its placement chores (`default` only) on the player:
  // ChorePlayAndWait(slot.chore, 100, "default", player). The clip is named
  // after another rig (skM1_mineCraftGMStandA_…), so the name match alone
  // binds it to the miner; the player's skeleton, which it moves as fully,
  // gets it too.
  SliceGraph walk({required bool player}) => SliceWalk(
    MemSource(
      {
        'a.scene': scene([
          agent(
            'a.scene',
            ps([], {if (player) 'Scene - Player': ('String', 'Jesse')}),
          ),
          agent('Jesse', ps(['skM1_jesse.prop'], {})),
          agent('Miner', ps(['skM1_mineRival.prop'], {})),
        ]),
        'skM1_jesse.prop': character('skM1_jesse.skl', ['j.d3dmesh']),
        'skM1_mineRival.prop': character('skM1_mineRival.skl', ['m.d3dmesh']),
        'craft.chore': chore(
          agents: [
            ('default', [0]),
          ],
          resources: [('skM1_mineCraftPlace.anm', null)],
        ),
      },
      extraNames: [
        'skM1_jesse.skl',
        'skM1_mineRival.skl',
        'j.d3dmesh',
        'm.d3dmesh',
        'skM1_mineCraftPlace.anm',
      ],
    ),
  ).walk('a.scene', extraRoots: ['craft.chore'], animCover: (anm, skl) => 1.0);

  Set<String?> skeletons(SliceGraph g) => {
    for (final b in g.animations)
      if (b.animation == 'skM1_mineCraftPlace.anm') b.skeleton,
  };

  test('a Lua-picked default clip binds to the scene\'s player too', () {
    expect(skeletons(walk(player: true)), {
      'skM1_mineRival.skl',
      'skM1_jesse.skl',
    });
  });

  test('without a player only the name match binds it', () {
    expect(skeletons(walk(player: false)), {'skM1_mineRival.skl'});
  });
}
