// The catalog and the menus' words from the declarations of the base game:
// scope, number and label of each overlay, the seasons' labels and the
// overlays that the menus show without Enable Developer Options.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/episode_pages.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('mcsm_catalog'));
  tearDown(() => root.deleteSync(recursive: true));

  void overlay(String name, String season, String set, {String? scene}) {
    final dir = Directory('${root.path}/$name')..createSync(recursive: true);
    File('${dir.path}/metadata.yml').writeAsStringSync(
      '# $name.\ndependencies: [$season]\nformat: $gameFormat\n',
    );
    File('${dir.path}/manifest.json').writeAsStringSync(
      jsonEncode({
        'season': season,
        'scene': ?scene,
        'profile': {'episodeSet': set, 'jesse': 'male'},
      }),
    );
  }

  test('scope, number and label come from the declarations', () {
    File('${root.path}/s2/metadata.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync('# s2.\nformat: $gameFormat\n');
    overlay('ep203_male', 's2', 'Minecraft203');
    overlay(
      'adv_orderHallTreasureRoom201',
      's2',
      'Minecraft201',
      scene: 'adv_orderHallTreasureRoom201.scene',
    );
    overlay('my_scene', 's2', 'Minecraft202', scene: 'adv_myScene.scene');
    final list = readCatalog(root.path)[2]!;
    final byName = {for (final e in list) e.name: e};
    final ep = byName['ep203_male']!,
        room = byName['adv_orderHallTreasureRoom201']!;
    final mine = byName['my_scene']!;
    expect((ep.isEpisode, ep.number, ep.scope), (true, 3, SliceScope.play));
    expect((room.isEpisode, room.scope), (false, SliceScope.check));
    expect(room.sceneWords, 'Order Hall Treasure Room');
    expect(room.number, 1);
    expect((mine.scope, mine.number, mine.sceneWords), (null, 2, 'My Scene'));
    expect(
      [for (final e in list) e.shownWith(developer: false)],
      [true, false, false],
    );
    expect(list.every((e) => e.shownWith(developer: true)), isTrue);
  });

  test('the seasons and the overlays in words', () {
    expect(seasonTitle(1), 'Season One');
    expect(seasonTitle(2), 'Season Two');
    expect(overlayWords('s2'), 'Season Two');
    expect(overlayWords('ep105'), 'Season One, Episode 5');
    expect(overlayWords('ep105_male'), 'Season One, Episode 5');
    expect(
      overlayWords('ep201_female'),
      'Season Two, Episode 1 with the female Jesse',
    );
    expect(overlayWords('adv_forestTreehouse'), 'adv_forestTreehouse');
    expect(defaultVoice(), 'male');
  });
}
