// The one audio output of the setup and the main menu: the outputs that
// the menu's sounds open and close, over outputs of the test's own and a
// synthetic game folder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show AudioCommand, StartEvent;
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_kit_slot.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiKit;

final class _Output implements MenuOutput {
  _Output(this.owner);
  final String owner;
  final commands = <AudioCommand>[];
  bool closed = false;

  @override
  void command(AudioCommand c, {double? at}) => commands.add(c);

  @override
  Future<void> dispose() async => closed = true;

  int get musicStarts => commands
      .whereType<StartEvent>()
      .where(
        (c) =>
            c.path == MenuLook.fromId('s2').ui.music ||
            c.path == MenuLook.fromId('s1').ui.music,
      )
      .length;
}

final _opened = <_Output>[];
Completer<void>? _gate;

Iterable<_Output> get _open => _opened.where((o) => !o.closed);

Future<MenuOutput> _openFake(MenuAudio a) async {
  await _gate?.future;
  final o = _Output(a.owner);
  _opened.add(o);
  return o;
}

/// Lets the outputs that are opening open and the commands go out.
Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

MenuAudio _setup({bool seasonOne = false}) => MenuAudio(
  'setup/ui',
  owner: 'the setup',
  look: MenuLook.fromId(seasonOne ? 's1' : 's2'),
);

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('menu_audio_');
    _opened.clear();
    _gate = null;
    MenuAudio.openOutput = _openFake;
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A game folder with S1's first episode and S2's.
  void folder() {
    for (final (season, name) in [('s1', 'ep101_male'), ('s2', 'ep201_male')]) {
      Directory('${root.path}/$season').createSync(recursive: true);
      File('${root.path}/$season/metadata.yml').writeAsStringSync('# $season');
      Directory('${root.path}/$name').createSync(recursive: true);
      File(
        '${root.path}/$name/metadata.yml',
      ).writeAsStringSync('dependencies: [$season]\n');
      File('${root.path}/$name/manifest.json').writeAsStringSync(
        jsonEncode({
          'season': season,
          'scene': 'adv_scene.scene',
          'profile': {
            'episodeSet': season == 's1' ? 'Minecraft101' : 'Minecraft201',
            'jesse': 'male',
          },
        }),
      );
    }
  }

  group('the sounds', () {
    test('two resumes while the output opens open one output and start the '
        'music once', () async {
      _gate = Completer();
      final a = _setup();
      unawaited(a.resume());
      unawaited(a.resume());
      _gate!.complete();
      await _settle();
      expect(_opened, hasLength(1));
      expect(_opened.single.musicStarts, 1);
    });

    test('a pause while the output opens closes it once it is open', () async {
      _gate = Completer();
      final a = _setup();
      unawaited(a.resume());
      unawaited(a.pause());
      _gate!.complete();
      await _settle();
      expect(_open, isEmpty);
    });
  });

  group("the setup's Play", () {
    test("S2's main menu plays on through the setup's output: one output, "
        'the music started once', () async {
      folder();
      final setup = _setup();
      await setup.resume();
      final k = await loadMenuKit(
        look: MenuLook.fromId('s2'),
        game: root.path,
        own: '${root.path}/none',
        keep: setup,
      );
      await _settle();
      expect(k.audio, same(setup));
      expect(_open.map((o) => o.owner), ['the setup']);
      expect(_opened.single.musicStarts, 1);
    });

    test("S1's main menu closes the setup's output, which plays S2's music, "
        'and opens its own without music', () async {
      folder();
      final setup = _setup();
      await setup.resume();
      final k = await loadMenuKit(
        look: MenuLook.fromId('s1'),
        game: root.path,
        own: '${root.path}/none',
        keep: setup,
      );
      await _settle();
      expect(k.audio, isNot(same(setup)));
      expect(_open.map((o) => o.owner), ['the main menu']);
      expect(_open.single.musicStarts, 0);
    });

    test("before S1's first episode the menu's files of its install give "
        "S1's look its sounds with S1's music", () async {
      final menu = '${root.path}/menu';
      File('$menu/s1/audio/events.json').createSync(recursive: true);
      final setup = _setup(seasonOne: true);
      await setup.resume();
      final k = await loadMenuKit(
        look: MenuLook.fromId('s1'),
        game: '${root.path}/game',
        own: '${root.path}/none',
        menu: menu,
        keep: setup,
      );
      await _settle();
      expect(k.root, '$menu/s1');
      expect(k.audio, same(setup));
      expect(_opened.single.musicStarts, 1);
      // With the season's first episode the kit reads the season, and the
      // sounds of the menu's files, which play S1's music, close.
      folder();
      final then = await loadMenuKit(
        look: MenuLook.fromId('s1'),
        game: root.path,
        own: '${root.path}/none',
        menu: menu,
        keep: setup,
      );
      await _settle();
      expect(then.root, '${root.path}/s1');
      expect(then.audio, isNot(same(setup)));
      expect(_open.single.musicStarts, 0);
    });

    test("before S2's first episode the menu's files of its install give the "
        'kit and the sounds, which play on', () async {
      final menu = '${root.path}/menu';
      File('$menu/s2/audio/events.json').createSync(recursive: true);
      final setup = MenuAudio('$menu/s2', owner: 'the setup');
      await setup.resume();
      final k = await loadMenuKit(
        game: '${root.path}/game',
        own: '${root.path}/none',
        menu: menu,
        keep: setup,
      );
      await _settle();
      expect(k.root, '$menu/s2');
      expect(k.audio, same(setup));
      expect(_opened.single.musicStarts, 1);
    });

    test("a player without sound closes the setup's output", () async {
      folder();
      final setup = _setup();
      await setup.resume();
      final k = await loadMenuKit(
        sound: false,
        game: root.path,
        own: '${root.path}/none',
        keep: setup,
      );
      await _settle();
      expect(k.audio, isNull);
      expect(_open, isEmpty);
    });
  });

  group("the main menu's slot", () {
    /// A slot whose loads wait for [gates] in turn and give sounds that
    /// open at once.
    MenuKitSlot slot(List<Completer<void>> gates) {
      var n = 0;
      return MenuKitSlot((look, keep) async {
        await gates[n++].future;
        final audio = keep ?? MenuAudio('ep201');
        unawaited(audio.resume());
        return (kit: UiKit.empty(), audio: audio, root: 's2');
      });
    }

    test('a load that a later load replaced closes its sounds', () async {
      final gates = [Completer<void>(), Completer<void>()];
      final s = slot(gates);
      final first = s.load(MenuLook.fromId('s2'), showing: () => true);
      final second = s.load(MenuLook.fromId('s2'), showing: () => true);
      gates[1].complete();
      expect(await second, isTrue);
      gates[0].complete();
      expect(await first, isFalse);
      await _settle();
      expect(_opened, hasLength(2));
      // The later load's output opened first and stays open.
      expect(_open.single, same(_opened.first));
    });

    test('a new load closes the sounds of the one before', () async {
      final gates = [Completer<void>()..complete(), Completer<void>()];
      final s = slot(gates);
      await s.load(MenuLook.fromId('s2'), showing: () => true);
      await _settle();
      gates[1].complete();
      await s.load(MenuLook.fromId('s2'), showing: () => true);
      await _settle();
      expect(_opened, hasLength(2));
      expect(_open, hasLength(1));
      expect(_open.single.musicStarts, 1);
    });

    test('sounds that load after the menu was left close', () async {
      final s = slot([Completer<void>()..complete()]);
      expect(await s.load(MenuLook.fromId('s2'), showing: () => false), isTrue);
      await _settle();
      expect(_open, isEmpty);
      // The menu shown again opens them once more.
      await s.audio!.resume();
      expect(_open, hasLength(1));
    });

    test("the setup's sounds kept by the slot play on", () async {
      final setup = _setup();
      await setup.resume();
      final s = slot([Completer<void>()..complete()]);
      await s.load(MenuLook.fromId('s2'), keep: setup, showing: () => true);
      await _settle();
      expect(s.audio, same(setup));
      expect(_opened, hasLength(1));
      expect(_opened.single.musicStarts, 1);
    });

    test('close ends a load that runs and closes its sounds', () async {
      final gate = Completer<void>();
      final s = slot([gate]);
      final load = s.load(MenuLook.fromId('s2'), showing: () => true);
      s.close();
      gate.complete();
      expect(await load, isFalse);
      await _settle();
      expect(_open, isEmpty);
    });
  });
}
