@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/developer_options.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_pages.dart' show menuTextNodes;
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/mods/player_programs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_programs/compile.dart' show CompileException;

import 'mods_fixture.dart';

/// The mods with programs on the Mods page and the page that asks about one.
/// `MCSM_MODS_SHOTS=<folder>` keeps a frame of each state.
void main() {
  final catalog = readCatalog();
  final skip = catalog[2]?.isEmpty ?? true;
  late ModsFixture f;

  /// The texts of the programs that were started.
  late List<String> ran;
  setUp(() {
    f = ModsFixture();
    ran = [];
    PlayerPrograms.shared = PlayerPrograms(
      copies: '${f.root}/.copies',
      run: (m, kernel) async {
        final text = kernel.readAsStringSync();
        if (text == 'broken') {
          // The words of the compiler for a file with some wrong bytes.
          throw CompileException(
            '${kernel.path} does not compile, exit 254. '
            "Error: 'dart:_internal': error: Unexpected tag 103 "
            '(ExtensionType) in SystemHash.hash20, expected declaration',
          );
        }
        ran.add('${m.id} $text');
        return _Program();
      },
    );
  });
  tearDown(() {
    PlayerPrograms.shared = null;
    f.close();
  });

  Future<GameMenuState> openMods(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    bool developer = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (kit, seasons) = (await tester.runAsync(
      () async => (
        (await loadMenuKit(sound: false)).kit,
        {
          for (final MapEntry(key: s, value: l) in catalog.entries)
            if (l.isNotEmpty)
              s: await readMenuSeason(l.first.path, null, menuTextNodes(s)),
        },
      ),
    ))!;
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: UiActiveInputScope(
            child: UiTheme(
              kit: kit,
              child: GameMenu(
                catalog: catalog,
                stores: const {},
                seasons: seasons,
                options: PlayerOptions(
                  inputDevice: InputDevice.auto,
                  pads: const [],
                  renderPrefs: {
                    brightnessKey: '100',
                    if (developer) developerKey: '1',
                  },
                  onInputDevice: (_) {},
                  onRenderPref: (_, _) {},
                  bindings: InputBindings.defaults(),
                  onBindings: (_) {},
                ),
                onStart: (_) {},
                onExit: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final m = tester.state<GameMenuState>(find.byType(GameMenu))
      ..setSettingsTab(settingsTabIds.indexOf('mods'))
      ..open('settings');
    await _settle(tester);
    return m;
  }

  Future<void> down(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await _settle(tester);
  }

  for (final (name, size) in const [
    ('1920x1080', Size(1920, 1080)),
    ('1024x768', Size(1024, 768)),
    ('854x480', Size(854, 480)),
  ]) {
    testWidgets('the rows, a page and the warning at $name', (tester) async {
      f.programs();
      final m = await openMods(tester, size: size);
      final rows = [for (final x in PlayerMods.all()) x.id];
      Future<void> to(String id) async {
        while (m.pages.last != 'settings') {
          m.back();
        }
        m.setSettingsTab(settingsTabIds.indexOf('controls'));
        await _settle(tester);
        m.setSettingsTab(settingsTabIds.indexOf('mods'));
        await _settle(tester);
        await down(tester, 2 + rows.indexOf(id));
      }

      for (final id in rows) {
        await to(id);
        await _shoot(tester, '$name-row-$id');
      }
      m.openMod(PlayerMods.all().firstWhere((x) => x.id == 'better_bows'));
      await _settle(tester);
      await _shoot(tester, '$name-page');
      m.back();
      m.mods.setOn(
        PlayerMods.all().firstWhere((x) => x.id == 'rain_and_fog'),
        true,
      );
      await _settle(tester);
      await _shoot(tester, '$name-warning-confirm');
      await down(tester, 1);
      await _shoot(tester, '$name-warning-second');
      expect(tester.takeException(), isNull);
    }, skip: skip);
  }

  PlayerMod mod(String id) => PlayerMods.all().firstWhere((m) => m.id == id);

  /// Waits until no program is on its way any more.
  Future<void> runs(WidgetTester tester) async {
    final before = ran.length;
    for (var i = 0; i < 100 && ran.length == before; i++) {
      await _settle(tester);
    }
  }

  /// Runs an install from the folder or the zip that the pickers give.
  Future<void> add(WidgetTester tester, GameMenuState m) async {
    await tester.runAsync(() async {
      m.mods.addZip();
      for (var i = 0; i < 400; i++) {
        if (m.popup != null || m.mods.question != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await _settle(tester);
  }

  testWidgets('a mod with a program asks before anything of it runs', (
    tester,
  ) async {
    final from = f.mod(
      'better_bows',
      title: 'Better Bows',
      version: '2.0',
      options: ModsFixture.options,
      program: 'first',
      dir: f.tmp.path,
    );
    // The author's folder has the source too, which is no part of the mod.
    File('$from/program/lib/main.dart')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('void main() {}');
    final m = await openMods(tester);
    m.mods.pickZip = () async => from;
    await add(tester, m);
    expect(m.pages.last, 'settings:program');
    expect(ran, isEmpty);
    await _shoot(tester, 'add-zip');
    // Cancel has the focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(m.pages.last, 'settings');
    expect(PlayerMods.all(), isEmpty);
    expect(Directory(f.root).listSync(), isEmpty);
    // So does the way back.
    await add(tester, m);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(PlayerMods.all(), isEmpty);
    expect(ran, isEmpty);

    await add(tester, m);
    await down(tester, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await runs(tester);
    expect(m.pages.last, 'settings');
    expect(mod('better_bows').runs, isTrue);
    expect(Directory('${f.root}/better_bows/program').existsSync(), isFalse);
    expect(ran, ['better_bows first']);

    // A newer version asks again, and the mark of own work goes with the old
    // files.
    ModTrust.setOwn(mod('better_bows').dir, mod('better_bows').programHash);
    f.mod(
      'better_bows',
      title: 'Better Bows',
      version: '2.1',
      program: 'second',
      dir: f.tmp.path,
    );
    await add(tester, m);
    expect(m.mods.question?.about, contains('You have 2.0.'));
    await _shoot(tester, 'add-replace');
    expect(ran, hasLength(1));
    // The mouse presses the second button.
    await tester.tap(find.byKey(const ValueKey('trust')));
    await runs(tester);
    expect(ran, ['better_bows first', 'better_bows second']);
    expect(ModTrust.isOwn(mod('better_bows').dir), isFalse);

    // One for another version is not added.
    f.mod(
      'better_bows',
      title: 'Better Bows',
      version: '3.0',
      program: 'third',
      programApi: 2,
      dir: f.tmp.path,
    );
    await add(tester, m);
    expect(m.popup?.header, 'Mod Not Added');
    expect(m.popup?.message, contains('for interface 2.'));
    await _shoot(tester, 'add-other-version');
    expect(ran, hasLength(2));
    expect(mod('better_bows').version, '2.1');
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('a changed file is confirmed anew by the switch of its row', (
    tester,
  ) async {
    f.programs();
    File('${f.root}/better_bows/${ModProgram.file}').writeAsStringSync('new');
    final m = await openMods(tester);
    expect(ran, isEmpty);
    await down(tester, 2);
    await _shoot(tester, 'changed-row');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    expect(m.pages.last, 'settings:program');
    expect(
      m.mods.question?.about,
      endsWith('Its file has changed since you confirmed it.'),
    );
    await _shoot(tester, 'changed-warning');
    await down(tester, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await runs(tester);
    expect(ran, ['better_bows new']);
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('a pad works the warning, with Cancel first', (tester) async {
    f.mod('a', title: 'A', program: 'one');
    final m = await openMods(tester);
    final pad = UiPadNavigator();
    Future<void> press(UiPadButtons b) async {
      const frame = Duration(milliseconds: 16);
      pad
        ..update(b, frame)
        ..update(const UiPadButtons(), frame);
      await _settle(tester);
    }

    const down = UiPadButtons(down: true), a = UiPadButtons(accept: true);
    await press(down);
    await press(down);
    // Right turns the mod on, which asks.
    const right = UiPadButtons(right: true);
    await press(right);
    expect(m.pages.last, 'settings:program');
    await press(a);
    expect(m.pages.last, 'settings');
    expect(mod('a').isConfirmed, isFalse);
    await press(right);
    await press(const UiPadButtons(back: true));
    expect(m.pages.last, 'settings');
    expect(ran, isEmpty);
    await press(right);
    await press(down);
    await press(a);
    await runs(tester);
    expect(ran, ['a one']);
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('long names and many episodes stay in the panel', (tester) async {
    f.mod(
      'long',
      title: 'A Mod with a Name That Goes On for Longer than Any Page Has Room',
      version: '10.20.30-beta.4',
      deps: 'ep101, ep102, ep103, ep104, ep105, ep106, ep107, ep108, s2',
      program: 'x',
    );
    final m = await openMods(tester, size: const Size(1024, 768));
    m.mods.setOn(mod('long'), true);
    await _settle(tester);
    await _shoot(tester, 'long-warning');
    for (final id in ['cancel', 'trust']) {
      expect(find.byKey(ValueKey(id)).hitTestable(), findsOneWidget);
    }
    expect(m.pages.last, 'settings:program');
    expect(tester.takeException(), isNull);
  }, skip: skip);

  testWidgets('own work is a row with Developer Options alone', (tester) async {
    f.programs();
    var m = await openMods(tester);
    m.openMod(mod('better_bows'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('ownWork')), findsNothing);
    expect(m.mods.developer, isFalse);
    await tester.pumpWidget(const SizedBox());
    m = await openMods(tester, developer: true);
    m.openMod(mod('better_bows'));
    await _settle(tester);
    await down(tester, 4);
    await _shoot(tester, 'own-work');
    m.mods.setOwn(mod('better_bows'), true);
    File('${f.root}/better_bows/${ModProgram.file}').writeAsStringSync('new');
    m.mods.refresh();
    await _settle(tester);
    expect(ran, ['better_bows runs', 'better_bows new']);
    expect(tester.takeException(), isNull);
  }, skip: skip);
}

final class _Program implements RunningProgram {
  @override
  String? get endReason => null;
  @override
  void Function(String reason)? onEnd;
  @override
  Future<void> stop() async {}
}

final _shot = GlobalKey();

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shoot(WidgetTester tester, String name) async {
  final out = Platform.environment['MCSM_MODS_SHOTS'];
  if (out == null || out.isEmpty) return;
  await tester.runAsync(() async {
    final b =
        _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(out).createSync(recursive: true);
    File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}
