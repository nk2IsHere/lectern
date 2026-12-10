import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart' show Preloader;
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:test/test.dart';

// A scene's ScenePreload reads its agents' base layers. A base layer chore
// that names its agent (`skM1_idle_axel.chore` names `Axel`) binds that
// agent's skeleton's clips, also when the live agent of that name is
// another scene's on another skeleton: Ep201's treasure room's Axel on
// skM1_axel201 behind the recap's Axel on skM1_axel100.
void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'scenes': [
        {'name': 'adv_x.scene', 'kind': '3d'},
        {'name': 'adv_y.scene', 'kind': '3d'},
      ],
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'scene': 'adv_x.scene'},
        {'name': 'adv_y.scene', 'kind': 'scene', 'scene': 'adv_y.scene'},
        {
          'name': 'Axel',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'scene': 'adv_x.scene',
        },
        {
          'name': 'Axel',
          'kind': 'character',
          'skeleton': 'skM1_other.skl',
          'scene': 'adv_y.scene',
          'keys': {
            'Walk Animation - Idle': {
              'mhChore': {'file': 'idle.chore'},
            },
          },
        },
      ],
    });
    fx.clip('idle');
    File('${fx.path}/animations/skM1_other/idle.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        File('${fx.path}/animations/skM1_jesse/idle.glb').readAsBytesSync(),
      );
    fx.chore(
      'idle.chore',
      chore(
        'idle.chore',
        1,
        [resource(file: 'idle.anm', typeCrc: TypeCrc.animation)],
        [
          ('Axel', [0]),
        ],
      ),
    );
  });
  tearDown(() => fx.close());

  test('a base layer chore naming its agent prefetches that agent\'s '
      'skeleton\'s clips', () async {
    final s = SliceIndex(fx.path)..jobs = JobPool(workers: 2);
    // The live Axel is the shown scene's.
    final live = s.agent('Axel', scene: 'adv_x.scene');
    s.liveAgent = (k) => k == s.agentKey('axel') ? live : null;
    final p = Preloader(s, () => const []);
    final done = <String>[];
    s.onPrefetched = (kind, name, c, priority) {
      done.add('$kind $name');
      if (c != null) p.chore(c, priority: priority);
    };
    final mine = 'clip ${SliceIndex.clipKey('skM1_jesse', 'idle.anm')}';
    final theirs = 'clip ${SliceIndex.clipKey('skM1_other', 'idle.anm')}';
    Future<void> settle(bool Function() until) async {
      for (var i = 0; i < 100 && !until(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await s.jobs!.idle();
      }
    }

    // The shown scene's Axel played it first: its chain went to his clips.
    p.choreFile('idle.chore');
    await settle(() => done.contains(mine));
    // The scene behind it reads its own Axel's base layers.
    p.scene('adv_y.scene');
    await settle(() => done.contains(theirs));
    s.jobs!.close();
    expect(done, contains(mine));
    expect(done, contains(theirs));
  });
}
