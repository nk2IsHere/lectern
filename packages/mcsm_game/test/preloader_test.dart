import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:mcsm_game/mcsm_game.dart' show Preloader;
import 'package:test/test.dart';

import 'api_dialog_test.dart' show testFlow;
import 'support/session_fixture.dart';

// perf spec R4 B-c: the preloader feeds the job pool from S1's own preload
// calls and from chores' contents; the game's logic never sees it.
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      preload: true,
      prepare: (fx) {
        fx.json('flows/t.flow.json', testFlow().toJson());
        fx.chore(
          'nested.chore',
          chore('nested.chore', 1, [
            resource(
              resName: '7777777777777777',
              file: 'short.chore',
              typeCrc: TypeCrc.chore,
            ),
          ], []),
        );
        fx.chore(
          'sounds.chore',
          chore('sounds.chore', 1, [
            resource(
              resName: 'aaaaaaaaaaaaaaaa',
              typeCrc: TypeCrc.soundEvent,
            ),
            resource(
              resName: 'bbbbbbbbbbbbbbbb',
              typeCrc: TypeCrc.languageRes,
            ),
            resource(
              resName: '7777777777777777',
              file: 'voiced.chore',
              typeCrc: TypeCrc.chore,
            ),
          ], []),
        );
        fx.chore(
          'voiced.chore',
          chore('voiced.chore', 1, [
            resource(
              resName: 'cccccccccccccccc',
              typeCrc: TypeCrc.languageRes,
            ),
          ], []),
        );
      },
    ),
  );
  tearDown(() => f.close());

  Future<List<String>> loadsAfterIdle(void Function(SliceIndex s) use) async {
    final s = f.session.slice;
    await s.jobs!.idle();
    final loads = <String>[];
    s.onLoad = (kind, name, ms) => loads.add('$kind $name');
    use(s);
    return loads;
  }

  test('DlgPreload prefetches the chores of the node chain (an exchange; '
      'choices children); unknown dialogs and nodes are no-ops', () async {
    f.run('''
      DlgPreload("t", "go")
      DlgPreload("t", "ch")
      DlgPreload("missing", "go")
      DlgPreload("t", "no such node")
    ''');
    final loads = await loadsAfterIdle((s) {
      expect(s.chore('long.chore'), isNotNull);
      expect(s.chore('short.chore'), isNotNull);
    });
    expect(loads, isEmpty, reason: 'both were prefetched');
  });

  test('a prefetched chore chains its nested chores', () async {
    f.session.preloader!.choreFile('nested.chore');
    final loads = await loadsAfterIdle((s) {
      expect(s.chore('nested.chore'), isNotNull);
      expect(s.chore('short.chore'), isNotNull);
    });
    expect(loads, isEmpty);
  });

  // Audio preload spec: the sound resources of what the preloader reaches,
  // again when it is reached again (the audio cache is scene scoped).
  test('the preloader reports the sound and voice resources of the chores '
      'it reaches, nested ones included, each time they are reached', () async {
    final heard = <String>[];
    final p = f.session.preloader!..onAudio = (r) => heard.add(r.nameCrc);
    p.choreFile('sounds.chore');
    await f.session.slice.jobs!.idle();
    await f.session.slice.jobs!.idle();
    expect(heard.toSet(), {
      'aaaaaaaaaaaaaaaa',
      'bbbbbbbbbbbbbbbb',
      'cccccccccccccccc',
    });
    heard.clear();
    expect(p.choreFile('sounds.chore'), isFalse);
    expect(heard.toSet(), {
      'aaaaaaaaaaaaaaaa',
      'bbbbbbbbbbbbbbbb',
      'cccccccccccccccc',
    });
  });

  test('a chore parsed before the preloader reached it still reports its '
      'sounds', () {
    final heard = <String>[];
    f.session.slice.chore('voiced.chore');
    f.session.preloader!
      ..onAudio = ((r) => heard.add(r.nameCrc))
      ..choreFile('voiced.chore');
    expect(heard, ['cccccccccccccccc']);
  });

  test('without preload a session has no pool (headless runs as before)', () {
    final plain = SessionFixture();
    expect(plain.session.slice.jobs, isNull);
    expect(plain.session.preloader, isNull);
    plain.close();
  });

  // Review B-1: what a background warm chains stays background (the one
  // background worker, the budget), so DlgPreload isn't queued behind it.
  test('a warmed chore chains its children at background priority', () async {
    final stats = <JobStats>[];
    f.session.onJobStats = stats.add;
    // The session doesn't warm in play (budget 0): a warming preloader of
    // its own over the session's slice.
    final slice = f.session.slice;
    final p = Preloader(slice, () => const [], budgetBytes: 1 << 30);
    slice.onPrefetched = (kind, name, chore, priority) {
      if (chore != null) p.chore(chore, priority: priority);
    };
    p.choreFile('nested.chore', priority: JobPriority.background);
    await f.session.slice.jobs!.idle();
    final short = stats.where((s) => s.label.contains('short.chore'));
    expect(short, isNotEmpty);
    expect(short.map((s) => s.priority).toSet(), {JobPriority.background});
  });

  // Review B-2: closing the session stops preloading for good.
  test('stopPreloading closes the pool and detaches the slice', () async {
    final s = f.session;
    final pool = s.slice.jobs!;
    s.stopPreloading();
    expect(pool.closed, isTrue);
    expect(s.slice.jobs, isNull);
    expect(s.slice.onPrefetched, isNull);
    // A prefetch afterwards is a no-op (no pool).
    await s.slice.prefetchChore('long.chore');
  });

  // Review B-4: preloading is best-effort; it never breaks the game.
  test('a preloader whose prefetch throws does not throw', () {
    final p = Preloader(_ThrowingSlice(f.session.slice.root), () => const []);
    p.chore(f.session.slice.chore('nested.chore')!);
  });

  // Review B-minor-1: without a preloader DlgPreload touches nothing (a
  // malformed dialog isn't even parsed).
  test('DlgPreload without preloading does not load the dialog', () {
    final plain = SessionFixture(
      prepare: (fx) => fx.json('flows/bad.flow.json', {'nope': 1}),
    );
    plain.run('DlgPreload("bad", "go"); rec("ok")');
    expect(plain.out, ['ok']);
    plain.close();
  });
}

class _ThrowingSlice extends SliceIndex {
  _ThrowingSlice(super.root);
  @override
  Future<void> prefetchChore(
    String file, {
    JobPriority priority = JobPriority.preload,
  }) => throw StateError('io');
}
