// The files that `mcsm mods build` makes of a mod. The parts that need the
// engine run with PRISMARINE_IMPELLERC.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/mods_build_command.dart';
import 'package:mcsm_tool/src/mods/program_notices.dart';
import 'package:prismarine_programs/compile.dart';
import 'package:test/test.dart';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('mods_build'));
  tearDown(() => work.deleteSync(recursive: true));

  Matcher refused(String reason) => throwsA(
    isA<CompileException>().having((e) => e.reason, 'reason', contains(reason)),
  );

  test('a folder of the engine that lacks a file is refused by its name', () {
    final folder = Directory('${work.path}/engine')..createSync();
    ModTools of() => ModTools.of(EngineTools.at(folder.path));
    expect(of, refused('has no platform_strong.dill'));
    File('${folder.path}/platform_strong.dill').writeAsStringSync('');
    expect(of, refused('has no gen_snapshot'));
    final exe = Platform.isWindows ? '.exe' : '';
    File('${folder.path}/gen_snapshot$exe').writeAsStringSync('');
    expect(of, refused('has no impellerc'));
    File('${folder.path}/impellerc$exe').writeAsStringSync('');
    expect(of().platform.path, '${folder.path}/platform_strong.dill');
  });

  test('a mod without a program and another Dart are refused', () async {
    final none = File('${work.path}/none');
    final tools = ModTools(none, none, none);
    await expectLater(
      buildModProgram(work.path, work.path, tools),
      refused('main.dart is missing'),
    );
    File('${work.path}/program/lib/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('void main() {}');
    final sdk = Directory('${work.path}/sdk')..createSync();
    await expectLater(
      buildModProgram(work.path, work.path, tools, dartSdk: sdk.path),
      refused('Dart of an unknown version'),
    );
    File('${sdk.path}/version').writeAsStringSync('2.19.0\n');
    await expectLater(
      buildModProgram(work.path, work.path, tools, dartSdk: sdk.path),
      refused('Dart 2.19.0'),
    );
  });

  final engine = EngineTools.find();
  final complete =
      engine?.platform != null &&
      engine?.genSnapshot != null &&
      engine?.impellerc != null;
  test(
    'the HDR mod builds with its shader and compiles for this computer',
    () async {
      final tools = ModTools.of(engine);
      final sdk = File(Platform.resolvedExecutable).parent.parent.path;
      final mod = '${mcsmRepo()}/mods/hdr';
      final kernel = await buildModProgram(mod, work.path, tools, dartSdk: sdk);
      expect(await buildModShaders(mod, work.path, tools), 1);
      final notices = File(
        '${work.path}/$programNoticesFile',
      ).readAsStringSync();
      expect(notices, contains('The Lectern authors'));
      expect(notices, contains('The prismarine authors'));
      expect(notices, contains('the Dart project authors'));
      for (final backend in ['metal', 'vulkan']) {
        final bundle = File(
          '${work.path}/shaders/bundle/$backend/hdr.0.shaderbundle.gz',
        );
        expect(bundle.existsSync(), isTrue, reason: backend);
      }
      expect(File('${work.path}/shaders/records.json').existsSync(), isTrue);
      expect(Directory('${work.path}/shaders/.work').existsSync(), isFalse);
      // The build of a release puts it where the player and the check look.
      final root = '${work.path}/res';
      final shipped = kernel.copySync(
        (File('$root/mods/hdr/program.dill')..createSync(recursive: true)).path,
      );
      final cpu = EngineTools.cpu;
      final library = await shipProgram(shipped, root, cpu, tools.genSnapshot);
      expect(library.lengthSync(), greaterThan(100000));
      expect(library.path, ShippedPrograms.of(root, shipped).path);
      final bin = Directory('${work.path}/bin')..createSync();
      tools.genSnapshot.copySync('${bin.path}/gen_snapshot_$cpu');
      final check = ShippedPrograms.problems(root, EngineTools.at(bin.path));
      expect(check, isEmpty);
    },
    skip: complete ? false : 'PRISMARINE_IMPELLERC gives no engine',
  );

  test(
    'shaders that include those of a package come out as the player has them',
    () async {
      final repo = mcsmRepo()!;
      final tools = ModTools.of(engine), to = '${work.path}/out';
      expect(await buildModShaders('$repo/mods/vibrant', to, tools), 31);
      final cooked = Directory('$repo/apps/mcsm_player/vibrant_generated');
      if (cooked.existsSync()) {
        final files = cooked
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => f.path.substring(cooked.path.length + 1))
            .where((f) => f != 'cook.json')
            .toList();
        expect(files, hasLength(greaterThan(2)));
        for (final f in files) {
          List<int> bytes(String path) => f.endsWith('.gz')
              ? gzip.decode(File(path).readAsBytesSync())
              : File(path).readAsBytesSync();
          expect(
            bytes('$to/shaders/$f'),
            bytes('${cooked.path}/$f'),
            reason: f,
          );
        }
      }
      final mod = '${work.path}/mod';
      Directory('$mod/program').createSync(recursive: true);
      Link(
        '$mod/program/shaders',
      ).createSync('$repo/mods/vibrant/program/shaders');
      Link('$mod/program/.dart_tool').createSync('$repo/.dart_tool');
      File(
        '$mod/metadata.yml',
      ).writeAsStringSync('program: {includes: [mcsm_paths]}\n');
      await expectLater(
        buildModShaders(mod, to, tools),
        refused('no package mcsm_paths with'),
      );
    },
    skip: complete ? false : 'PRISMARINE_IMPELLERC gives no engine',
  );
}
