import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:mcsm_vibrant_mod_screens/mcsm_vibrant_mod_screens.dart';
import 'package:yaml/yaml.dart';

final _look = Directory('../../look').absolute.uri.normalizePath().toFilePath();

String _read(String file) => File('$_look/$file').readAsStringSync();

class _Jumps extends ChangeNotifier implements UiJumps {
  final steps = <UiJump>[];
  final starts = <int>[];
  @override
  Listenable get changes => this;
  @override
  List<String>? scenes = ['Beacon Town', 'Map Shop', 'Sea Temple Ocean'];
  @override
  int? at = 1;
  @override
  String? busy, note;
  @override
  void jump(UiJump step) => steps.add(step);
  @override
  void start(int i) => starts.add(i);
  void tell(void Function() f) {
    f();
    notifyListeners();
  }
}

class _Host implements UiToolHost, UiOptions {
  @override
  final ValueNotifier<String?> scene = ValueNotifier('adv_beaconTown');
  @override
  final ValueNotifier<UiShot?> shot = ValueNotifier(null);
  @override
  final ValueNotifier<String?> lookEntry = ValueNotifier(null);
  @override
  bool displayValues = false;
  @override
  final ValueNotifier<bool> held = ValueNotifier(false);
  @override
  void hold(bool on) => held.value = on;
  @override
  final prefs = {FrameLooks.key: vibrantId};
  int refreshes = 0;
  bool closed = false;

  @override
  UiOptions get options => this;
  @override
  void setPref(String key, String? value) =>
      value == null ? prefs.remove(key) : prefs[key] = value;
  @override
  void refreshLook() => refreshes++;
  @override
  final _Jumps jumps = _Jumps();
  @override
  void close() => closed = true;
  @override
  void open(String page) {}
  @override
  void back() {}
}

