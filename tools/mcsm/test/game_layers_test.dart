import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_layers.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:test/test.dart';

/// A packed game folder of a season and an episode with two options, split
/// into a base and two layers.
void main() {
  late Directory tmp;
  late String game;
  const step = (at: null, step: 'split for a test');

  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  void episode(String name, Map<String, String> files) {
    write('$name/metadata.yml', '# $name.\ndependencies: [s1]\nformat: 5\n');
    write(
      '$name/manifest.json',
      '{\n "slice": "$name",\n "season": "s1",\n "assets": [{"source": "a", '
          '"outputs": ["textures/season.png"]}]\n}\n',
    );
    write('$name/assets.json', '[{"source": "a", "outputs": ["x"]}]');
    for (final MapEntry(:key, :value) in files.entries) {
      write('$name/$key', value);
    }
    packOverlay('$game/$name');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_layers');
    game = slashed('${tmp.path}/game');
    write('s1/metadata.yml', '# s1.\nformat: 5\n');
    write('s1/textures/season.png', 'season');
    write('s1/textures/unread.png', 'season, not in the asset list');
    packOverlay('$game/s1');
    episode('ep101', {
      'textures/shared.png': 'both',
      'textures/differs.png': 'male',
      'textures/male.png': 'male only',
      'cooked/scene/cooked.json': 'the same record',
    });
    episode('ep101_female', {
      'textures/shared.png': 'both',
      'textures/differs.png': 'female',
      'textures/female.png': 'female only',
      'textures/unread.png': 'female own',
      'cooked/scene/cooked.json': 'the same record',
    });
    SliceOverlays.forgetAll();
  });
  tearDown(() {
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  test('each option reads the same files after the split', () {
    final male = viewSums('$game/ep101');
    final female = viewSums('$game/ep101_female');
    final plan = splitLayers(game, 'ep101', [
      (option: 'male', from: 'ep101', layer: 'ep101_male'),
      (option: 'female', from: 'ep101_female', layer: 'ep101_female'),
    ], step: step);
    expect(plan.base.keys.toSet(), {
      'textures/shared.png',
      'cooked/scene/cooked.json',
    });
    expect(plan.layers['male']!.keys.toSet(), {
      'manifest.json',
      'assets.json',
      'textures/differs.png',
      'textures/male.png',
    });
    expect(plan.layers['female']!.keys.toSet(), {
      'manifest.json',
      'assets.json',
      'textures/differs.png',
      'textures/female.png',
      'textures/unread.png',
    });
    expect(viewDifferences(male, viewSums('$game/ep101_male')), isEmpty);
    expect(viewDifferences(female, viewSums('$game/ep101_female')), isEmpty);
    final base = overlayMetadata('$game/ep101')!;
    expect(optionsOf(base), ['male', 'female']);
    expect(SliceOverlays.dependenciesOf(base), ['s1']);
    expect(SliceOverlays.playable('$game/ep101'), isFalse);
    for (final l in ['ep101_male', 'ep101_female']) {
      final meta = overlayMetadata('$game/$l')!;
      expect(SliceOverlays.dependenciesOf(meta), ['ep101']);
      expect((meta['base'] as Map).keys.toSet(), {'ep101', 's1'});
      expect(provenanceOf(meta).last.step, 'split for a test');
      expect(File('$game/$l/cooked/base.json').existsSync(), isTrue);
    }
    expect(contentsOf(overlayMetadata('$game/ep101')), isNotNull);
    expect(
      madeOverBeneath(game, 'ep101', overlayMetadata('$game/ep101')),
      isTrue,
    );
  });

  test('one option alone leaves the base all but its boot', () {
    final male = viewSums('$game/ep101');
    final plan = splitLayers(game, 'ep101', [
      (option: 'male', from: 'ep101', layer: 'ep101_male'),
    ], step: step);
    expect(plan.layers['male']!.keys.toSet(), {'manifest.json', 'assets.json'});
    expect(viewDifferences(male, viewSums('$game/ep101_male')), isEmpty);
    expect(optionsOf(overlayMetadata('$game/ep101')!), ['male']);
  });

  test('a fold gives each layer its whole view on the season, and a split '
      'of the folded layers makes the base beside them', () {
    final male = viewSums('$game/ep101');
    final female = viewSums('$game/ep101_female');
    splitLayers(game, 'ep101', [
      (option: 'male', from: 'ep101', layer: 'ep101_male'),
      (option: 'female', from: 'ep101_female', layer: 'ep101_female'),
    ], step: step);
    const folded = (at: null, step: 'folded for a test');
    expect(foldLayers(game, 'ep101', step: folded), [
      'ep101_female',
      'ep101_male',
    ]);
    expect(Directory('$game/ep101').existsSync(), isFalse);
    for (final (l, view) in [('ep101_male', male), ('ep101_female', female)]) {
      final meta = overlayMetadata('$game/$l')!;
      expect(SliceOverlays.dependenciesOf(meta), ['s1']);
      expect((meta['base'] as Map).keys.toSet(), {'s1'});
      expect(provenanceOf(meta).last.step, 'folded for a test');
      expect(viewDifferences(view, viewSums('$game/$l')), isEmpty);
    }
    final plan = splitLayers(game, 'ep101', [
      (option: 'male', from: 'ep101_male', layer: 'ep101_male'),
      (option: 'female', from: 'ep101_female', layer: 'ep101_female'),
    ], step: step);
    expect(plan.base.keys.toSet(), {
      'textures/shared.png',
      'cooked/scene/cooked.json',
    });
    expect(optionsOf(overlayMetadata('$game/ep101')!), ['male', 'female']);
    expect(SliceOverlays.playable('$game/ep101'), isFalse);
    expect(viewDifferences(male, viewSums('$game/ep101_male')), isEmpty);
    expect(viewDifferences(female, viewSums('$game/ep101_female')), isEmpty);
    expect(Directory('$game/.ep101.split').existsSync(), isFalse);
  });

  test("the base takes a shared record's newest copy and a shared input's "
      'oldest', () {
    final old = DateTime(2026), late = DateTime(2026, 6);
    for (final (name, time) in [('ep102', old), ('ep102_female', late)]) {
      for (final rel in ['json/a.json', 'cooked/agents.json']) {
        (File('$game/$name/$rel')..parent.createSync(recursive: true))
          ..writeAsStringSync('the same')
          ..setLastModifiedSync(time);
      }
      write('$name/metadata.yml', '# $name.\ndependencies: [s1]\nformat: 5\n');
      packOverlay('$game/$name');
    }
    final plan = planSplit(game, [
      (option: 'male', from: 'ep102', layer: 'ep102_male'),
      (option: 'female', from: 'ep102_female', layer: 'ep102_female'),
    ]);
    DateTime at(String o, String rel) => overlayGameFile(o, rel)!.modified;
    expect(
      plan.base['json/a.json']!.modified,
      at('$game/ep102', 'json/a.json'),
    );
    expect(
      plan.base['cooked/agents.json']!.modified,
      at('$game/ep102_female', 'cooked/agents.json'),
    );
    expect(
      at('$game/ep102', 'json/a.json'),
      isNot(at('$game/ep102_female', 'json/a.json')),
    );
    // The base copies the female Jesse's record before her overlay is
    // written again as her layer.
    final want = at('$game/ep102_female', 'cooked/agents.json');
    splitLayers(game, 'ep102', [
      (option: 'male', from: 'ep102', layer: 'ep102_male'),
      (option: 'female', from: 'ep102_female', layer: 'ep102_female'),
    ], step: step);
    expect(at('$game/ep102', 'cooked/agents.json'), want);
    expect(overlayGameFile('$game/ep102_female', 'cooked/agents.json'), isNull);
  });

  test('a view that changed is told path by path', () {
    expect(
      viewDifferences(
        {'a': (crc: 1, size: 2), 'b': (crc: 1, size: 1)},
        {'a': (crc: 3, size: 2), 'c': (crc: 1, size: 1)},
      ),
      ['a: 2:1 became 2:3', 'b: gone', 'c: added'],
    );
  });
}
