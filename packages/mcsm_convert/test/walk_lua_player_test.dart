import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'support/walk_fixtures.dart';

void main() {
  // Crafting.lua plays its placement chores (`default` only) on the player:
  // ChorePlayAndWait(slot.chore, 100, "default", player). The clip is named
  // after another rig (skM1_mineCraftGMStandA_…), so the name match alone
  // binds it to the miner; the player's skeleton, which it moves as fully,
  // gets it too.
  SliceGraph walk({
    required bool player,
    (int, int) Function(String, String)? cover,
  }) =>
      SliceWalk(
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
            'skM1_mineRival.prop': character('skM1_mineRival.skl', [
              'm.d3dmesh',
            ]),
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
      ).walk(
        'a.scene',
        extraRoots: ['craft.chore'],
        animCover: cover ?? (anm, skl) => (2, 2),
      );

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

  // Ep203: the miner's place is a smaller rig (a golem's) that the clip
  // moves as many joints of; the share would favour it over Jesse's.
  test('the player gets it when the clip moves as many of its joints', () {
    (int, int) cover(String anm, String skl) =>
        skl.contains('jesse') ? (37, 53) : (37, 45);
    expect(skeletons(walk(player: true, cover: cover)), {
      'skM1_mineRival.skl',
      'skM1_jesse.skl',
    });
    (int, int) fewer(String anm, String skl) =>
        skl.contains('jesse') ? (12, 53) : (37, 45);
    expect(skeletons(walk(player: true, cover: fewer)), {'skM1_mineRival.skl'});
    // A root joint alone (a one-joint UI rig's) is no reason.
    expect(skeletons(walk(player: true, cover: (anm, skl) => (1, 1))), {
      'skM1_mineRival.skl',
    });
  });

  test('without a player only the name match binds it', () {
    expect(skeletons(walk(player: false)), {'skM1_mineRival.skl'});
  });

  // Ep202: Jack and Vos play some placements in scene chores, which bound
  // those clips to their rigs; Crafting.lua still plays them on Jesse.
  test('a default clip a scene chore binds elsewhere binds to the player '
      'too', () {
    final g =
        SliceWalk(
          MemSource(
            {
              'a.scene': scene([
                agent(
                  'a.scene',
                  ps([], {'Scene - Player': ('String', 'Jesse')}),
                ),
                agent('Jesse', ps(['skM1_jesse.prop'], {})),
                agent('Jack', ps(['skM1_jack.prop'], {})),
              ]),
              'skM1_jesse.prop': character('skM1_jesse.skl', ['j.d3dmesh']),
              'skM1_jack.prop': character('skM1_jack.skl', ['k.d3dmesh']),
              'craft.chore': chore(
                agents: [
                  ('default', [0]),
                ],
                resources: [('skM1_mineCraftPlace.anm', null)],
              ),
              'jackCrafts.chore': chore(
                agents: [
                  ('Jack', [0]),
                ],
                resources: [('skM1_mineCraftPlace.anm', null)],
              ),
            },
            extraNames: [
              'skM1_jesse.skl',
              'skM1_jack.skl',
              'j.d3dmesh',
              'k.d3dmesh',
              'skM1_mineCraftPlace.anm',
            ],
          ),
        ).walk(
          'a.scene',
          extraRoots: ['craft.chore', 'jackCrafts.chore'],
          animCover: (anm, skl) => (2, 2),
        );
    expect(skeletons(g), {'skM1_jack.skl', 'skM1_jesse.skl'});
  });

  test('the rig name counts after a kind word (action, idle)', () {
    final g =
        SliceWalk(
          MemSource(
            {
              'a.scene': scene([
                agent('a.scene', ps([], {})),
                agent('Admin', ps(['skM1_admin.prop'], {})),
                agent('Zombie', ps(['skM1_zombie.prop'], {})),
              ]),
              'skM1_admin.prop': character('skM1_admin.skl', ['a.d3dmesh']),
              'skM1_zombie.prop': character('skM1_zombie.skl', ['z.d3dmesh']),
              'bite.chore': chore(
                agents: [
                  ('default', [0]),
                ],
                resources: [('skM1_action_zombieBites.anm', null)],
              ),
            },
            extraNames: [
              'skM1_admin.skl',
              'skM1_zombie.skl',
              'a.d3dmesh',
              'z.d3dmesh',
              'skM1_action_zombieBites.anm',
            ],
          ),
        ).walk(
          'a.scene',
          extraRoots: ['bite.chore'],
          animCover: (anm, skl) => (2, 2),
        );
    expect(
      {
        for (final b in g.animations)
          if (b.animation == 'skM1_action_zombieBites.anm') b.skeleton,
      },
      {'skM1_zombie.skl'},
    );
  });
}
