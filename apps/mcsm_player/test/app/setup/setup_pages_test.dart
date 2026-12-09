import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/setup/game_tab.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart';
import 'package:mcsm_player/src/app/setup/setup_screen.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_fixtures.dart';

SetupActions _actions({List<String>? log}) => SetupActions(
  onTab: (t) => log?.add('tab $t'),
  onBack: () => log?.add('back'),
  onNext: () => log?.add('next'),
  onStart: () => log?.add('start'),
  onChooseInstall: (s) => log?.add('choose $s'),
  onPickInstall: (s, i) => log?.add('pick $s $i'),
);

T _row<T extends UiSetting>(List<UiSetting> rows, String id) =>
    rows.firstWhere((r) => r.id == id) as T;

/// Every state of the mockups with the tab that shows it.
final _states = {
  'games': (found, 0),
  'problem': (problem, 0),
  'two': (two, 0),
  'folder': (found, 1),
  'sounds': (sounds, 2),
  'converting': (converting, 2),
  'stopped': (stopped, 2),
  'ready': (ready, 3),
};

void main() {
  group('Games', () {
    test('both installs found and checked', () {
      final rows = gamesRows(found, _actions(), home: home);
      final s1 = _row<UiSettingButton>(rows, 's1');
      expect(s1.action, 'Found in GOG');
      expect(
        s1.description,
        'Installed from GOG in ~/Games/Heroic/Minecraft Story Mode. It is the '
        'Windows version of the game and all its files are there.',
      );
      expect(s1.actions.single.label, 'Choose Folder');
      expect(_row<UiSettingButton>(rows, 's2').action, 'Found in Steam');
      expect(_row<UiSettingButton>(rows, 'next').enabled, isTrue);
    });

    test('Season One not found, Season Two the Mac version', () {
      final rows = gamesRows(problem, _actions(), home: home);
      final s1 = _row<UiSettingButton>(rows, 's1');
      expect(s1.action, 'Not found');
      expect(s1.description, contains('holds GameApp.exe'));
      expect(s1.description, endsWith('You can also play Season Two alone.'));
      final s2 = _row<UiSettingButton>(rows, 's2');
      expect(s2.action, 'Mac version');
      expect(s2.description, startsWith('This is the Mac version'));
      expect(
        _row<UiSettingButton>(rows, 'next').disabled,
        'Install at least one season first.',
      );
    });

    test('an unknown version warns and stays usable', () {
      final s = found.copyWith(
        installs: {
          1: SetupInstall(
            report: report(
              '$home/s1',
              oneFromGog.report!.season!,
              known: false,
            ),
            store: oneFromGog.store,
          ),
        },
      );
      final s1 = _row<UiSettingButton>(gamesRows(s, _actions()), 's1');
      expect(s1.action, 'Found in GOG');
      expect(s1.description, endsWith('found everything it needs in it.'));
      expect(s.usable, [1]);
    });

    test('several installs of a season are a dropdown', () {
      final log = <String>[];
      final s2 = _row<UiSettingChoice>(
        gamesRows(two, _actions(log: log), home: home),
        's2',
      );
      expect(s2.values, ['Found in Steam', 'Found in GOG', 'Choose Folder']);
      expect(s2.index, 0);
      s2.onChanged(1);
      s2.onChanged(2);
      expect(log, ['pick 2 1', 'choose 2']);
    });
  });

  group('Game Folder', () {
    test('the space of both seasons for both Jesses', () {
      final rows = folderRows(found, _actions(), home: home);
      expect(
        _row<UiSettingButton>(rows, 'where').action,
        '~/.local/share/lectern',
      );
      expect(
        _row<UiSettingButton>(rows, 'where').description,
        'The folder where Lectern keeps the game it converts from your '
        'installs, now ~/.local/share/lectern. It can be on another disk, '
        'such as an external drive.',
      );
      expect(_row<UiSettingInfo>(rows, 'free').value, '212 GB');
      // The seasons after their balance.
      expect(_row<UiSettingInfo>(rows, 'need').value, '18 GB');
      expect(
        _row<UiSettingInfo>(rows, 'need').description,
        'The space that the converted game takes: 17 GB for the episodes and '
        '1 GB for female Jesse.',
      );
      // The converted game, 3 runs of S2 at once and 2.5 GB spare.
      expect(_row<UiSettingInfo>(rows, 'peak').value, '56 GB');
      expect(
        _row<UiSettingInfo>(rows, 'peak').description,
        'The most space used during the conversion. The episodes being '
        'converted at the same time need up to 10 GB beside the converted '
        'game. More Parallel Tasks need more. The balance of a season, which '
        'makes the game smaller once its episodes are converted, needs up to '
        '7 GB for a while.',
      );
      expect(
        _row<UiSettingChoice>(rows, 'jobs').description,
        contains(
          'Auto uses 3 on this computer, which has 12 cores and 9 GB of '
          'free memory. On a hard disk (HDD) choose 2 or fewer',
        ),
      );
      expect(
        _row<UiSettingButton>(rows, 'start').description,
        startsWith('Converts both seasons, one episode after the other.'),
      );
    });

    test('the space of each choice and count of Parallel Tasks', () {
      String need(SetupState s) =>
          _row<UiSettingInfo>(folderRows(s, _actions()), 'need').value;
      String peak(SetupState s) =>
          _row<UiSettingInfo>(folderRows(s, _actions()), 'peak').value;
      final male = found.copyWith(options: const {});
      expect((need(male), peak(male)), ('17 GB', '35 GB'));
      final one = found.copyWith(seasons: SetupSeasons.only(1));
      expect((need(one), peak(one)), ('9 GB', '29 GB'));
      final two = found.copyWith(seasons: SetupSeasons.only(2));
      expect((need(two), peak(two)), ('9 GB', '35 GB'));
      // One task stages a new season's loose first episode; four stage four
      // S2 episodes at once.
      expect(peak(found.copyWith(tasks: 1)), '49 GB');
      expect(peak(found.copyWith(tasks: 4)), '59 GB');
      expect(peak(found.copyWith(tasks: 8)), '69 GB');
      // A conversion begun counts only what it still makes.
      expect(peak(converting), '35 GB');
    });

    test('one season installed takes no pick of the seasons', () {
      final s = found.copyWith(installs: {1: oneFromGog});
      final seasons = _row<UiSettingChoice>(
        folderRows(s, _actions()),
        'seasons',
      );
      expect(seasons.values, ['Season One']);
      expect(seasons.disabled, 'Only Season One is installed.');
      expect(s.chosen, [1]);
    });
  });

  group('Conversion', () {
    test('Season One ready, Season Two in progress', () {
      final rows = conversionRows(converting, _actions());
      expect(_row<UiSettingInfo>(rows, 'all').value, '34 %');
      expect(
        _row<UiSettingInfo>(rows, 'all').description,
        '8 of 13 episodes made for the male Jesse and 8 of 13 for the female '
        'Jesse. 1 h 52 min so far.',
      );
      expect(_row<UiSettingInfo>(rows, 'left').value, 'About 4 h');
      expect(_row<UiSettingInfo>(rows, 'now').value, 'Season Two, Episode 1');
      expect(_row<UiSettingInfo>(rows, 's1').value, 'Ready to play');
      final e = _row<UiSettingInfo>(rows, 'ep201');
      expect(e.value, 'Converting 80 %');
      expect(
        e.description,
        'Preparing the graphics for the male Jesse: 2,968 of 4,829 done.',
      );
      expect(_row<UiSettingInfo>(rows, 'ep202').value, 'Waiting');
      expect(rows.last.id, 'pause');
    });

    test('a stop offers Continue and the log', () {
      final rows = conversionRows(stopped, _actions());
      final e = _row<UiSettingButton>(rows, 'ep201');
      expect(e.action, 'Stopped');
      expect([for (final a in e.actions) a.label], ['Continue', 'Show Log']);
      expect(_row<UiSettingInfo>(rows, 'left').value, 'Stopped');
      expect(rows.last.id, 'continue');
    });

    test('the menu sounds come first', () {
      final rows = conversionRows(sounds, _actions());
      expect(_row<UiSettingInfo>(rows, 'sounds').value, 'Converting 2 of 3');
      expect(rows.whereType<UiSettingHeading>(), hasLength(2));
    });

    test('before the start the chosen seasons wait', () {
      final rows = conversionRows(
        found.copyWith(seasons: SetupSeasons.only(2)),
        _actions(),
      );
      expect(
        [for (final r in rows) r.id],
        [
          'all',
          'left',
          'sounds',
          'h2',
          'ep201',
          'ep202',
          'ep203',
          'ep204',
          'ep205',
        ],
      );
    });

    test('a season plays once its first episode is done', () {
      expect(converting.conversion.playable, [1]);
      expect(sounds.conversion.playable, isEmpty);
    });
  });

  group('Ready', () {
    test('the checks passed', () {
      final rows = readyRows(ready, _actions());
      expect(_row<UiSettingButton>(rows, 'checks').action, 'All passed');
      expect(_row<UiSettingInfo>(rows, 's1').value, '13 GB');
      expect(
        _row<UiSettingInfo>(rows, 's2').description,
        'Its five episodes for both Jesses take 22 GB.',
      );
      expect(_row<UiSettingButton>(rows, 'play').enabled, isTrue);
    });

    test('nothing to play before a first episode', () {
      final rows = readyRows(found, _actions());
      expect(_row<UiSettingButton>(rows, 'checks').action, 'Not yet');
      expect(_row<UiSettingButton>(rows, 'play').enabled, isFalse);
    });
  });

  test(
    "Settings' Game tab opens the setup's tabs and the folder picker",
    () async {
      final opened = <int>[];
      final tab = gameTab(
        const <int, List<CatalogEntry>>{},
        open: opened.add,
        setup: SetupController(state: const SetupState()),
        confirm: (_, _, _) => opened.add(-2),
        // A game folder with nothing to update, whatever the data folder holds.
        pending: const [],
        pickFolders: () async {
          opened.add(-1);
          return const [];
        },
      );
      expect(
        [for (final r in tab.rows) r.id],
        ['version', 'installs', 'folder', 'import', 'female'],
      );
      for (final r in tab.rows.whereType<UiSettingButton>()) {
        r.onPressed();
      }
      await pumpEventQueue();
      expect(opened, [0, 3, -1, 1]);
    },
  );

  test("Settings' Game tab asks before it removes the female Jesse's "
      'episodes', () {
    final asked = <String>[];
    void Function()? ok;
    final tab = gameTab(
      {
        1: [
          CatalogEntry(
            name: 'ep101_male',
            path: '/g/ep101_male',
            season: 1,
            episodeSet: 'Minecraft101',
            scene: 'adv_x.scene',
            overlays: const {'female': '/g/ep101_female'},
          ),
        ],
      },
      open: (_) {},
      setup: SetupController(state: const SetupState()),
      confirm: (header, message, yes) {
        asked.add('$header: $message');
        ok = yes;
      },
      pending: const [],
    );
    final row = tab.rows.whereType<UiSettingButton>().last;
    expect((row.id, row.action), ('female', 'Remove'));
    row.onPressed();
    expect(asked.single, startsWith('Remove Female Jesse: Lectern deletes'));
    expect(ok, isNotNull);
  });

  for (final (w, h) in const [(1280.0, 720.0), (1920.0, 1048.0)]) {
    for (final MapEntry(key: name, value: (state, tab)) in _states.entries) {
      testWidgets('$name draws at $w by $h', (tester) async {
        tester.view.physicalSize = Size(w, h);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (_, _) => UiActiveInputScope(
              child: UiTheme(
                kit: UiKit.empty(),
                child: setupView(
                  setupPage(state, _actions(), tab: tab, home: home),
                  'none',
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Game Setup'), findsWidgets);
      });
    }
  }
}
