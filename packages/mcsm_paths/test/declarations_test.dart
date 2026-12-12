import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  final repo = mcsmRepo()!;
  final base = '$repo/${Declarations.baseFolder}';

  group('the base', () {
    late Declarations d;
    setUpAll(() => d = Declarations.read(root: repo));

    test('two seasons, each made from its first episode', () {
      expect([for (final s in d.seasons) s.id], ['s1', 's2']);
      expect(
        [for (final s in d.seasons) s.label],
        ['Season One', 'Season Two'],
      );
      expect(d.season('s1')!.base, 'ep101');
      expect(d.season('s2')!.base, 'ep201');
      expect(d.season('s2')!.follows, 's1');
    });

    test('the episodes and the check slices in their order', () {
      expect(
        [for (final s in d.slices) s.name],
        [
          for (var e = 1; e <= 8; e++) 'ep10$e',
          'adv_forestTreehouse',
          for (var e = 1; e <= 5; e++) 'ep20$e',
          'adv_orderHallTreasureRoom201',
        ],
      );
      expect(d.episodesOf('s1'), hasLength(8));
      expect(d.episodesOf('s2'), hasLength(5));
      expect(d.slice('adv_forestTreehouse')!.scope, SliceScope.check);
      expect(d.slice('ep203')!.scope, SliceScope.play);
    });

    test('the Jesse variant', () {
      final options = d.optionsOf('jesse');
      expect(
        [for (final o in options) o.label],
        ['Male Jesse', 'Female Jesse'],
      );
      expect(d.defaultOf('jesse').option, 'male');
      expect(
        d.optionOverlays(d.slice('ep104')!).single.overlay,
        'ep104_female',
      );
      expect(d.optionOverlays(d.slice('adv_forestTreehouse')!), isEmpty);
      final female = options.last;
      expect(
        (female.optional, female.madeByDefault, female.reuses),
        (true, true, 'male'),
      );
      // The variant's record gives the property of every season's record.
      for (final season in ['s1', 's2']) {
        for (final o in ['male', 'female']) {
          expect(d.effectOf('jesse', o, season)!.property, 'Player Choice');
        }
      }
    });

    test('the start keeps the YAML types of its values', () {
      final records = d.startOf('prologue end');
      expect(
        [for (final r in records) r.agent],
        ['logic_script', 'logic_game', 'logic_saveload'],
      );
      expect(
        [for (final r in records) ...r.values.values],
        [
          'TheEnd', 'TheEnd', true, false, 'env_theEnd.dlog', //
          'cs_orderOfTheStone',
        ],
      );
      expect(d.effectOf('jesse', 'male', 's1')!.startAgent, 'logic_game');
      expect(d.effectOf('jesse', 'male', 's1')!.startValues, {
        'logic_genderSFX': 1,
      });
      expect(d.effectOf('jesse', 'female', 's1')!.startValues, {
        'logic_genderSFX': 0,
      });
    });
  });

  group('the player\'s rows on the settings pages in play', () {
    test('Mouse Sensitivity on Controls and Interface Anti-Aliasing on '
        'Graphics in both seasons', () {
      final d = Declarations.read(root: repo);
      for (final season in ['s1', 's2']) {
        expect(
          [
            for (final r in d.settingsRowsOf(season))
              (r.page, r.option, r.after),
          ],
          [
            ('ui_menuControls', 'mouseSensitivity', null),
            (
              season == 's1' ? 'ui_menuGraphics' : 'ui_menuSettingsGraphics',
              'uiMsaa',
              null,
            ),
          ],
          reason: season,
        );
      }
    });

    test('a mod adds a row after a game\'s row, removes one and needs a '
        'declared season', () {
      final t = Directory.systemTemp.createTempSync('mcsm_rows').path;
      addTearDown(() => Directory(t).deleteSync(recursive: true));
      File('$t/settings_rows.yml').writeAsStringSync('''
- season: s1
  page: ui_menuControls
  option: mouseSensitivity
  removed: true
- season: s2
  page: ui_menuSettingsAudioDisplay
  option: mouseSensitivity
  after: master
''');
      final d = Declarations.fromFolders([base, t]);
      expect([for (final r in d.settingsRowsOf('s1')) r.option], ['uiMsaa']);
      expect(
        [for (final r in d.settingsRowsOf('s2')) (r.page, r.after)],
        [
          ('ui_menuControls', null),
          ('ui_menuSettingsGraphics', null),
          ('ui_menuSettingsAudioDisplay', 'master'),
        ],
      );
      File(
        '$t/settings_rows.yml',
      ).writeAsStringSync('- {season: s9, page: p, option: o}\n');
      expect(
        () => Declarations.fromFolders([base, t]),
        throwsA(
          isA<DeclarationError>().having(
            (e) => e.problems.join(),
            'problems',
            contains('of the season s9, which no file declares'),
          ),
        ),
      );
    });
  });

  group('name patterns', () {
    test('expand from the left, nested, padded and by letter', () {
      expect(expandNamePattern('a{x,y}{1..2}'), ['ax1', 'ax2', 'ay1', 'ay2']);
      expect(expandNamePattern('e{1..2}{,_j{1..2}}'), [
        'e1', 'e1_j1', 'e1_j2', 'e2', 'e2_j1', 'e2_j2', //
      ]);
      expect(expandNamePattern('s{08..10}'), ['s08', 's09', 's10']);
      expect(expandNamePattern('{A..C}'), ['A', 'B', 'C']);
    });

    test('values, and none where the value is not given', () {
      expect(expandNamePattern('J{number}', values: {'number': '3'}), ['J3']);
      expect(expandNamePattern('J{number}'), isEmpty);
      expect(() => expandNamePattern('a{b'), throwsFormatException);
    });
  });

  group('the merge', () {
    late String t;
    setUp(() {
      t = slashed(Directory.systemTemp.createTempSync('mcsm_decl').path);
    });
    tearDown(() => Directory(t).deleteSync(recursive: true));

    String mod(String name, Map<String, String> files) {
      for (final MapEntry(:key, :value) in files.entries) {
        File('$t/$name/$key')
          ..createSync(recursive: true)
          ..writeAsStringSync(value);
      }
      return '$t/$name';
    }

    List<String> problems(List<String> dirs) {
      try {
        Declarations.fromFolders(dirs);
        return const [];
      } on DeclarationError catch (e) {
        return e.problems;
      }
    }

    test('a field set, a slice removed, a slice and an option added', () {
      final m = mod('m', {
        'slices.yml': '''
- name: ep108
  removed: true
- name: adv_forestTreehouse
  scope: play
- name: tour
  season: s1
  scope: play
  scene: adv_forestTreehouse
  variants: [jesse, voice]
''',
        'variants.yml': '''
- variant: voice
  option: en
  label: English voices
  default: true
  overlay: '{slice}_en'
- variant: voice
  option: es
  label: Spanish voices
  optional: true
  overlay: '{slice}_es'
- variant: voice
  option: es
  season: s1
  sets: ['Spanish{number}']
''',
      });
      final d = Declarations.fromFolders([base, m]);
      expect(d.slice('ep108'), isNull);
      expect(d.episodesOf('s1'), hasLength(7));
      final tree = d.slice('adv_forestTreehouse')!;
      expect((tree.scope, tree.label), (SliceScope.play, 'Forest Treehouse'));
      expect(d.slices.last.name, 'tour');
      expect(
        [for (final o in d.optionOverlays(d.slices.last)) o.overlay],
        ['tour_female', 'tour_es'],
      );
      expect(d.playableOf(d.slices.last), 'tour_male');
      expect(d.layersOfBase('tour'), ['tour_male', 'tour_female', 'tour_es']);
      expect(d.overlayOf('tour_male')?.option, isNull);
      expect(d.overlayOf('tour'), isNull);
      expect(d.playableOf(tree), 'adv_forestTreehouse');
      expect(d.layersOfBase('adv_forestTreehouse'), isEmpty);
    });

    test('a slice that replaces the base of a season takes its place', () {
      final m = mod('m', {
        'slices.yml': '''
- name: ep101_remade
  replaces: ep101
  season: s1
  scope: play
  episode: Minecraft101
  with_scenes: [extra]
''',
      });
      final d = Declarations.fromFolders([base, m]);
      expect(d.slices.first.name, 'ep101_remade');
      expect(d.slices.first.variants, isEmpty);
      expect(d.slice('ep101'), isNull);
      expect(d.season('s1')!.base, 'ep101_remade');
    });

    test('a third season on S1\'s engine', () {
      final m = mod('m', {
        'seasons.yml': '''
- id: s3
  label: Season Three
  title: A Story
  exe: Story.exe
  archive_prefix: ST_
  key: '00'
  engine: GameApp.exe
  base: ep301
  menu_text_script: Menu.lua
''',
        'slices.yml': '''
- name: ep301
  season: s3
  scope: play
  episode: Story301
''',
      });
      final d = Declarations.fromFolders([base, m]);
      expect([for (final s in d.seasons) s.id], ['s1', 's2', 's3']);
      expect(d.episodesOf('s3').single.name, 'ep301');
    });

    test('unknown files, fields and forms are refused', () {
      final m = mod('m', {
        'slice.yml': '[]',
        'slices.yml': '''
- name: x
  season: s1
  scope: play
  episode: Minecraft101
  args: [--views]
- name: y
  season: s1
  scope: play
  with_scenes: logic
''',
      });
      final p = problems([base, m]);
      expect(p, hasLength(3));
      expect(p[0], contains('slice.yml: no declarations of this name'));
      expect(p[1], contains('the field args'));
      expect(p[2], contains('with_scenes is not a list of texts'));
    });

    test('a mod sets one value of a start by its name', () {
      final m = mod('m', {
        'starts.yml': '''
- start: prologue end
  agent: logic_saveload
  values: {Auto Save: true}
- start: prologue end
  agent: logic_script
  removed: true
''',
      });
      final records = Declarations.fromFolders([
        base,
        m,
      ]).startOf('prologue end');
      expect(
        [for (final r in records) r.agent],
        ['logic_game', 'logic_saveload'],
      );
      expect(records.last.values, {
        'Auto Save': true,
        'Checkpoint Dialog File': 'env_theEnd.dlog',
        'Checkpoint Dialog Node': 'cs_orderOfTheStone',
      });
    });

    test("variants.yml's records are of a variant, an option or an option "
        'in a season', () {
      final m = mod('m', {
        'variants.yml': """
- variant: jesse
  label: Jesse
- variant: jesse
  option: male
  season: s1
  property: Look
- variant: jesse
  season: s1
- variant: voice
  option: en
  label: English
  default: true
  overlay: '{slice}_en'
  sets: [x]
""",
      });
      final p = problems([base, m]).join('\n');
      expect(p, contains("variant jesse has label, which an option's record"));
      expect(p, contains("has property, which a variant's record gives"));
      expect(p, contains('has a season and no option'));
      expect(p, contains("has sets, which an option's record with a season"));
    });

    test('broken references are refused after the merge', () {
      final m = mod('m', {
        'seasons.yml': '- id: s2\n  base: ep101\n',
        'slices.yml': '''
- name: a
  season: s9
  scope: show
- name: ep101_female
  season: s1
  scope: check
  scene: x
- name: nothing
  removed: true
''',
        'variants.yml':
            '- variant: jesse\n  option: male\n  default: false\n'
            '- variant: jesse\n  option: other\n  label: Other\n',
      });
      final p = problems([base, m]).join('\n');
      expect(p, contains('removes name nothing'));
      expect(p, contains('the season s9'));
      expect(p, contains('the scope show'));
      expect(p, contains('neither an episode nor a scene'));
      expect(p, contains('ep101_female of slice ep101_female is also'));
      expect(p, contains('the base ep101, which is not a slice of the season'));
      expect(p, contains('the variant jesse has 0 default options'));
      expect(p, contains('option other of jesse has no overlay'));
    });

    test('the game folder\'s mods: by order, then name, the last winning', () {
      final game = '$t/game';
      mod('game/s1', {'metadata.yml': 'format: 4\n'});
      mod('game/a', {
        'metadata.yml': 'dependencies: [s1]\n',
        'slices.yml': '- name: ep102\n  label: From a\n',
      });
      mod('game/b', {
        'metadata.yml': 'dependencies: [s1]\n',
        'slices.yml': '- name: ep102\n  label: From b\n',
      });
      mod('game/off', {
        'metadata.yml': 'enabled: false\n',
        'slices.yml': '- name: ep102\n  label: Off\n',
      });
      mod('elsewhere', {
        'metadata.yml': 'order: -1\n',
        'slices.yml': '- name: ep102\n  label: From the pointer\n',
      });
      File('$game/p.yml').writeAsStringSync('path: $t/elsewhere\n');
      expect(
        [for (final (n, _) in SliceOverlays.modsOf(game)) n],
        ['a', 'b', 'p'],
      );
      final d = Declarations.read(root: repo, game: game);
      expect(d.slice('ep102')!.label, 'From a');
    });
  });

  test("a mod's declaration files are not files of the game", () {
    final t = slashed(Directory.systemTemp.createTempSync('mcsm_decl').path);
    addTearDown(() => Directory(t).deleteSync(recursive: true));
    void write(String rel, String text) => File('$t/game/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    write('s1/metadata.yml', 'format: 5\n');
    write('ep1/metadata.yml', 'dependencies: [s1]\nformat: 5\n');
    write('ep1/manifest.json', '{}');
    write('m/metadata.yml', 'dependencies: [s1]\n');
    write('m/slices.yml', '[]\n');
    write('m/x.txt', 'ours');
    final ep = '$t/game/ep1';
    expect(sliceGameFile(ep, 'x.txt')?.readAsString(), 'ours');
    expect(sliceGameFile(ep, 'slices.yml'), isNull);
    SliceOverlays.forget(ep);
  });
}
