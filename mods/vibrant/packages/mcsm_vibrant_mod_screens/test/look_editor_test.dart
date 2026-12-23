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

class _Host implements UiToolHost, UiOptions {
  @override
  final ValueNotifier<String?> scene = ValueNotifier('adv_beaconTown');
  @override
  bool displayValues = false, paused = false;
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
  void close() => closed = true;
  @override
  void open(String page) {}
  @override
  void back() {}
}

void main() {
  late Directory folder;
  late String file;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('look_editor');
    file = '${folder.path}/vibrant/edits.yml';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  final fields = [for (final g in lookGroups) ...g.fields];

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
        'adv_beaconTown',
        displayValues: false,
        edits: File(file).existsSync() ? File(file).readAsStringSync() : null,
      );
      final mood = LookLayers.read(
        _read,
        'adv_beaconTown',
        displayValues: false,
      ).mood!;
      final before = values().skyPaint.stars;
      edits
        ..set(EditTarget.mood, mood, 'sky.stars', 3.5)
        ..flush();
      expect(values().skyPaint.stars, 3.5);
      edits
        ..begin()
        ..set(EditTarget.scene, 'adv_beacontown', 'sky.stars', 2.0)
        ..flush();
      expect(values().skyPaint.stars, 2);
      expect(edits.countOf(EditTarget.scene, 'adv_beaconTown'), 1);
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
        ..set(EditTarget.scene, 'adv_beaconTown', 'sky.warm', [1.0, 0.5, 0.25])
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

  Future<_Host> show(WidgetTester tester, {bool baked = false}) async {
    tester.view
      ..physicalSize = const Size(380, 1200)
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

  testWidgets('a slider reaches the file and the frames', (tester) async {
    final host = await show(tester);
    final slider = find.descendant(
      of: find.byKey(const ValueKey('light.sun_height')),
      matching: find.byType(Slider),
    );
    await tester.drag(slider, const Offset(60, 0));
    await tester.pump(LookEdits.delay);
    expect(host.refreshes, greaterThan(0));
    final edited = loadYaml(File(file).readAsStringSync()) as Map;
    final height =
        ((edited['scenes'] as Map)['adv_beaconTown'] as Map)['light'] as Map;
    expect(height['sun_height'], greaterThan(0));
    expect(find.text('1 change here'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(LookEdits.delay);
    expect(find.text('No changes here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene with baked light has its own sun', (tester) async {
    final host = await show(tester, baked: true);
    expect(find.text('Direction'), findsOneWidget);
    await tester.tap(find.text('Go Back to the Baked Light'));
    await tester.pump(LookEdits.delay);
    expect(host.refreshes, 1);
    final values = VibrantValues.read(
      _read,
      'adv_templeHub',
      displayValues: true,
      edits: File(file).readAsStringSync(),
    );
    expect(values.relitSun, isNull);
    expect(find.text('Add a New Sun'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Writes a frame of the editor for a look by eye, with the fonts of the
  // system in the place of the test's blocks.
  final shots = Platform.environment['MCSM_SHOTS'];
  testWidgets('shots', skip: shots == null, (tester) async {
    await tester.runAsync(() async {
      final flutter = Platform.environment['FLUTTER_ROOT'];
      final fonts = '$flutter/bin/cache/artifacts/material_fonts';
      for (final (family, name) in const [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      ]) {
        final bytes = File('$fonts/$name').readAsBytesSync();
        final loader = FontLoader(family)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
    });
    for (final baked in [false, true]) {
      await show(tester, baked: baked);
      await tester.tap(find.text('Sky'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('swatch sky.warm')));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(LookEditor),
        matchesGoldenFile('$shots/editor-${baked ? 'one' : 'two'}.png'),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('every group opens and a scene without values shows', (
    tester,
  ) async {
    final host = await show(tester);
    for (final g in lookGroups.skip(1)) {
      await tester.scrollUntilVisible(
        find.text(g.title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(g.title));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: g.title);
    }
    expect(tester.takeException(), isNull);
    host.scene.value = 'adv_nowhere';
    await tester.pump();
    expect(tester.takeException(), isNull);
    host.scene.value = null;
    await tester.pump();
    expect(find.text('No 3D scene is on the screen.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
