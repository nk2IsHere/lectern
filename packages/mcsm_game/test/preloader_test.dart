import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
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

  test('without preload a session has no pool (headless runs as before)', () {
    final plain = SessionFixture();
    expect(plain.session.slice.jobs, isNull);
    expect(plain.session.preloader, isNull);
    plain.close();
  });
}