/// The fonts of Flutter's own cache. The test's font is far wider than the
/// ones that the player has.
Future<void> _loadFonts() async {
  final bin = File(Platform.resolvedExecutable).parent.path;
  final cache = bin.substring(0, bin.indexOf('/cache/') + 7);
  for (final (family, name) in const [
    ('Roboto', 'Roboto-Regular.ttf'),
    ('MaterialIcons', 'MaterialIcons-Regular.otf'),
  ]) {
    final bytes = File(
      '${cache}artifacts/material_fonts/$name',
    ).readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  late Directory folder;
  late String file;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('look_editor');
    file = '${folder.path}/vibrant/edits.yml';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  const fields = lookFields;

  test('the look takes every value of the editor at its standard', () {
    for (final f in fields) {
      final value = switch (f) {
        NumberField(:final standard) => standard,
        ColourField(:final standard) => standard,
        SwitchField(:final words, :final standard) =>
          words ? standard : (standard ? 1 : 0),
        ChoiceField(:final standard) => standard,
        DirectionField() => const [0.0, 1.0, 0.0],
      };
      final (section, key) = (f.key.split('.').first, f.key.split('.').last);
      VibrantValues.read(
        _read,
        'adv_beaconTown',
        displayValues: false,
        edits: 'scenes: {adv_beaconTown: {$section: {$key: $value}}}',
      );
    }
    expect({for (final f in fields) f.key}, hasLength(fields.length));
  });

  test('the ranges hold the values of every mood and scene', () {
    final scenes = loadYaml(_read(LookLayers.scenesFile)) as Map;
    final outside = <String>{};
    void check(String at, Object? v, num least, num most) {
      if (v is! num || v < least || v > most) outside.add('$at $v');
    }

    for (final scene in scenes.keys) {
      final values = LookLayers.read(
        _read,
        '$scene',
        displayValues: false,
      ).values();
      for (final f in fields) {
        final value = values[f.key]?.$1;
        if (value == null) continue;
        switch (f) {
          case NumberField(:final least, :final most):
            check('$scene ${f.key}', value, least, most);
          case ColourField(:final most):
            for (final c in value as List) {
              check('$scene ${f.key}', c, 0, most);
            }
          case SwitchField() || ChoiceField() || DirectionField():
        }
      }
    }
    expect(outside, isEmpty);
  });

  test(
    'an edit of the scene covers one of its mood and undo takes it back',
    () {
      var changes = 0;
      final edits = LookEdits(file, changed: () => changes++);
      VibrantValues values() => VibrantValues.read(
        _read,
        'adv_rivalTown',
        displayValues: false,
        edits: File(file).existsSync() ? File(file).readAsStringSync() : null,
      );
      final mood = LookLayers.read(
        _read,
        'adv_rivalTown',
        displayValues: false,
      ).mood!;
      final before = values().skyPaint.stars;
      edits
        ..set(EditTarget.mood, mood, 'sky.stars', 3.5)
        ..flush();
      expect(values().skyPaint.stars, 3.5);
      edits
        ..begin()
        ..set(EditTarget.scene, 'adv_rivaltown', 'sky.stars', 2.0)
        ..flush();
      expect(values().skyPaint.stars, 2);
      expect(edits.countOf(EditTarget.scene, 'adv_rivalTown'), 1);
      edits
        ..undo()
        ..flush();
      expect(values().skyPaint.stars, 3.5);
      edits
        ..clear(EditTarget.mood, mood)
        ..flush();
      expect(values().skyPaint.stars, before);
      expect(edits.isEmpty, isTrue);
      expect(changes, 4);
      // Another editor finds what the last one saved.
      edits
        ..set(EditTarget.scene, 'adv_rivalTown', 'sky.warm', [1.0, 0.5, 0.25])
        ..flush();
      final next = LookEdits(file, changed: () {});
      expect(next.text, edits.text);
    },
  );

  test('a colour and a direction come back from their sliders', () {
    for (final c in const [
      [1.0, 0.45, 0.2],
      [0.05, 0.16, 0.7],
      [3.0, 3.0, 3.0],
      [0.2, 0.9, 0.4],
    ]) {
      final (h, s, v) = hsvOf(c);
      final back = colourOf(h, s, v);
      for (var i = 0; i < 3; i++) {
        expect(back[i], closeTo(c[i], 1e-9));
      }
    }
    final (height, turn) = anglesOf(towardOf(24, -135));
    expect(height, closeTo(24, 1e-9));
    expect(turn, closeTo(-135, 1e-9));
  });

  test('every value has its place in one topic', () {
    final seen = <String>{...sunPadKeys};
    for (final t in lookTopics) {
      for (final k in t.keys) {
        expect(seen.add(k), isTrue, reason: k);
      }
      for (final q in t.quick.whereType<QuickScale>()) {
        for (final baked in [false, true]) {
          for (final k in q.partsFor(baked: baked).keys) {
            expect(fieldOf(k).usedIn(baked: baked), isTrue, reason: k);
          }
        }
      }
    }
    expect({for (final f in fields) f.key}.difference(seen), isEmpty);
    final moods = {
      for (final f in Directory('$_look/moods').listSync())
        f.uri.pathSegments.last.replaceFirst('.yml', ''),
    };
    for (final m in moodGroups.values.expand((m) => m)) {
      expect(moods, contains(m));
    }
  });

  test('the editor has the values of the default mood but the named ones', () {
    final all = LookLayers.read(
      _read,
      'adv_beaconTown',
      displayValues: false,
    ).values((l) => l.kind == LookLayerKind.defaults).keys.toSet();
    expect(all.difference({for (final f in fields) f.key, ...sunPadKeys}), {
      'bloom.bright', 'bloom.threshold', 'bloom.knee', //
      'light.zenith', 'light.horizon', //
      'light.ground', 'light.skyline', 'light.bloom_from', //
      'light.reflectance', //
      'water.caustic_cells', 'water.caustic_speed', //
      'water.caustics_below', //
      'shadow.skin_levels', 'shadow.texels', 'shadow.contrast', //
      'exposure.key', 'exposure.lowest', 'exposure.highest', //
      'exposure.brighter', 'exposure.darker', //
      'fog.largest_lamp', 'fog.beam_from', //
      'sky.scene_light', //
      'bounce.ambient', 'bounce.fade', 'bounce.lamps', 'bounce.baked', //
      'bounce.whiten', 'bounce.zenith', 'bounce.horizon', //
      'bounce.ground', 'bounce.day', 'bounce.box', 'bounce.view', //
    });
  });

  test('a master slider finds its place again', () {
    for (final base in [0.0, 0.002, 1.5]) {
      for (final f in [0.25, 1.0, 1.7, 3.0]) {
        if (base == 0 && f < 1) continue;
        final v = QuickScale.value(base, 0.5, f);
        expect(QuickScale.factorOf(base, 0.5, v), closeTo(f, 1e-9));
      }
    }
    expect(QuickScale.factorAt(QuickScale.placeOf(1.7)), closeTo(1.7, 1e-9));
    const sun = [1.2, 1.0, 0.7];
    for (final w in [-1.0, -0.3, 0.0, 0.8]) {
      final v = QuickWarmth.value(sun, w);
      expect(QuickWarmth.warmthOf(sun, v), closeTo(w, 1e-9));
    }
  });

  Future<_Host> show(WidgetTester tester, {bool baked = false}) async {
    tester.view
      ..physicalSize = const Size(380, 1120)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final host = _Host()..displayValues = baked;
    if (baked) host.scene.value = 'adv_templeHub';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: LookEditor(host: host, folder: _look, file: file),
      ),
    );
    return host;
  }

  Finder slider(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(Slider),
  );

  VibrantValues values(String scene, {bool baked = false}) =>
      VibrantValues.read(
        _read,
        scene,
        displayValues: baked,
        edits: File(file).existsSync() ? File(file).readAsStringSync() : null,
      );

  testWidgets('the row above the values goes through the game', (tester) async {
    final host = await show(tester);
    final jumps = host.jumps;
    for (final tip in ['Last scene', 'Last cut', 'Next cut', 'Next scene']) {
      await tester.tap(find.byTooltip(RegExp('^$tip')));
    }
    await tester.tap(find.text('+10 s'));
    await tester.tap(find.text('+1 min'));
    expect(jumps.steps, [
      UiJump.lastScene, UiJump.lastCut, UiJump.nextCut, //
      UiJump.nextScene, UiJump.ahead, UiJump.farAhead,
    ]);
    await tester.tap(find.text('Map Shop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sea Temple Ocean'));
    await tester.pumpAndSettle();
    expect(jumps.starts, [2]);
    // Nothing goes while a jump runs.
    jumps.tell(() => jumps.busy = 'Going to the next cut…');
    await tester.pump();
    await tester.tap(find.text('+10 s'), warnIfMissed: false);
    expect(jumps.steps, hasLength(6));
    expect(find.text('Going to the next cut…'), findsOneWidget);
    jumps.tell(() {
      jumps
        ..busy = null
        ..note = 'A choice is open. Pick an answer to go on.'
        ..scenes = null;
    });
    await tester.pump();
    expect(find.textContaining('A choice is open'), findsOneWidget);
    expect(find.text('Reading the scenes…'), findsOneWidget);
  });

  testWidgets('a drag on the pad moves the sun and undo takes it back', (
    tester,
  ) async {
    final host = await show(tester);
    // The button follows the key of the player.
    host.held.value = true;
    await tester.pump();
    await tester.tap(find.byTooltip('Go on with the game'));
    expect(host.held.value, isFalse);
    final before = values('adv_beaconTown');
    final pad = tester.getRect(find.byKey(const ValueKey('sun pad')));
    await tester.dragFrom(pad.center, Offset(pad.width / 4, pad.height / 4));
    await tester.pump(LookEdits.delay);
    expect(host.refreshes, greaterThan(0));
    final moved = values('adv_beaconTown');
    expect(moved.sunHeight, closeTo(22.5, 3));
    expect(moved.sunTurn, closeTo(90, 8));
    expect(find.text('Reset All (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(LookEdits.delay);
    expect(values('adv_beaconTown').sunHeight, before.sunHeight);
    expect(find.text('No Changes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a master slider keeps a value that was tuned alone', (
    tester,
  ) async {
    await show(tester);
    final base = values('adv_beaconTown').fog;
    await tester.ensureVisible(find.byKey(const ValueKey('Beam Strength')));
    await tester.pump();
    await tester.drag(slider('Beam Strength'), const Offset(30, 0));
    await tester.pump(LookEdits.delay);
    final more = values('adv_beaconTown').fog;
    expect(more.sun, greaterThan(base.sun));
    expect(more.density, base.density);
    expect(find.text('1 change'), findsOneWidget);

    // Without the changes while the button is held.
    final hold = await tester.startGesture(
      tester.getCenter(find.text('Hold for Before')),
    );
    await tester.pump();
    expect(values('adv_beaconTown').fog.sun, base.sun);
    await hold.up();
    await tester.pump();
    expect(values('adv_beaconTown').fog.sun, more.sun);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shot gets a mood and values of its own', (tester) async {
    final host = await show(tester);
    host.shot.value = (camera: 'cam', at: [1, 2, 3], toward: [0, 0, 1]);
    await tester.pump();
    await tester.tap(find.text('This Shot'));
    await tester.pump();
    await tester.tap(find.text('End'));
    await tester.pump();
    await tester.tap(find.text('The End'));
    await tester.pump(LookEdits.delay);
    LookLayers of(String name) => LookLayers.read(
      _read,
      name,
      displayValues: false,
      edits: File(file).readAsStringSync(),
    );
    expect(of('adv_beaconTown/1').mood, 'the_end');
    expect(of('adv_beaconTown').mood, isNot('the_end'));
    expect(find.text('adv_beaconTown, shot 1'), findsOneWidget);
    expect(find.text('Reset All (1)'), findsOneWidget);

    // The next cut goes back to the scene's own mood.
    host.shot.value = (camera: 'cam', at: [50, 2, 3], toward: [0, 0, 1]);
    await tester.pump();
    expect(find.text('No Changes'), findsOneWidget);
    host.shot.value = (camera: 'cam', at: [1.5, 2, 3], toward: [0, 0, 1]);
    await tester.pump();
    await tester.tap(find.text('Reset All (1)'));
    await tester.pump(LookEdits.delay);
    expect(File(file).readAsStringSync(), isNot(contains('adv_beaconTown/1')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a case on the screen is the shot of the editor', (tester) async {
    final host = await show(tester);
    host.shot.value = (camera: 'cam', at: [1, 2, 3], toward: [0, 0, 1]);
    host.lookEntry.value = 'adv_beaconTown/evening';
    await tester.pump();
    expect(find.text('adv_beaconTown, shot evening'), findsOneWidget);
    await tester.tap(find.text('This Shot'));
    await tester.pump();
    await tester.tap(find.text('End'));
    await tester.pump();
    await tester.tap(find.text('The End'));
    await tester.pump(LookEdits.delay);
    final edits = loadYaml(File(file).readAsStringSync()) as Map;
    expect(edits['scenes'], {
      'adv_beaconTown/evening': {'mood': 'the_end'},
    });

    // The next cut ends the case.
    host.lookEntry.value = null;
    await tester.pump();
    expect(find.text('adv_beaconTown'), findsOneWidget);
    // An entry that stands in no file is no case.
    host.lookEntry.value = 'adv_beaconTown/9';
    await tester.pump();
    expect(find.text('adv_beaconTown'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mood has a night of its own', (tester) async {
    await show(tester);
    await tester.tap(find.text('Biomes'));
    await tester.pump();
    await tester.tap(find.text('Pale Garden'));
    await tester.pump(LookEdits.delay);
    final day = values('adv_beaconTown');
    await tester.tap(find.text('Night'));
    await tester.pump(LookEdits.delay);
    LookLayers now() => LookLayers.read(
      _read,
      'adv_beaconTown',
      displayValues: false,
      edits: File(file).readAsStringSync(),
    );
    expect((now().mood, now().time), ('pale_garden', LookTime.night));
    expect(values('adv_beaconTown').sun, lessThan(day.sun));

    // The slider goes to each hour between, and the way back is one step.
    await tester.drag(slider('Time of Day'), const Offset(-60, 0));
    await tester.pump(LookEdits.delay);
    final hour = now().time!.hour;
    expect(hour * 4 % 1, 0);
    expect(hour, inInclusiveRange(1, 23));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(LookEdits.delay);
    expect(now().time, LookTime.night);

    // The whole mood at night has edits of its own.
    await tester.tap(find.textContaining('Mood').last);
    await tester.pump();
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('Beam Strength')),
      100,
      scrollable: list,
    );
    await tester.drag(slider('Beam Strength'), const Offset(30, 0));
    await tester.pump(LookEdits.delay);
    expect(File(file).readAsStringSync(), contains('pale_garden/night:'));
    await tester.scrollUntilVisible(find.text('Day'), -100, scrollable: list);
    await tester.tap(find.text('Day'));
    await tester.pump(LookEdits.delay);
    expect(values('adv_beaconTown').fog.sun, day.fog.sun);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a colour of the fog shows in a mood without fog', (
    tester,
  ) async {
    await show(tester);
    expect(values('adv_beaconTown').fog.ambient, 0);
    final swatch = find.byKey(const ValueKey('swatch fog.colour'));
    await tester.scrollUntilVisible(
      swatch,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(swatch);
    await tester.pump();
    final hue = find.descendant(
      of: find.byKey(const ValueKey('quick fog.colour')),
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(hue.first);
    await tester.drag(hue.first, const Offset(-60, 0));
    await tester.pump(LookEdits.delay);
    final fog = values('adv_beaconTown').fog;
    expect(fog.colour.toSet().length, greaterThan(1));
    expect(fog.ambient, 0.4);
    expect(fog.density, greaterThanOrEqualTo(0.008));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(LookEdits.delay);
    expect(values('adv_beaconTown').fog.ambient, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mood is one tap away', (tester) async {
    final host = await show(tester);
    await tester.tap(find.text('Outdoors'));
    await tester.pump();
    await tester.tap(find.text('Golden Hour'));
    await tester.pump(LookEdits.delay);
    expect(host.refreshes, 1);
    final now = LookLayers.read(
      _read,
      'adv_beaconTown',
      displayValues: false,
      edits: File(file).readAsStringSync(),
    );
    expect(now.mood, 'golden_hour');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene with baked light has its own sun', (tester) async {
    final host = await show(tester, baked: true);
    expect(find.byKey(const ValueKey('sun pad')), findsOneWidget);
    await tester.tap(find.text('Go Back to the Baked Light'));
    await tester.pump(LookEdits.delay);
    expect(host.refreshes, 1);
    expect(values('adv_templeHub', baked: true).relitSun, isNull);
    expect(find.text('Add a New Sun'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every topic opens and a scene without values shows', (
    tester,
  ) async {
    for (final baked in [false, true]) {
      final host = await show(tester, baked: baked);
      for (final t in lookTopics) {
        final title = find.text(t.title);
        await tester.scrollUntilVisible(
          title,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(title);
        await tester.pump();
        final more = find.textContaining('More Values');
        if (more.evaluate().isNotEmpty) {
          await tester.ensureVisible(more);
          await tester.pump();
          await tester.tap(more);
          await tester.pump();
        }
        expect(tester.takeException(), isNull, reason: t.title);
      }
      host.scene.value = 'adv_nowhere';
      await tester.pump();
      expect(tester.takeException(), isNull);
      host.scene.value = null;
      await tester.pump();
      expect(find.text('No 3D scene is on the screen.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
    expect(tester.takeException(), isNull);
  });

  // Writes frames of the editor for a look by eye.
  final shots = Platform.environment['MCSM_SHOTS'];
  testWidgets('shots', skip: shots == null, (tester) async {
    for (final (name, topic) in const [('first', null), ('tune', 'Fog')]) {
      await show(tester);
      if (topic != null) {
        await tester.tap(find.text(topic));
        await tester.pump();
        await tester.drag(slider('Fog Amount'), const Offset(25, 0));
        await tester.pump(LookEdits.delay);
      }
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(LookEditor),
        matchesGoldenFile('$shots/new-$name.png'),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });
}
