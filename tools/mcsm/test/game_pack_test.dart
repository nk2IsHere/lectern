import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_pack.dart';
import 'package:test/test.dart';

/// A season and an episode with a schedule of two scenes, written into
/// [game].
void _game(String game) {
  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  write('s2/metadata.yml', '# the season\n');
  for (final f in ['a.glb', 'b.glb', 'c.glb', 'z.glb']) {
    write('s2/meshes/$f', f);
  }
  write('ep/metadata.yml', '# an episode\ndependencies: [s2]\n');
  write('ep/manifest.json', '{"slice": "ep"}');
  write('ep/assets.json', '');
  write('ep/zzz.json', 'last');
  write('ep/shaders/programs/x.frag', 'x');
  write('ep/cooked/agents.json', '{}');
  write('ep/cooked/Second/cooked.json', '{}');
  write('ep/cooked/First/cooked.json', '{}');
  write(
    'ep/cooked/schedule.json',
    jsonEncode({
      'version': 1,
      'files': ['meshes/c.glb', 'meshes/a.glb', 'meshes/b.glb'],
      'scenes': {
        'first.scene': [1, 0],
        'second.scene': [2],
      },
    }),
  );
}

void main() {
  test('pack orders an episode and its season by first need', () {
    final game = Directory.systemTemp.createTempSync('game_pack').path;
    addTearDown(() => Directory(game).deleteSync(recursive: true));
    _game(game);
    final order = needOrder(game, 'ep');
    expect(order.take(3), [
      'manifest.json',
      'assets.json',
      'cooked/schedule.json',
    ]);
    expect(order.skip(3).take(2).toSet(), {
      'cooked/agents.json',
      'cooked/schedule.json',
    });
    expect(order.skip(5), [
      'cooked/First/cooked.json',
      'meshes/a.glb',
      'meshes/c.glb',
      'cooked/Second/cooked.json',
      'meshes/b.glb',
      'shaders/programs/x.frag',
    ]);
    expect(needOrder(game, 's2'), [
      'meshes/a.glb',
      'meshes/c.glb',
      'meshes/b.glb',
    ]);
    packOverlay('$game/s2', order: needOrder(game, 's2'), check: true);
    packOverlay('$game/ep', order: needOrder(game, 'ep'), check: true);
    expect(PackedLayer.at('$game/s2')!.archive!.names(), [
      'meshes/a.glb',
      'meshes/c.glb',
      'meshes/b.glb',
      'meshes/z.glb',
    ]);
    expect(PackedLayer.at('$game/ep')!.archive!.names().last, 'zzz.json');
    expect(PackedLayer.at('$game/ep')!.cooked!.names(), [
      'cooked/schedule.json',
      'cooked/agents.json',
      'cooked/First/cooked.json',
      'cooked/Second/cooked.json',
    ]);
    // A packed episode gives the same order from its archive.
    expect(needOrder(game, 'ep').skip(5).first, 'cooked/First/cooked.json');
  });

  test('mark adds a step and keeps the rest of metadata.yml', () {
    final dir = Directory.systemTemp.createTempSync('game_mark').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    File('$dir/metadata.yml').writeAsStringSync(
      metadataText(
        'ep: an episode.',
        dependencies: ['s2'],
        provenance: [(at: 'aaaa', step: 'made')],
      ),
    );
    markOverlay(dir, (at: 'bbbb', step: 'packed'));
    final meta = overlayMetadata(dir);
    expect(provenanceOf(meta), [
      (at: 'aaaa', step: 'made'),
      (at: 'bbbb', step: 'packed'),
    ]);
    expect(SliceOverlays.dependenciesOf(meta), ['s2']);
    File('$dir/metadata.yml').writeAsStringSync('# a mod\n');
    markOverlay(dir, (at: null, step: 'first'));
    expect(provenanceOf(overlayMetadata(dir)), [(at: null, step: 'first')]);
  });
}
