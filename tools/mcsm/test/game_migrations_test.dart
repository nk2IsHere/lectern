import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_migrate.dart';
import 'package:mcsm_tool/src/game/game_migrations.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
import 'package:mcsm_tool/src/slice/slice_records_fold.dart';
import 'package:prismarine_frame/prismarine_frame.dart' show cookVersion;
import 'package:test/test.dart';

/// A registry of three formats with a mark, a recook of the agents that
/// breaks the players before it and a refresh of the textures with a cook
/// of the programs that does not.
const _registry = [
  Migration(from: 0, to: 1, kind: MigrationKind.mark, breaks: false, why: 'a'),
  Migration(
    from: 1,
    to: 2,
    kind: MigrationKind.recook,
    cook: ['schedule', 'agents'],
    why: 'b',
  ),
  Migration(
    from: 2,
    to: 3,
    kind: MigrationKind.refresh,
    parts: ['textures'],
    cook: ['programs'],
    breaks: false,
    why: 'c',
  ),
];

/// [MigrationWork] that records its calls and fails the episodes of
/// [failing].
final class _Work implements MigrationWork {
  _Work({this.failing = const {}});
  final Set<String> failing;
  final calls = <String>[];

  @override
  Future<bool> recook(String dir, List<String> steps) async {
    final name = dir.substring(dir.lastIndexOf('/') + 1);
    calls.add('recook $name ${steps.join(',')}');
    return !failing.contains(name);
  }

  @override
  Future<bool> refresh(String name, List<String> parts) async {
    calls.add('refresh $name ${parts.join(',')}');
    return !failing.contains(name);
  }

  @override
  Future<bool> rewrite(String name, List<String> rewriters) async {
    calls.add('rewrite $name ${rewriters.join(',')}');
    return !failing.contains(name);
  }

  @override
  Future<bool> remake(String name) async {
    calls.add('remake $name');
    return !failing.contains(name);
  }

  @override
  Future<void> balance(String season) async => calls.add('balance $season');
}

