import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:test/test.dart';

import 'zip_writer.dart';

const _meta = 'title: Hello\nversion: 2.0\napi: 1\ndependencies: [s1]\n';

List<int> _png(int width, int height) {
  final b = ByteData(33);
  for (final (i, v) in const [
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, //
    0x49, 0x48, 0x44, 0x52,
  ].indexed) {
    b.setUint8(i, v);
  }
  b
    ..setUint32(16, width)
    ..setUint32(20, height);
  return b.buffer.asUint8List();
}

String? _screens(String path, String text) =>
    text.contains('broken') ? 'Line 1: a bracket is missing.' : null;

void main() {
  late Directory tmp;
  late String root, mods, zip;
  late ModInstaller installer;
  void write(String rel, String text) => (File(
    '$root/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  /// Every file and folder under the mods folder with its text.
  Map<String, String> state() => {
    for (final e in listSlashed(Directory(mods), recursive: true))
      e.path.substring(mods.length): e is File
          ? String.fromCharCodes(e.readAsBytesSync())
          : '',
  };

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mod_installer');
    root = slashed(tmp.resolveSymbolicLinksSync());
    mods = '$root/mods';
    zip = '$root/hello.zip';
    write('game/s1/metadata.yml', '');
    write('game/s1/scripts/Menu.luac', '');
    write('game/s1/textures/wood.ktx2', '');
    write('game/ep101/metadata.yml', 'dependencies: [s1]\n');
    write('game/ep101/textures/lamp.ktx2', '');
    write('mods/old/metadata.yml', _meta);
    write('mods/mods.json', '{"mods": [{"id": "old", "on": true}]}');
    PlayerMods.shipped = false;
    PlayerMods.root = mods;
    installer = ModInstaller(
      root: mods,
      game: '$root/game',
      reserved: const {'ui', 's1'},
      screens: _screens,
    );
  });
  tearDown(() {
    PlayerMods.root = null;
    tmp.deleteSync(recursive: true);
  });

  void refused(String source, Pattern reason) {
    final before = state();
    expect(
      () => installer.stage(source),
      throwsA(
        isA<ModRefused>().having((e) => e.reason, 'reason', contains(reason)),
      ),
    );
    expect(state(), before);
  }

  void refusedZip(List<TestEntry> entries, Pattern reason) {
    writeZip(zip, entries);
    refused(zip, reason);
    expect(File('$root/evil.lua').existsSync(), isFalse);
  }

  List<TestEntry> with_(TestEntry e) => [entry('metadata.yml', _meta), e];

  test('a compiled mod installs without its source and without trust', () {
    ModTrust.path = '$root/trusted.json';
    addTearDown(() => ModTrust.path = null);
    writeZip(zip, [
      entry('metadata.yml', '${_meta}program: {api: 1, dart: 3.13.5}\n'),
      entry('program.dill', 'one'),
      entry('LICENSE', 'MIT License'),
      entry('shaders/records.json', '{}'),
      entry('shaders/bundle/metal/a.0.shaderbundle.gz', 'x'),
      entry('program/lib/main.dart', 'void main() {}'),
      entry('program/pubspec.yaml', 'name: a'),
    ]);
    final staged = installer.stage(zip);
    expect(staged.mod.program?.api, 1);
    installer.place(staged);
    expect(
      state().keys.where((k) => k.startsWith('/hello/')).toList()..sort(),
      [
        '/hello/LICENSE',
        '/hello/metadata.yml',
        '/hello/program.dill',
        '/hello/shaders',
        '/hello/shaders/bundle',
        '/hello/shaders/bundle/metal',
        '/hello/shaders/bundle/metal/a.0.shaderbundle.gz',
        '/hello/shaders/records.json',
      ],
    );
    PlayerMod hello() => PlayerMods.all().firstWhere((m) => m.id == 'hello');
    expect((hello().on, hello().isConfirmed), (true, false));
    // A removed mod takes the player's word with it.
    ModTrust.setOwn(hello().dir, hello().programHash);
    PlayerMods.forget();
    expect(hello().isConfirmed, isTrue);
    installer.remove('hello');
    expect(ModTrust.has(staged.mod.programHash), isFalse);
  });

  test('code in any other form is refused', () {
    for (final name in [
      'program.so',
      'program.dylib',
      'other.dill',
      's1/program.dill',
      'shaders/run.shaderbundle.gz',
      'lib/main.dart',
    ]) {
      refusedZip(with_(entry(name, 'x')), name);
    }
  });

  test('a zip installs and is on, first in the order', () async {
    writeZip(zip, [
      entry('hello/', ''),
      entry('hello/metadata.yml', _meta),
      entry('hello/init.lua', 'x = 1\n'),
      entry('hello/scripts/Menu.lua', 'local PrismUI, Mod = ...\n'),
      entry('hello/s1/scripts/menu.lua', 'return 1\n'),
      entry('hello/screens/main.rfwtxt', 'widget root = Text();'),
      entry('hello/textures/WOOD.png', _png(8, 8)),
      entry('hello/textures/lamp.png', _png(4096, 4096)),
      entry('hello/textures/none.png', _png(8, 8)),
      entry('__MACOSX/hello/._init.lua', 'junk'),
      entry('hello/.DS_Store', 'junk'),
    ]);
    final staged = await installer.stageInBackground(zip);
    expect(staged.mod.title, 'Hello');
    expect(staged.replaces, isNull);
    expect(staged.warnings, ['The game has no texture for textures/none.png.']);
    expect(PlayerMods.all(), hasLength(1));
    installer.place(staged);
    expect(
      [for (final m in PlayerMods.all()) (m.id, m.on)],
      [('hello', true), ('old', true)],
    );
    expect(File('$mods/hello/init.lua').readAsStringSync(), 'x = 1\n');
    expect(
      state().keys.where((k) => k.contains('.')).toSet(),
      containsAll(['/hello/textures/WOOD.png', '/mods.json']),
    );
    expect(state().keys.where((k) => k.contains('/.')), isEmpty);
  });

  test('a new version keeps the options and the place', () {
    PlayerMods.setOption('old', 'x', true);
    write('mods/.prepared/old/textures/a.ktx2', 'old');
    write('mods/old/init.lua', 'gone = 1');
    write('old/metadata.yml', _meta.replaceFirst('2.0', '3.0'));
    write(
      'old/options.yml',
      '- {id: x, label: X, kind: toggle, default: false}',
    );
    final staged = installer.stage('$root/old');
    expect(staged.replaces!.version, '2.0');
    installer.place(staged);
    final m = PlayerMods.all().single;
    expect((m.version, m.options['x'], m.on), ('3.0', true, true));
    expect(File('$mods/old/init.lua').existsSync(), isFalse);
    expect(state().keys.where((k) => k.contains('/.staging')), isEmpty);
    expect(Directory('$mods/.prepared/old').existsSync(), isFalse);
  });

  test('a mod that the player does not confirm leaves nothing', () {
    write('new_mod/metadata.yml', _meta);
    final before = state();
    installer.discard(installer.stage('$root/new_mod'));
    expect(state(), before);
  });

  test('a removed mod goes with its options', () {
    PlayerMods.setErrors('old', count: 1, text: 'x', stopped: false);
    installer.remove('old');
    expect(PlayerMods.all(), isEmpty);
    expect(PlayerMods.errors(), isEmpty);
    expect(state().keys, {'/mods.json', '/errors.json'});
  });

  test('paths that leave the folder', () {
    refusedZip(with_(entry('../evil.lua', '')), "leaves the mod's folder");
    refusedZip(with_(entry('a/../../evil.lua', '')), 'leaves');
    refusedZip(with_(entry('/evil.lua', '')), 'leaves');
    refusedZip(with_(entry('C:/evil.lua', '')), 'leaves');
    refusedZip(with_(entry('C:evil.lua', '')), 'leaves');
    refusedZip(with_(entry(r'..\evil.lua', '')), r'"\"');
    refusedZip(with_(entry(r'scripts\Menu.lua', '')), r'"\"');
    refusedZip(with_(entry('./a.lua', '')), 'empty part');
    refusedZip(with_(entry('a//b.lua', '')), 'empty part');
    refusedZip(with_(entry('nul.txt', '')), 'every system');
    refusedZip(with_(entry('a.txt:b.txt', '')), 'every system');
    refusedZip(with_(entry('a./b.txt', '')), 'every system');
    refusedZip(with_(entry('../', '')), 'leaves');
    refusedZip(with_(entry('../.hidden', '')), 'leaves');
  });

  test('links', () {
    refusedZip(with_(entry('a.lua', '/etc/hosts', mode: 0xa1ff)), 'a link');
    refusedZip(with_(entry('scripts', '/etc', mode: 0xa1ff)), 'a link');
    if (Platform.isWindows) return;
    write('linked/metadata.yml', _meta);
    Link('$root/linked/scripts').createSync('$root/game');
    refused('$root/linked', 'a link');
    write('filelink/metadata.yml', _meta);
    Link('$root/filelink/a.txt').createSync('$root/hello.zip');
    refused('$root/filelink', 'a link');
  });

  test('names that differ only in case or are there twice', () {
    refusedZip([
      ...with_(entry('a.txt', '1')),
      entry('A.txt', '2'),
    ], 'upper and lower case');
    refusedZip([
      ...with_(entry('scripts/Menu.lua', '')),
      entry('Scripts/other.txt', ''),
    ], 'upper and lower case');
    refusedZip([
      ...with_(entry('a.txt', '1')),
      entry('a.txt', '2'),
    ], 'there twice');
  });

  test('sizes', () {
    // The list says 5 bytes and the data holds a million.
    refusedZip(
      with_(entry('a.txt', Uint8List(1000000), size: 5)),
      'could not read',
    );
    refusedZip(with_(entry('a.txt', 'x', size: 5000)), 'could not read');
    refusedZip(with_(entry('a.txt', 'x', size: 33 << 20)), '32 MB');
    refusedZip([
      entry('metadata.yml', _meta),
      for (var i = 0; i < 17; i++)
        entry('textures/$i.png', _png(1, 1), size: 511 << 20),
    ], '8 GB');
  });

  test('damaged and locked zips', () {
    write('hello.zip', 'no zip at all, but long enough for the record');
    refused(zip, 'not a zip');
    write('hello.zip', '');
    refused(zip, 'not a zip');
    writeZip(zip, with_(entry('a.txt', 'abc')));
    final bytes = File(zip).readAsBytesSync();
    File(zip).writeAsBytesSync(bytes.sublist(0, bytes.length - 30));
    refused(zip, 'not a zip');
    refusedZip(with_(entry('a.txt', 'abc', flags: 1)), 'password');
    refused('$root/missing.zip', 'no file or folder');
  });

  test('the place of metadata.yml', () {
    refusedZip([entry('a.txt', '')], 'holds no mod');
    refusedZip([
      entry('a/metadata.yml', _meta),
      entry('b/metadata.yml', _meta),
    ], 'more than one mod');
    refusedZip([
      entry('a/metadata.yml', _meta),
      entry('b/a.txt', ''),
    ], 'other files beside');
    refusedZip([entry('a/b/metadata.yml', _meta)], 'other files beside');
    refusedZip([entry('Metadata.YML', _meta)], 'Rename Metadata.YML');
  });

  test('ids', () {
    refusedZip([entry('My-Mod/metadata.yml', _meta)], 'lower-case letters');
    refusedZip([entry('ui/metadata.yml', _meta)], 'belongs to Lectern');
    write('s1/metadata.yml', _meta);
    refused('$root/s1', 'belongs to Lectern');
    refused(mods, 'the mods of Lectern itself');
    refused(root, 'the mods of Lectern itself');
  });

  test('metadata and options', () {
    TestEntry meta(String text) => entry('metadata.yml', text);
    refusedZip([meta('title: X\ndependencies: s1')], '"api"');
    // A file that this version does not know does not hide the reason.
    refusedZip([
      meta(_meta.replaceFirst('api: 1', 'api: 2')),
      entry('a.wasm', ''),
    ], 'a newer version of Lectern');
    refusedZip([meta('api: 1\ndependencies: s1')], '"title"');
    refusedZip([meta('title: X\napi: 1')], '"dependencies"');
    refusedZip([meta('a: [')], 'a mistake in line');
    refusedZip(with_(entry('options.yml', '- {id: x}')), 'the option x');
  });

  test('kinds of files', () {
    refusedZip(with_(entry('a.glb', '')), 'is a mesh');
    refusedZip(with_(entry('a.ogg', '')), 'is a sound');
    refusedZip(with_(entry('a.anm', '')), 'is an animation');
    refusedZip(with_(entry('packages/a/a.dart', '')), 'is code');
    refusedZip(with_(entry('a.dll', '')), 'is code');
    refusedZip(with_(entry('README', '')), 'is no file of a mod');
    refusedZip(with_(entry('slices.yml', '')), 'declares new content');
  });

  test('Lua, screens and pictures', () {
    refusedZip(
      with_(entry('scripts/Menu.lua', 'local x = = 1')),
      'scripts/Menu.lua:1:',
    );
    refusedZip(with_(entry('init.lua', '\x1bLua')), 'compiled Lua');
    refusedZip(with_(entry('init.lua', 'x = 1\x00')), 'not text');
    refusedZip(
      with_(entry('scripts/Nothing.lua', '')),
      'belongs to no script of the game',
    );
    refusedZip(
      with_(entry('s1/scripts/Nothing.lua', '')),
      's1/scripts/Nothing.lua belongs',
    );
    refusedZip(with_(entry('screens/a.rfwtxt', 'broken')), 'a bracket');
    refusedZip(with_(entry('screens/a.rfwtxt', [0xff])), 'UTF-8');
    refusedZip(with_(entry('textures/wood.png', 'x')), 'damaged');
    refusedZip(with_(entry('textures/wood.ktx2', 'x')), 'damaged');
    refusedZip(with_(entry('textures/wood.png', _png(4097, 1))), '4097×1');
  });

  test('a mod for a season that is not converted gives a warning', () {
    writeZip(zip, [
      entry('metadata.yml', _meta.replaceFirst('s1', 's2')),
      entry('scripts/Nothing.lua', ''),
    ]);
    final staged = installer.stage(zip);
    expect(staged.warnings.single, contains('s2'));
    installer.discard(staged);
  });

  test('a staging folder of an ended run goes with the next install', () {
    write('mods/.staging-1/x/a.txt', '');
    write('new_mod/metadata.yml', _meta);
    installer.discard(installer.stage('$root/new_mod'));
    expect(Directory('$mods/.staging-1').existsSync(), isFalse);
  });
}
