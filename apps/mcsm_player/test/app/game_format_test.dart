import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';

/// The main menu over synthetic game folders whose overlays record each
/// format state: current, older, a migration left unfinished and newer.
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('mcsm_format'));
  tearDown(() => root.deleteSync(recursive: true));

  void meta(String name, String keys) {
    Directory('${root.path}/$name').createSync(recursive: true);
    File(
      '${root.path}/$name/metadata.yml',
    ).writeAsStringSync('# $name.\n$keys');
  }

  void episode(String name, int number, String keys) {
    meta(name, 'dependencies: [s2]\n$keys');
    File('${root.path}/$name/manifest.json').writeAsStringSync(
      jsonEncode({
        'season': 's2',
        'scene': 'adv_scene$number.scene',
        'profile': {'episodeSet': 'Minecraft20$number', 'jesse': 'male'},
      }),
    );
  }

  /// Ep201 current, Ep202 older, Ep203 with a migration left unfinished,
  /// Ep204 newer and not readable, Ep205 newer and still readable.
  void folder() {
    meta('s2', 'format: $gameFormat\n');
    episode('ep201', 1, 'format: $gameFormat\n');
    episode('ep202', 2, 'format: ${gameFormat - 1}\n');
    episode('ep203', 3, 'format: $gameFormat\nmigrating: ${gameFormat + 1}\n');
    episode('ep204', 4, 'format: ${gameFormat + 2}\n');
    episode('ep205', 5, 'format: ${gameFormat + 2}\ncompatible: $gameFormat\n');
  }

  Map<String, OverlayProblem?> problems(Map<int, List<CatalogEntry>> c) => {
    for (final e in c[2]!) e.name: e.problem,
  };

  for (final packed in [false, true]) {
    test('the catalog reads each overlay\'s format state, '
        '${packed ? 'packed' : 'as files'}', () {
      folder();
      if (packed) {
        for (final d in root.listSync().whereType<Directory>()) {
          packOverlay(d.path);
        }
        expect(File('${root.path}/ep201/manifest.json').existsSync(), isFalse);
      }
      expect(problems(readCatalog(root.path)), {
        'ep201': null,
        'ep202': (fit: OverlayFit.older, overlay: 'ep202'),
        'ep203': (fit: OverlayFit.migrating, overlay: 'ep203'),
        'ep204': (fit: OverlayFit.newer, overlay: 'ep204'),
        'ep205': null,
      });
    });
  }

  test('an episode takes its season\'s state', () {
    folder();
    meta('s2', 'format: $gameFormat\nmigrating: ${gameFormat + 1}\n');
    final p = problems(readCatalog(root.path));
    expect(p['ep201'], (fit: OverlayFit.migrating, overlay: 's2'));
    // The episode's own state comes first.
    expect(p['ep202'], (fit: OverlayFit.older, overlay: 'ep202'));
  });

  test('an overlay without metadata.yml is a slice of its own', () {
    episode('ep201', 1, '');
    File('${root.path}/ep201/metadata.yml').deleteSync();
    expect(problems(readCatalog(root.path)), {'ep201': null});
  });

  test('the other Jesse\'s overlay carries its own state', () {
    folder();
    episode('ep201_female', 1, 'format: $gameFormat\nmigrating: 9\n');
    final json = jsonDecode(
      File('${root.path}/ep201_female/manifest.json').readAsStringSync(),
    );
    (json['profile'] as Map)['jesse'] = 'female';
    File(
      '${root.path}/ep201_female/manifest.json',
    ).writeAsStringSync(jsonEncode(json));
    final ep201 = readCatalog(root.path)[2]!.first;
    expect(ep201.problem, isNull);
    expect(ep201.withJesse('female').problem?.fit, OverlayFit.migrating);
  });
}