void main() {
  test('the registry is one chain to the tools\' format', () {
    expect(registryProblems(), isEmpty);
    expect(migrations.last.to, gameFormat);
    expect(registryProblems(registry: _registry, current: 3), isEmpty);
  });

  test('a mark breaks no player, and compatible is the last break', () {
    expect(
      registryProblems(
        registry: const [
          Migration(from: 0, to: 1, kind: MigrationKind.mark, why: ''),
        ],
        current: 1,
      ),
      ['0 to 1: a mark cannot break the players before it'],
    );
    expect(
      [
        for (final f in [0, 1, 2, 3]) compatibleWith(f, registry: _registry),
      ],
      [0, 0, 2, 2],
    );
    expect(compatibleWith(gameFormat), lessThanOrEqualTo(gameFormat));
  });

  test("format 2's step refreshes S2's materials and shaders and recooks "
      "its programs, remakes S1's episodes and drops S1's texture "
      'descriptions in its season', () {
    final s2 = planFor('ep', 1, 's2', current: 2)!;
    expect(planText(s2), 'refresh (materials, shaders); recook (programs)');
    expect(s2.remake, isFalse);
    expect(planText(planFor('ep', 1, 's1', current: 2)!), 'remake');
    final season = planFor('s1', 1, 's1', isSeason: true, current: 2)!;
    expect(season.remake, isTrue);
    expect(season.rewriters, ['dropTextureSidecars']);
    expect(planText(season), 'remake; rewrite (dropTextureSidecars)');
    expect(refreshFolders['materials'], [
      'meshes',
      'rigs',
      'materials',
      'surfaces',
    ]);
    // A player of format 1 reads neither the stored streams' new names nor
    // the values functions.
    expect(compatibleWith(2), 2);
  });

  test(
    "format 4's step rewrites every overlay of both seasons for the "
    'textures as KTX2 files alone, which players of format 3 do not read',
    () {
      for (final season in ['s1', 's2']) {
        expect(
          planText(planFor('ep', 3, season, current: 4)!),
          'rewrite (ktx2Images)',
        );
        expect(
          planText(planFor(season, 3, season, isSeason: true, current: 4)!),
          'rewrite (ktx2Images)',
        );
      }
      // An S1 season of format 1 is balanced over remade episodes, then
      // rewritten by both.
      expect(
        planText(planFor('s1', 1, 's1', isSeason: true)!),
        'remake; rewrite (dropTextureSidecars, ktx2Images)',
      );
      expect(compatibleWith(4), 4);
    },
  );

  test("format 5's step is a mark that players of format 4 read past, and "
      'its metadata write drops slice:', () {
    for (final season in ['s1', 's2']) {
      expect(planText(planFor('ep', 4, season, current: 5)!), 'mark');
    }
    expect(compatibleWith(5), 4);
    final dir = Directory.systemTemp.createTempSync('mark5');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/metadata.yml').writeAsStringSync(
      '# ep101: an episode of s1.\n'
      'dependencies: [s1]\n'
      'slice: ["--episode=Minecraft101","--views"]\n'
      'format: 4\ncompatible: 4\n',
    );
    writeMigrationState(dir.path, format: 5);
    final meta = overlayMetadata(dir.path)!;
    expect(meta.containsKey('slice'), isFalse);
    expect((meta['format'], meta['compatible']), (5, 4));
    expect(SliceOverlays.dependenciesOf(meta), ['s1']);
  });

  test("format 6's step splits the episodes with options, which players of "
      'format 5 do not read', () {
    for (final season in ['s1', 's2']) {
      expect(planText(planFor('ep', 5, season, current: 6)!), 'split');
    }
    expect(compatibleWith(6), 6);
    expect(overlayFit(const {'format': 6}), OverlayFit.readable);
    expect(overlayFit(const {'format': 5}), OverlayFit.older);
  });

  test(
    "format 7's step cooks S1's scenes and schedules again, marks S2's overlays and "
    'breaks no player',
    () {
      expect(
        planText(planFor('ep', 6, 's1', current: 7)!),
        'recook (scenes, schedule)',
      );
      expect(planFor('ep', 6, 's1', current: 7)!.cook, ['scenes', 'schedule']);
      expect(planText(planFor('ep', 6, 's2', current: 7)!), 'mark');
      expect(planFor('ep', 6, 's2', current: 7)!.cook, isEmpty);
      // An S1 episode of format 5 is split at the update's end and recooked.
      expect(
        planText(planFor('ep', 5, 's1', current: 7)!),
        'recook (scenes, schedule)',
      );
      expect(compatibleWith(7), 6);
      // A player of each format reads the other's overlays.
      expect(overlayFit(const {'format': 6}), OverlayFit.readable);
      expect(
        overlayFit(const {'format': 7, 'compatible': 6}, reads: 6),
        OverlayFit.readable,
      );
    },
  );

  test("the registry's cook version is prismarine's", () {
    expect(
      cookVersion,
      formatCookVersion,
      reason:
          "prismarine's cook writes another format: register a recook "
          'migration and set formatCookVersion',
    );
  });

  test('a registry with a gap or an unknown step has problems', () {
    expect(
      registryProblems(
        registry: const [
          Migration(
            from: 0,
            to: 1,
            kind: MigrationKind.mark,
            breaks: false,
            why: '',
          ),
          Migration(from: 2, to: 3, kind: MigrationKind.recook, why: ''),
          Migration(
            from: 3,
            to: 4,
            kind: MigrationKind.refresh,
            parts: ['sounds'],
            rewriters: ['dropSounds'],
            why: '',
          ),
          Migration(from: 4, to: 5, kind: MigrationKind.rewrite, why: ''),
        ],
        current: 6,
      ),
      [
        '2 to 3: follows format 1',
        '2 to 3: a recook names no cook step',
        '3 to 4: no slicer part sounds',
        '3 to 4: no rewriter dropSounds',
        '4 to 5: a rewrite names no rewriter',
        'the chain ends at 5, the tools write 6',
      ],
    );
  });

  group('the plan of an overlay', () {
    MigrationPlan? plan(int format, {String season = 's1', int below = 0}) =>
        planFor(
          'ep1',
          format,
          season,
          registry: _registry,
          current: 3,
          below: below,
        );

    test('is null when current', () => expect(plan(3), isNull));

    test('folds the cooks in their order after the parts', () {
      final p = plan(0)!;
      expect(p.remake, isFalse);
      expect(p.parts, ['textures']);
      expect(p.cook, ['agents', 'programs', 'schedule']);
      expect(
        planText(p),
        'refresh (textures); recook (agents, programs, schedule)',
      );
      expect(plan(2)!.cook, ['programs']);
    });

    test('is a remake alone when a step remakes', () {
      final p = planFor(
        'ep1',
        0,
        's1',
        registry: [
          ..._registry,
          const Migration(from: 3, to: 4, kind: MigrationKind.remake, why: ''),
        ],
        current: 4,
      )!;
      expect(p.remake, isTrue);
      expect([...p.parts, ...p.cook], isEmpty);
      expect(planText(p), 'remake');
    });

    test('is a remake below the oldest format migrated', () {
      expect(plan(1, below: 2)!.remake, isTrue);
      expect(plan(2, below: 2)!.remake, isFalse);
    });

    test('leaves out the steps of another season', () {
      final p = planFor(
        'ep201',
        2,
        's2',
        registry: [
          ..._registry.take(2),
          const Migration(
            from: 2,
            to: 3,
            kind: MigrationKind.recook,
            cook: ['symbols'],
            seasons: {'s1'},
            why: '',
          ),
        ],
        current: 3,
      )!;
      expect(p.cook, isEmpty);
      expect(planText(p), 'mark');
    });

    test('refuses a newer format', () {
      expect(() => plan(4), throwsA(isA<NewerFormat>()));
    });
  });

  group('on a game folder', () {
    late Directory tmp;
    late String game;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('game_migrations');
      game = '${tmp.path}/game';
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => (File(
      '$game/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    Map meta(String name) => overlayMetadata('$game/$name') ?? const {};

    void folder({int ep1 = 0, int ep2 = 2, String? hold}) {
      write('s1/metadata.yml', '# s1: the season.\n');
      for (final (name, format) in [('ep1', ep1), ('ep2', ep2)]) {
        write(
          '$name/metadata.yml',
          metadataText(
            '$name: an episode of s1.',
            dependencies: const ['s1'],
            provenance: const [(at: 'aaaaaaaa', step: 'made')],
            format: format,
            hold: name == 'ep1' ? hold : null,
          ),
        );
        write('$name/manifest.json', '{}');
      }
      // A mod on top has no boot and no format.
      write('ui/metadata.yml', 'dependencies: [s1]\n');
    }

    Future<MigrationRun> run(MigrationWork work, {int current = 3}) =>
        runMigrations(
          game,
          work,
          commit: 'bbbbbbbb',
          out: StringBuffer(),
          progress: (_) {},
          registry: [
            ..._registry,
            if (current == 4)
              const Migration(
                from: 3,
                to: 4,
                kind: MigrationKind.remake,
                why: '',
              ),
          ],
          current: current,
        );

    test('lists the seasons and episodes, episodes first', () {
      folder();
      // The packed folder of another run's swap in work is not an overlay.
      Directory('$game/ep2.next').createSync();
      File(
        '$game/ep2.next/metadata.yml',
      ).writeAsStringSync(File('$game/ep2/metadata.yml').readAsStringSync());
      File('$game/ep2.next/cooked.zip').writeAsStringSync('');
      expect(
        [for (final t in migrationTargets(game)) (t.name, t.isSeason)],
        [('ep1', false), ('ep2', false), ('s1', true)],
      );
    });

    test('brings each overlay to the format and records the step', () async {
      folder();
      final work = _Work();
      final r = await run(work);
      expect((r.done, r.held, r.failed), (3, 0, 0));
      expect(work.calls, [
        'refresh ep1 textures',
        'recook ep1 agents,programs,schedule',
        'refresh ep2 textures',
        'recook ep2 programs',
        'balance s1',
      ]);
      for (final name in ['ep1', 'ep2', 's1']) {
        expect(overlayFormat(meta(name)), 3, reason: name);
        // A player of format 2 still reads them.
        expect(compatibleFormat(meta(name)), 2, reason: name);
        expect(overlayFit(meta(name), reads: 2), OverlayFit.readable);
        expect(overlayFit(meta(name), reads: 1), OverlayFit.newer);
        expect(migratingTo(meta(name)), isNull, reason: name);
        expect(provenanceOf(meta(name)).last.step, contains('to 3'));
      }
      // The reminder of the slicer's commits counts from the migration.
      expect(lastMade(meta('ep1')), 'bbbbbbbb');
      expect(provenanceOf(meta('ep1')).last.step, contains('at bbbbbbbb'));
      expect(SliceOverlays.dependenciesOf(meta('ep1')), ['s1']);
      expect(
        File('$game/s1/metadata.yml').readAsLinesSync().first,
        '# s1: the season.',
      );
      // Current now, with nothing more to run.
      expect(migrationPlans(game, registry: _registry, current: 3), isEmpty);
    });

    test('rewriters run after the parts in each episode and in the season '
        'before its balance', () async {
      folder(ep1: 3, ep2: 3);
      final work = _Work();
      final r = await runMigrations(
        game,
        work,
        out: StringBuffer(),
        progress: (_) {},
        registry: const [
          ..._registry,
          Migration(
            from: 3,
            to: 4,
            kind: MigrationKind.refresh,
            parts: ['materials'],
            rewriters: ['dropTextureSidecars'],
            cook: ['programs'],
            why: '',
          ),
        ],
        current: 4,
      );
      expect((r.done, r.failed), (3, 0));
      expect(work.calls, [
        'refresh ep1 materials',
        'rewrite ep1 dropTextureSidecars',
        'recook ep1 programs',
        'refresh ep2 materials',
        'rewrite ep2 dropTextureSidecars',
        'recook ep2 programs',
        'rewrite s1 dropTextureSidecars',
        'balance s1',
      ]);
    });

    test('a failed migration stays in the journal and runs again', () async {
      folder();
      final first = await run(_Work(failing: {'ep1'}));
      expect((first.done, first.failed), (1, 1));
      expect((overlayFormat(meta('ep1')), migratingTo(meta('ep1'))), (0, 3));
      // The season waits for its episodes.
      expect(overlayFormat(meta('s1')), 0);
      final work = _Work();
      final again = await run(work);
      expect((again.done, again.failed), (2, 0));
      expect(work.calls.first, 'refresh ep1 textures');
      expect((overlayFormat(meta('ep1')), migratingTo(meta('ep1'))), (3, null));
      expect(overlayFormat(meta('s1')), 3);
    });

    test('a held remake waits with its season', () async {
      folder(ep1: 3, ep2: 3, hold: 'captures first');
      final work = _Work();
      final r = await run(work, current: 4);
      expect((r.done, r.held), (1, 1));
      expect(work.calls, ['remake ep2']);
      expect(overlayFormat(meta('ep1')), 3);
      expect(overlayFormat(meta('s1')), 0);
    });

    test('a newer overlay stops the plans', () {
      folder(ep2: 9);
      expect(
        () => migrationPlans(game, registry: _registry, current: 3),
        throwsA(isA<NewerFormat>()),
      );
    });

    test('a step of the provenance keeps the format and the journal', () {
      folder();
      writeMigrationState('$game/ep2', format: 2, migrating: 3);
      recordStep('$game/ep2', (at: 'cccccccc', step: 'cooked'));
      expect((overlayFormat(meta('ep2')), migratingTo(meta('ep2'))), (2, 3));
      expect(lastMade(meta('ep2')), 'cccccccc');
    });
  });

  test('an overlay without a format reads as format 0', () {
    expect(overlayFormat(null), 0);
    expect(overlayFormat(const {'format': 4}), 4);
    expect(overlayFormat(const {'format': '4'}), 4);
    expect(migratingTo(const {}), isNull);
  });

  test("the game folder's manifest leaves the slicer's format out", () {
    final t = trimManifest({'season': 's1', 'format': 1, 'converter': 'x'});
    expect(t.manifest, {'season': 's1'});
  });
}
