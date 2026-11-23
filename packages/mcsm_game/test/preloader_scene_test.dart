import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart' show Preloader;
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:test/test.dart';

// A scene preloaded a frame before its add (ScenePreload): its preload
// package's chores name agents no live agent has yet (an episode's 3D agent
// is nothing by name until its scene is added), so their clips are its own
// agents' skeletons'. A scene read ahead minutes before its open leaves
// them to its open.
void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'scenes': [
        {'name': 'adv_y.scene', 'kind': '3d'},
      ],
      'agents': [
        {'name': 'adv_y.scene', 'kind': 'scene', 'scene': 'adv_y.scene'},
        {
          'name': 'Jesse',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'scene': 'adv_y.scene',
        },
      ],
    });
    fx.clip('walk');
    fx.chore(
      'enter.chore',
      chore(
        'enter.chore',
        1,
        [resource(file: 'walk.anm', typeCrc: TypeCrc.animation)],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    fx.json('json/preloadpackagerts/adv_y.scene.preloadpackagerts.json', {
      'root': {
        'mResources': [
          {
            'mResourceName': {'name': 'enter.chore'},
          },
        ],
      },
    });
  });
  tearDown(() => fx.close());

  Future<List<String>> prefetched(void Function(Preloader p) ask) async {
    final s = SliceIndex(fx.path)
      ..jobs = JobPool(workers: 2)
      // No scene is open: no live agent answers a name.
      ..liveAgent = (_) => null;
    final p = Preloader(s, () => const []);
    final done = <String>[];
    s.onPrefetched = (kind, name, c, priority) {
      done.add('$kind $name');
      if (c != null) p.chore(c, priority: priority);
    };
    ask(p);
    for (var i = 0; i < 50 && !done.any((d) => d.startsWith('clip')); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await s.jobs!.idle();
    }
    s.jobs!.close();
    return done;
  }

  test(
    'an added scene\'s package chores prefetch its agents\' clips',
    () async {
      final done = await prefetched(
        (p) => p.scenePackage('adv_y.scene', added: true),
      );
      expect(done, contains('chore enter.chore'));
      expect(
        done,
        contains('clip ${SliceIndex.clipKey('skM1_jesse', 'walk.anm')}'),
      );
    },
  );

  test('read ahead long before its open, no clip', () async {
    final done = await prefetched((p) => p.scenePackage('adv_y.scene'));
    expect(done, contains('chore enter.chore'));
    expect(done.where((d) => d.startsWith('clip')), isEmpty);
  });

  test(
    'without the scene, the same chore finds no agent and no clip',
    () async {
      final done = await prefetched((p) => p.choreFile('enter.chore'));
      expect(done, contains('chore enter.chore'));
      expect(done.where((d) => d.startsWith('clip')), isEmpty);
      expect(
        File('${fx.path}/animations/skM1_jesse/walk.glb').existsSync(),
        isTrue,
      );
    },
  );
}
