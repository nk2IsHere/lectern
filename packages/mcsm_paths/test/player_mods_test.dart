import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root, mods, ep;
  void write(String rel, String text) => (File(
    '$root/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  void mod(String id, {String deps = 's1', String more = ''}) => write(
    'mods/$id/metadata.yml',
    'title: Mod $id\napi: 1\ndependencies: [$deps]\n$more',
  );

  setUp(() {
    PlayerMods.shipped = false;
    tmp = Directory.systemTemp.createTempSync('player_mods');
    root = slashed(tmp.path);
    mods = '$root/mods';
    ep = '$root/game/ep101';
    write('game/s1/metadata.yml', '# the season\n');
    write('game/s1/scripts/Menu.luac', 'menu');
    write('game/s1/textures/a.ktx2', 'game');
    write('game/s1/audio/a.wav', 'game');
    write('game/ep101/metadata.yml', 'dependencies: [s1]\n');
    write(
      'game/ep101/manifest.json',
      '{\n "season": "s1",\n "assets": [{"source": "a", "outputs": '
          '["textures/a.ktx2", "audio/a.wav", "scripts/Menu.luac"]}]\n}\n',
    );
    write('game/fix/metadata.yml', 'dependencies: [s1]\norder: 99\n');
    write('game/fix/textures/a.ktx2', 'repository mod');
  });
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  String read(String rel) => sliceGameFile(ep, rel)!.readAsString();

  test('without a root nothing of the mods applies', () {
    mod('pack');
    write('mods/.prepared/pack/textures/a.ktx2', 'pack');
    write('mods/mods.json', '{"mods": [{"id": "pack", "on": true}]}');
    expect(PlayerMods.all(), isEmpty);
    expect(PlayerMods.active(ep), isEmpty);
    expect(PlayerMods.errors(), isEmpty);
    expect(read('textures/a.ktx2'), 'repository mod');
    PlayerMods.setOn('pack', false);
    PlayerMods.setErrors('pack', count: 1, text: 'x', stopped: true);
    expect(File('$mods/errors.json').existsSync(), isFalse);
    expect(File('$mods/mods.json').readAsStringSync(), contains('true'));
  });

  test('a mod that is on goes over all other mods, the first one on top', () {
    mod('one');
    write('mods/.prepared/one/textures/a.ktx2', 'one');
    mod('two');
    write('mods/.prepared/two/textures/a.ktx2', 'two');
    write('mods/.prepared/two/s1/textures/a.ktx2', 'two s1');
    write('mods/two/scripts/Menu.lua', 'two menu');
    PlayerMods.root = mods;
    expect([for (final m in PlayerMods.all()) m.id], ['one', 'two']);
    expect(read('textures/a.ktx2'), 'repository mod');
    PlayerMods.setOn('one', true);
    expect(read('textures/a.ktx2'), 'one');
    PlayerMods.setOn('two', true);
    expect(read('textures/a.ktx2'), 'one');
    PlayerMods.move('two', -1);
    expect(read('textures/a.ktx2'), 'two s1');
    expect([for (final m in PlayerMods.active(ep)) m.id], ['one', 'two']);
    expect(sliceGameFile(ep, 'scripts/Menu.lua'), isNull);
    expect(SliceOverlays.of(ep).mods, [
      '$mods/.prepared/two/s1',
      '$mods/.prepared/two',
      '$mods/.prepared/one',
      '$root/game/fix',
    ]);
    PlayerMods.turnAllOff();
    expect(read('textures/a.ktx2'), 'repository mod');
    PlayerMods.setOn('one', true);
    expect(read('textures/a.ktx2'), 'one');
    PlayerMods.root = null;
    expect(read('textures/a.ktx2'), 'repository mod');
  });

  test('a mod applies to its seasons and replaces textures alone', () {
    mod('other', deps: 's2');
    mod('ep', deps: 'ep101');
    write('mods/ep/audio/a.wav', 'mod');
    write('mods/.prepared/ep/textures/b.ktx2', 'mod');
    write('mods/.prepared/ep/audio/a.wav', 'mod');
    write('mods/ep/manifest.json', '{}');
    PlayerMods.root = mods;
    PlayerMods.setOn('other', true);
    PlayerMods.setOn('ep', true);
    expect([for (final m in PlayerMods.active(ep)) m.id], ['ep']);
    expect(PlayerMods.active('$root/game/s1'), isEmpty);
    expect(read('audio/a.wav'), 'game');
    expect(slicePaths(ep), isNot(contains('metadata.yml')));
    // A slice without metadata.yml takes no mods.
    write('slices/ep101/textures/a.ktx2', 'own');
    expect(PlayerMods.active('$root/slices/ep101'), isEmpty);
  });

  test('a worker reads through the mods of the sender', () async {
    mod('one');
    write('mods/.prepared/one/textures/a.ktx2', 'one');
    PlayerMods.root = mods;
    PlayerMods.setOn('one', true);
    final seed = SliceSeed.of(ep);
    final (text, id) = await Isolate.run(() {
      final s = seed.adopt();
      return (
        sliceGameFile(s, 'textures/a.ktx2')!.readAsString(),
        PlayerMods.active(s).single.id,
      );
    });
    expect((text, id), ('one', 'one'));
    // An isolate that read the stack before the change takes the new one.
    PlayerMods.setOn('one', false);
    expect(read('textures/a.ktx2'), 'repository mod');
    seed.adopt();
    expect(read('textures/a.ktx2'), 'one');
  });

  test('a mod with a mistake is listed with its reason and does not apply', () {
    write('mods/a/metadata.yml', 'title: [\n');
    write('mods/b/metadata.yml', 'title: B\ndependencies: s1\n');
    write('mods/c/metadata.yml', 'title: C\napi: 2\ndependencies: s1\n');
    write('mods/d/metadata.yml', 'api: 1\ndependencies: s1\n');
    write('mods/e/metadata.yml', 'title: E\napi: 1\n');
    write('mods/f/readme.md', '');
    mod('g');
    write('mods/g/options.yml', '- {id: x, label: X, kind: dial}\n');
    write('mods/Bad Name/metadata.yml', 'title: H\n');
    File('$mods/i/metadata.yml')
      ..parent.createSync()
      ..writeAsBytesSync([0xff, 0xfe, 0x00]);
    write('mods/.staging/metadata.yml', '');
    PlayerMods.root = mods;
    for (final m in PlayerMods.all()) {
      PlayerMods.setOn(m.id, true);
    }
    final problems = {for (final m in PlayerMods.all()) m.id: m.problem};
    expect(problems.keys.toSet(), {
      'a', 'b', 'c', 'd', 'e', 'f', 'g', 'i', 'Bad Name', //
    });
    expect(problems['a'], startsWith('Its metadata.yml has a mistake'));
    expect(problems['b'], 'Its metadata.yml has no "api" number.');
    expect(problems['c'], 'It needs a newer version of Lectern.');
    expect(problems['d'], 'Its metadata.yml has no "title".');
    expect(problems['e'], contains('seasons'));
    expect(problems['f'], 'It has no metadata.yml.');
    expect(problems['g'], contains('the option x'));
    expect(problems['i'], isNotNull);
    expect(PlayerMods.active(ep), isEmpty);
    expect(read('textures/a.ktx2'), 'repository mod');
  });

  test('options take their defaults and the values of mods.json', () {
    mod('one');
    write('mods/one/options.yml', '''
- {id: big, label: Big, kind: toggle, default: true}
- {id: place, label: Place, kind: choice, values: [left, right, 3], default: left}
- {id: size, label: Size, kind: slider, min: 0.5, max: 2, step: 0.1, default: 1}
''');
    PlayerMods.root = mods;
    expect(PlayerMods.all().single.options, {
      'big': true,
      'place': 'left',
      'size': 1.0,
    });
    PlayerMods.setOption('one', 'big', false);
    PlayerMods.setOption('one', 'place', '3');
    PlayerMods.setOption('one', 'size', 1.72);
    expect(PlayerMods.all().single.options, {
      'big': false,
      'place': '3',
      'size': 1.7,
    });
    // A value that the mod does not know gives the default.
    PlayerMods.setOption('one', 'place', 'up');
    PlayerMods.setOption('one', 'size', 9);
    expect(PlayerMods.all().single.options['place'], 'left');
    expect(PlayerMods.all().single.options['size'], 2.0);
    // Installing a new version keeps the place and the options.
    mod('two');
    PlayerMods.add('two', on: true);
    PlayerMods.add('one', on: true);
    expect([for (final m in PlayerMods.all()) m.id], ['two', 'one']);
    expect(PlayerMods.all().last.options['big'], false);
    PlayerMods.drop('one');
    expect(PlayerMods.all().last.options['big'], true);
  });

  test('mistakes of options.yml', () {
    void bad(String text, String part) => expect(
      () => readModOptions(text),
      throwsA(
        isA<ModOptionError>().having((e) => e.message, 'text', contains(part)),
      ),
      reason: text,
    );
    expect(readModOptions(''), isEmpty);
    bad('a: b', 'not a list');
    bad('- 1', 'option 1');
    bad('- {label: X}', '"id"');
    bad('- {id: x}', '"label"');
    bad('- {id: x, label: X}', '"kind"');
    bad('- {id: x, label: X, kind: toggle}', '"default"');
    bad('- {id: x, label: X, kind: toggle, default: 1}', '"default"');
    bad('- {id: x, label: X, kind: choice, default: a}', '"values"');
    bad('- {id: x, label: X, kind: slider, default: 1, min: 0}', '"max"');
    bad(
      '- {id: x, label: X, kind: slider, default: 1, min: 1, max: 1}',
      'not above',
    );
    const o = '{id: x, label: X, kind: toggle, default: true}';
    bad('- $o\n- $o', 'same "id"');
  });

  test('errors are kept per mod', () {
    PlayerMods.root = mods;
    PlayerMods.setErrors('a', count: 2, text: 'one', stopped: true);
    PlayerMods.setErrors(
      'b',
      count: 1,
      text: 'two',
      stopped: false,
      version: '1.2',
    );
    expect(PlayerMods.errors()['a']!.stopped, isTrue);
    PlayerMods.clearErrors('a');
    expect(PlayerMods.errors(), {
      'b': (count: 1, text: 'two', stopped: false, version: '1.2'),
    });
    write('mods/errors.json', '{');
    expect(PlayerMods.errors(), isEmpty);
  });

  test('a file of a mod comes from the nearest overlay, in any case', () {
    mod('one');
    write('mods/one/scripts/A.lua', 'all');
    write('mods/one/scripts/B.lua', 'all');
    write('mods/one/S1/scripts/a.lua', 's1');
    write('mods/one/S1/scripts/C.lua', 's1');
    write('mods/one/ep101/scripts/C.lua', 'ep101');
    write('mods/one/s2/scripts/D.lua', 's2');
    write('mods/one/scripts/sub/E.lua', 'all');
    write('secret.lua', 'secret');
    if (!Platform.isWindows) {
      Link('$mods/one/scripts/link.lua').createSync('$root/secret.lua');
    }
    PlayerMods.root = mods;
    final m = PlayerMods.all().single;
    String? at(String rel) => m.file(ep, rel)?.readAsStringSync();
    expect(at('scripts/a.LUA'), 's1');
    expect(at('Scripts/b.lua'), 'all');
    expect(at('scripts/C.lua'), 'ep101');
    expect(at('scripts/D.lua'), isNull);
    expect(at('scripts/sub/e.lua'), 'all');
    expect(at('scripts/sub'), isNull);
    for (final out in [
      '../../secret.lua', 'scripts/../../../secret.lua', '/secret.lua', '', //
      '$root/secret.lua', r'..\..\secret.lua', 'scripts//A.lua', //
      'scripts/link.lua', './init.lua', 'scripts/', //
    ]) {
      expect(m.file(ep, out), isNull, reason: out);
    }
    expect(
      [for (final n in m.list(ep, 'scripts')) n.toLowerCase()],
      ['a.lua', 'b.lua', 'c.lua'],
    );
    expect(m.list(ep, ''), ['metadata.yml']);
    expect(m.list(ep, 'screens'), isEmpty);
    expect(m.list(ep, '..'), isEmpty);
  });

  test('an id without a folder gets no record', () {
    mod('one');
    PlayerMods.root = mods;
    PlayerMods.setOn('gone', true);
    PlayerMods.setOption('gone', 'x', 1);
    expect([for (final m in PlayerMods.all()) m.id], ['one']);
    expect(File('$mods/mods.json').readAsStringSync(), isNot(contains('gone')));
  });

  test('files that do not read give a mod with a problem', () {
    mod('one');
    File('$mods/one/metadata.yml').writeAsBytesSync([0xff, 0xfe, 0x00]);
    mod('two');
    write('mods/two/options.yml', '- [');
    PlayerMods.root = mods;
    PlayerMods.setOn('one', true);
    PlayerMods.setOn('two', true);
    expect(
      [for (final m in PlayerMods.all()) m.problem],
      [isNotNull, isNotNull],
    );
    expect(PlayerMods.active(ep), isEmpty);
  });

  test('the parts of the player and the files of a player script', () {
    mod('one', more: 'player: [camera, saves]\n');
    mod('two', more: 'player: input\n');
    mod('three', more: 'player: [camera, disk]\n');
    write('mods/one/Player.lua', 'own');
    write('mods/one/s1/player.lua', 's1');
    write('mods/.data/one.json', '{}');
    PlayerMods.root = mods;
    final all = {for (final m in PlayerMods.all()) m.id: m};
    expect(all.keys.toSet(), {'one', 'two', 'three'});
    final one = all['one']!;
    expect(one.player, ['camera', 'saves']);
    expect(all['two']!.player, ['input']);
    expect(all['three']!.problem, contains('"disk"'));
    expect(one.ownFile(PlayerMods.playerFile)!.readAsStringSync(), 'own');
    expect(all['two']!.ownFile(PlayerMods.playerFile), isNull);
    expect(one.ownFile('s1'), isNull);
    expect(one.ownFile('../two/metadata.yml'), isNull);
    expect(one.data, '$mods/.data/one.json');
  });

  test('hashOf', () {
    mod('one');
    PlayerMods.root = mods;
    final before = PlayerMods.hashOf(PlayerMods.all().single);
    expect(before, hasLength(16));
    write('mods/one/init.lua', 'x = 1');
    expect(PlayerMods.hashOf(PlayerMods.all().single), before);
    PlayerMods.forget();
    final after = PlayerMods.hashOf(PlayerMods.all().single);
    expect(after, isNot(before));
    write('mods/one/packages/code/.dart_tool/x', '1');
    PlayerMods.forget();
    expect(PlayerMods.hashOf(PlayerMods.all().single), after);
    write('mods/one/init.lua', 'x = 2');
    PlayerMods.forget();
    expect(PlayerMods.hashOf(PlayerMods.all().single), isNot(after));
  });

  test('a mod that comes with Lectern is on, below the others, and has a '
      'switch', () {
    final repo = SliceOverlays.repo;
    addTearDown(() => SliceOverlays.repo = repo);
    SliceOverlays.repo = root;
    PlayerMods.shipped = true;
    mod('mine');
    // The folder of the player's mods is `mods/` here too, thus another one.
    renameFolder('$root/mods', '$root/player');
    PlayerMods.root = '$root/player';
    write('mods/fixes/metadata.yml', 'title: F\napi: 1\ndependencies: [s1]\n');
    write('mods/ui/metadata.yml', 'dependencies: [s1]\n');
    PlayerMods.setOn('mine', true);
    List<(String, bool, bool)> all() => [
      for (final m in PlayerMods.all()) (m.id, m.on, m.shipped),
    ];
    expect(all(), [('mine', true, false), ('fixes', true, true)]);
    expect([for (final m in PlayerMods.active(ep)) m.id], ['fixes', 'mine']);
    PlayerMods.move('mine', 5);
    PlayerMods.turnAllOff();
    expect(all(), [('mine', false, false), ('fixes', true, true)]);
    PlayerMods.setOn('fixes', false);
    expect(all().last, ('fixes', false, true));
    expect(PlayerMods.active(ep), isEmpty);
    expect(PlayerMods.all().last.hasLua(ep), isFalse);
    write('mods/fixes/s1/scripts/Menu.lua', '');
    PlayerMods.forget();
    expect(PlayerMods.all().last.hasLua(ep), isTrue);
    // The mod's folder is part of the release and nothing is written there.
    expect(PlayerMods.all().last.data, '$root/player/.data/fixes.json');
    // It is there before the player adds a first mod, and gone without mods.
    write(
      'mods/extras/metadata.yml',
      'title: E\napi: 1\non: false\ndependencies: [s1]\n',
    );
    PlayerMods.root = '$root/none';
    expect(all(), [('extras', false, true), ('fixes', true, true)]);
    PlayerMods.setOn('fixes', false);
    expect(all(), [('extras', false, true), ('fixes', false, true)]);
    PlayerMods.setOn('extras', true);
    expect(all(), [('extras', true, true), ('fixes', false, true)]);
    PlayerMods.root = null;
    expect(all(), isEmpty);
  });
}
