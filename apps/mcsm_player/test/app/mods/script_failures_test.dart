// A mod's screen that fails in the place of one of ours. The player gets ours
// back at once and the Mods page has the reason. A prompt matters most, since a
// missed one can kill Jesse.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_player.dart';
import 'package:mcsm_player/src/app/mods/programs/window_display.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';
import 'package:mcsm_player/src/app/session/player_mod_screens.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';

import 'fake_session.dart';

/// Shows a press well, breaks at a struggle and forgets the arrows.
const _prompts = '''
import core;
import lectern;
widget prompt = switch args.kind {
  "press": Text(text: ["Press ", args.input]),
  "mash": SizedBox(width: -40.0, height: 10.0),
  default: SizedBox(),
};
widget root = Stack(children: [
  ...for p in data.prompts:
    Place(x: p.x, y: p.y, child: prompt(kind: p.kind, input: p.input)),
]);
''';

/// A program that draws the prompts itself.
final class _Program extends Player {
  _Program(this.draws);

  final void Function(ScreenValues v, Drawing to) draws;

  @override
  List<String> get screens => const ['ask'];

  @override
  Map<String, String> get replaces => const {
    'prompt': 'ask',
    // Neither of these can be.
    'popup': 'ask',
    'map': 'ask',
  };

  @override
  void drawScreen(String name, ScreenValues values, Drawing to) =>
      draws(values, to);
}

