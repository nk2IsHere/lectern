import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  late GameInstall inst;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vfs');
    inst = buildFakeInstall(
      dir.path,
      archives: {
        'project.ttarch2': {'b.prop': b('project'), 'only_project.lua': b('p')},
        'boot.ttarch2': {'a.prop': b('boot')},
        'patch.ttarch2': {'a.prop': b('patched')},
        'ep1.ttarch2': {'b.prop': b('ep1'), 'v.wav': b('ep1-voice')},
        'voice1.ttarch2': {'v.wav': b('voice1')},
        'voice1patch.ttarch2': {'v.wav': b('voice1-patched')},
        'orphan.ttarch2': {'o.txt': b('orphan')},
        'boot2.ttarch2': {'z.prop': b('superseded')},
      },
      resdescs: {
        '_resdesc_50_Project.lua': resdescSource(
          name: 'Project',
          priority: -8888,
          mode: 'constant',
          archives: ['project.ttarch2'],
        ),
        '_resdesc_50_Boot.lua': resdescSource(
          name: 'Boot',
          priority: 10,
          mode: 'bootable',
          archives: ['boot.ttarch2'],
        ),
        '_resdesc_50_PatchBoot.lua': resdescSource(
          name: 'PatchBoot',
          priority: 350,
          mode: 'constant',
          destination: '<Boot>',
          archives: ['patch.ttarch2'],
        ),
        // Same set name as Boot, equal descriptionPriority, registered later.
        '_resdesc_50_Boot2.lua': resdescSource(
          name: 'Boot',
          priority: 10,
          mode: 'bootable',
          archives: ['boot2.ttarch2'],
        ),
        '_resdesc_50_Ep1.lua': resdescSource(
          name: 'Ep1',
          priority: 101,
          mode: 'bootable',
          archives: ['ep1.ttarch2', 'gone.ttarch2'],
        ),
        '_resdesc_50_Voice1.lua': resdescSource(
          name: 'Voice1',
          priority: 130,
          mode: 'localization',
          destination: '<Ep1>',
          archives: ['voice1.ttarch2'],
        ),
        // A patch description that joins the Voice1 set (setName).
        '_resdesc_50_PatchVoice1.lua': resdescSource(
          name: 'PatchVoice1',
          setName: 'Voice1',
          priority: 200,
          mode: 'localization',
          destination: '<Ep1>',
          archives: ['voice1patch.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String read(GameVfs v, String name) {
    final c = v.resolve(name)!;
    return String.fromCharCodes(c.open().read(0, c.entry.size));
  }

  group('GameVfs precedence', () {
    test(
      'all enabled: patch beats base, episode beats project, voice beats episode',
      () {
        final v = GameVfs.mount(inst);
        expect(read(v, 'A.PROP'), 'patched');
        expect(read(v, 'b.prop'), 'ep1');
        expect(read(v, 'v.wav'), 'voice1-patched'); // PatchVoice1 joins Voice1
        expect(v.copies('a.prop').map((c) => c.mount.fileName), [
          'patch.ttarch2',
          'boot.ttarch2',
        ]);
        v.close();
      },
    );

    test('unreferenced archive is mounted last with no set', () {
      final v = GameVfs.mount(inst);
      expect(read(v, 'o.txt'), 'orphan');
      expect(v.resolve('o.txt')!.mount.set, isNull);
      expect(v.mounts.last.fileName, 'orphan.ttarch2');
      v.close();
    });

    test('an episode profile mount leaves unregistered archives unmounted', () {
      final v = GameVfs.mount(
        inst,
        enabledSets: {'Ep1'},
        includeUnregistered: false,
      );
      expect(v.resolve('o.txt'), isNull);
      expect(v.mounts.where((m) => m.set == null), isEmpty);
      expect(v.unmountedArchives, contains('orphan.ttarch2'));
      expect(read(v, 'b.prop'), 'ep1');
      v.close();
    });

    test('a patch description is enabled with the set its setName names', () {
      final on = GameVfs.mount(inst, enabledSets: {'Ep1', 'Voice1'});
      expect(read(on, 'v.wav'), 'voice1-patched');
      on.close();
      final off = GameVfs.mount(inst, enabledSets: {'Ep1'});
      expect(read(off, 'v.wav'), 'ep1-voice');
      off.close();
    });

    test('missing archive is reported, not fatal', () {
      final v = GameVfs.mount(inst);
      expect(v.missingArchives, ['gone.ttarch2']);
      v.close();
    });

    test(
      'archives of a superseded duplicate set are unmounted, not unregistered',
      () {
        final v = GameVfs.mount(inst);
        expect(v.resolve('z.prop'), isNull);
        expect(v.unmountedArchives, contains('boot2.ttarch2'));
        expect(
          v.mounts.map((m) => m.fileName),
          isNot(contains('boot2.ttarch2')),
        );
        v.close();
      },
    );

    test(
      'strict mount fails on a truncated archive; tolerant mount records it',
      () {
        final path = '${dir.path}/Archives/boot.ttarch2';
        final bytes = File(path).readAsBytesSync();
        File(path).writeAsBytesSync(bytes.sublist(0, bytes.length - 3));
        expect(() => GameVfs.mount(inst), throwsA(isA<TelltaleFormatError>()));
        final v = GameVfs.mount(inst, tolerant: true);
        expect(v.failedArchives.keys, ['boot.ttarch2']);
        expect(read(v, 'a.prop'), 'patched');
        expect(
          v.mounts.map((m) => m.fileName),
          isNot(contains('boot.ttarch2')),
        );
        v.close();
      },
    );

    test('only constant sets enabled', () {
      final v = GameVfs.mount(inst, enabledSets: {});
      expect(v.resolve('a.prop'), isNull);
      expect(read(v, 'b.prop'), 'project');
      expect(
        v.unmountedArchives,
        containsAll([
          'boot.ttarch2',
          'patch.ttarch2',
          'ep1.ttarch2',
          'voice1.ttarch2',
        ]),
      );
      v.close();
    });
  });
}