void main() {
  registerUiModScreens();
  late Directory tmp;
  late String root, slice;
  late PlayerScripts scripts;
  late FakeSession session;

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    ModScreenErrors.install();
    tmp = Directory.systemTemp.createTempSync('script_failures');
    root = slashed(tmp.path);
    write('game/s9/metadata.yml', 'order: 1\n');
    write('game/ep901/metadata.yml', 'dependencies: [s9]\n');
    slice = '$root/game/ep901';
    PlayerMods.shipped = false;
    PlayerMods.root = '$root/mods';
    scripts = PlayerScripts(log: (_) {});
  });

  tearDown(() {
    scripts.flush();
    SessionModErrors.dropPlayer();
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    UiAssets.worldDrawn.value = const {};
    tmp.deleteSync(recursive: true);
  });

  /// Turns on a mod whose script is [player] and whose screen `own` is
  /// [screen], and opens an episode with it.
  Future<void> open(WidgetTester tester, String player, String screen) async {
    write(
      'mods/one/metadata.yml',
      'title: one\nversion: "1.0"\napi: 1\ndependencies: [s9]\n'
          'player: [menus]\n',
    );
    write('mods/one/screens/own.rfwtxt', screen);
    write('mods/one/player.lua', 'local Player = ...\n$player');
    PlayerMods.setOn('one', true);
    session = FakeSession(slice);
    scripts.menuShown();
    scripts.opened(session);
    session.screens = (await tester.runAsync(
      () => loadPlayerModScreens(
        slice,
        errors: SessionModErrors(slice),
        log: (_) {},
      ),
    ))!;
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final kit = ValueNotifier(UiKit.empty());
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            UiLayer(
              ui: session.uis.single.$2,
              kit: kit,
              screenOf: (s) => Offset.zero & s,
              post: (_) {},
              standIns: scripts.screens.standIns,
            ),
            UiLayer(
              ui: scripts.screens.ui,
              kit: kit,
              screenOf: (s) => Offset.zero & s,
              post: (_) {},
            ),
            ModScreenLayer(
              screens: session.screens,
              ui: scripts.screens.ui,
              kit: kit,
              screenOf: (s) => Offset.zero & s,
              post: scripts.screens.post,
            ),
          ],
        ),
      ),
    );
  }

  /// One frame of the display.
  Future<void> frame(WidgetTester tester) async {
    scripts.frame(1 / 60);
    await tester.pump(const Duration(milliseconds: 16));
  }

  /// The game shows the prompt [agent] and hides the others.
  void show(String? agent, [Map<String, Object> values = const {}]) =>
      session.game((m) {
        m.open('qte');
        for (final a in [
          'ui_quicktimeEvent_promptLeft',
          'ui_quicktimeEvent_arrowUp',
          'ui_quicktimeEventInworld_struggleMash',
        ]) {
          m
            ..set('qte', a, 'shown', a == agent)
            ..set('qte', a, 'mesh', 'ui_quicktimeEvent_promptKeyboardQ.d3dmesh')
            ..set('qte', a, 'x', 0.5)
            ..set('qte', a, 'y', 0.5);
        }
        if (agent == null) return;
        values.forEach((k, v) => m.set('qte', agent, k, v));
      });

  /// Whether our own screen of the prompts is in the UI layer.
  bool ours(WidgetTester tester) => find
      .byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_Run',
      )
      .evaluate()
      .isNotEmpty;

  Finder text(String t) =>
      find.byWidgetPredicate((w) => w is UiText && w.text == t);

  /// The reason that the Mods page has.
  String problem() => PlayerMods.errors()['one']?.text ?? '';

  testWidgets('a prompt with a mistake', (tester) async {
    await open(tester, 'Player.Replace("prompt", "own")', _prompts);
    show('ui_quicktimeEvent_promptLeft');
    await frame(tester);
    await frame(tester);
    expect(text('Press q'), findsOneWidget);
    expect(ours(tester), isFalse);
    expect(problem(), isEmpty);

    show('ui_quicktimeEventInworld_struggleMash', {'world': true});
    scripts.frame(1 / 60);
    // The game's own prompt in the scene makes room for the mod's.
    expect(
      UiAssets.worldDrawn.value,
      contains('ui_quicktimeEventInworld_struggleMash'),
    );
    final before = FlutterError.onError;
    FlutterError.onError = (_) {};
    await tester.pump(const Duration(milliseconds: 16));
    // The mistake showed as the struggle was laid out. The next frame has ours,
    // also when the game has no new one by then.
    await tester.pump(const Duration(milliseconds: 16));
    FlutterError.onError = before;
    expect(ours(tester), isTrue);
    expect(UiAssets.worldDrawn.value, isEmpty);
    expect(problem(), contains('screens/own.rfwtxt'));
    // It stays with ours until the episode starts again.
    show('ui_quicktimeEvent_promptLeft');
    await frame(tester);
    await frame(tester);
    expect(ours(tester), isTrue);
    expect(text('Press q'), findsNothing);
  });

  testWidgets('a prompt that the mod forgot', (tester) async {
    await open(tester, 'Player.Replace("prompt", "own")', _prompts);
    show('ui_quicktimeEvent_arrowUp');
    var frames = 0;
    for (; frames < 60 && !ours(tester); frames++) {
      await frame(tester);
    }
    // After 0.3 seconds, and the player had the prompt again.
    expect(frames, inInclusiveRange(18, 22));
    expect(problem(), contains('drew nothing'));
  });

  testWidgets('a prompt outside of the view', (tester) async {
    // The camera of a real struggle looks elsewhere for a while.
    await open(tester, 'Player.Replace("prompt", "own")', _prompts);
    show('ui_quicktimeEvent_promptLeft', {'x': 0.4, 'y': 1.4});
    for (var i = 0; i < 60; i++) {
      await frame(tester);
    }
    expect(ours(tester), isFalse);
    expect(problem(), isEmpty);
  });

  testWidgets('a script that stops', (tester) async {
    await open(tester, '''
Player.Replace("prompt", "own")
Player.On("cut", function() while true do end end)
''', _prompts);
    show('ui_quicktimeEvent_promptLeft');
    session.camera = 'one';
    await frame(tester);
    await frame(tester);
    expect(ours(tester), isFalse);
    session.camera = 'two';
    await frame(tester);
    await frame(tester);
    expect(ours(tester), isTrue);
    expect(text('Press q'), findsNothing);
    expect(problem(), isNotEmpty);
  });

  testWidgets('a screen that may be empty', (tester) async {
    await open(
      tester,
      'Player.Replace("reticle", "own")',
      'import core;\nwidget root = SizedBox();',
    );
    session.game(
      (m) => m
        ..open('reticle')
        ..set('reticle', 'ui_reticle_cursorDefault', 'shown', true),
    );
    for (var i = 0; i < 60; i++) {
      await frame(tester);
    }
    expect(scripts.screens.standIns.has('reticle'), isTrue);
    expect(problem(), isEmpty);
  });

  group('a program', () {
    final log = <String>[];

    Future<void> start(
      WidgetTester tester,
      void Function(ScreenValues v, Drawing to) draws,
    ) async {
      log.clear();
      await open(tester, '', _prompts);
      final player = ModPlayer(
        'one',
        (orders) => PlayerHost.direct(
          () => _Program(draws),
          orders,
          folders: const ModFolders(own: '', data: '', cache: ''),
          log: log.add,
        ),
        folder: '',
        window: WindowDisplay(offscreen: true),
        log: log.add,
      );
      addTearDown(player.leave);
    }

    void words(ScreenValues v, Drawing to) => v.each('prompts', (p) {
      final x = v.number(p, 'x') * to.width, y = v.number(p, 'y') * 1080;
      to.text('Now ${v.text(p, 'input')}', x, y);
    });

    testWidgets('draws the prompts', (tester) async {
      await start(tester, words);
      expect(log, [
        'mod one: it cannot replace popup, it has buttons, which a drawing '
            'has not',
        'mod one: it cannot replace map, Lectern has no such screen',
      ]);
      show('ui_quicktimeEvent_promptLeft');
      await frame(tester);
      await frame(tester);
      expect(text('Now q'), findsOneWidget);
      expect(ours(tester), isFalse);
      // It goes with its prompt and with its mod.
      show(null);
      await frame(tester);
      await frame(tester);
      expect(text('Now q'), findsNothing);
      DrawnStandIns.unregister('one');
      show('ui_quicktimeEvent_promptLeft');
      await frame(tester);
      await frame(tester);
      expect(ours(tester), isTrue);
    });

    testWidgets('fails while it draws', (tester) async {
      await start(tester, (v, to) {
        words(v, to);
        v.each('prompts', (p) {
          if (v.text(p, 'kind') == 'mash') throw StateError('no');
        });
      });
      show('ui_quicktimeEvent_promptLeft');
      await frame(tester);
      await frame(tester);
      expect(text('Now q'), findsOneWidget);
      show('ui_quicktimeEventInworld_struggleMash');
      await frame(tester);
      await tester.pump(const Duration(milliseconds: 16));
      expect(ours(tester), isTrue);
      expect(problem(), startsWith('ask: '));
      expect(log.last, contains('Bad state: no'));
      // The next episode tries it again.
      scripts.closed(session);
      session = FakeSession(slice)..screens = session.screens;
      scripts.opened(session);
      show('ui_quicktimeEvent_promptLeft');
      scripts.frame(0.1);
      expect(scripts.screens.standIns.has('qte'), isTrue);
    });

    testWidgets('draws nothing', (tester) async {
      await start(tester, (v, to) {});
      show('ui_quicktimeEvent_arrowUp');
      var frames = 0;
      for (; frames < 60 && !ours(tester); frames++) {
        await frame(tester);
      }
      expect(frames, inInclusiveRange(18, 22));
      expect(problem(), contains('drew nothing'));
    });
  });
}
