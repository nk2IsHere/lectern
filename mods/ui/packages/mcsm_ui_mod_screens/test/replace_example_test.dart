// The example mod with its own prompts and subtitles, mods/examples/
// large_prompts, filled with the facts of the game's screens. The guide shows
// its files.
//
// With REPLACE_SHOTS=<folder> and the converted game it writes its frames there.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

void main() {
  registerUiModScreens();
  final folder = '${mcsmRepo()}/mods/examples/large_prompts';
  final shots = Platform.environment['REPLACE_SHOTS'];

  /// Shows the example's screen for [name] while the game's screen [model] has
  /// [items], and gives its texts.
  Future<List<String>> texts(
    WidgetTester tester,
    String name,
    String screen,
    String model,
    Map<String, Map<String, Object>> items,
  ) async {
    final game = UiModel()..open(model);
    for (final MapEntry(key: item, value: values) in items.entries) {
      game.set(model, item, 'shown', true);
      values.forEach((k, v) => game.set(model, item, k, v));
    }
    final from = UiReplica()..apply(game.takeDelta()!);
    final mine = UiModel()..open('m.$screen');
    final what = UiReplaceables.all[name]!;
    expect(
      what.facts(
        UiScreenContext(from.screens[model]!, (_) {}),
        (item, key, value) => mine.set('m.$screen', item, key, value),
      ),
      isTrue,
    );
    final kit = await tester.runAsync(
      () async => shots == null
          ? UiKit.empty()
          : UiKit(
              await UiAssets.load(
                '${gameDir()}/s2',
                fallbacks: ['${mcsmRepo()}/mods/ui/s2'],
                textures: [...UiSkin.textures, ...uiPadGlyphTextures],
              ),
            ),
    );
    final screens = (await tester.runAsync(
      () => ModScreens.load([
        ModFiles(
          'm',
          file: (path) => File('$folder/$path'),
          list: (sub) => ['$screen.rfwtxt'],
        ),
      ]),
    ))!;
    expect(screens.problems, isEmpty);
    // The game waits at a prompt. An empty screen would end it.
    screens.screens['m.$screen']!.answered = what.answered;
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UiActiveInputScope(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: const Key('all'),
            child: ColoredBox(
              color: const Color(0xFF5A7A5A),
              child: ModScreenLayer(
                screens: screens,
                ui: UiReplica()..apply(mine.takeDelta()!),
                kit: ValueNotifier(kit!),
                screenOf: (s) => Offset.zero & s,
                post: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(screens.problems, isEmpty);
    if (shots != null) {
      final all = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('all')),
      );
      await tester.runAsync(() async {
        final image = await all.toImage();
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File(
          '$shots/$name-${_shots++}.png',
        ).writeAsBytesSync(png.buffer.asUint8List());
      });
    }
    return [
      for (final t in tester.widgetList<UiText>(find.byType(UiText))) t.text,
    ];
  }

  const key = {
    'x': 0.5,
    'y': 0.8,
    'mesh': 'ui_quicktimeEvent_promptKeyboardQ.d3dmesh',
  };

  testWidgets('its subtitle', (tester) async {
    expect(
      await texts(tester, 'subtitle', 'line', 'subtitle', const {
        'ui_subtitle_text': {
          'text': 'A line of its own that is long enough for two of them.',
          'reveal': 1.0,
          'speed': 5.0,
          'textColor': 4294954240.0,
        },
      }),
      ['A line of its own that is long enough for two of them.'],
    );
  });

  testWidgets('its prompts', (tester) async {
    const ring = 'ui_quicktimeEvent_PromptKeyboardQProgress';
    expect(
      await texts(tester, 'prompt', 'prompts', 'qte', const {
        'ui_quicktimeEvent_promptLeft': {
          ...key,
          'tex.$ring': ring,
          'mu.$ring': 0.5,
          'mv.$ring': 0.0,
        },
      }),
      ['Q', 'Wait'],
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is FractionallySizedBox && w.widthFactor == 0.75,
      ),
      findsOneWidget,
    );
    expect(
      await texts(tester, 'prompt', 'prompts', 'qte', const {
        'ui_quicktimeEvent_struggleMash': key,
        'ui_quicktimeEvent_struggleMashProgressFill': {'fill1': 0.25},
        'ui_quicktimeEvent_arrowLeft': {
          'x': 0.2,
          'y': 0.5,
          'yx': -0.2,
          'yy': 0.0,
        },
      }),
      ['Move left', 'Press again and again', 'Q'],
    );
    expect(
      await texts(tester, 'prompt', 'prompts', 'pressAndHold', const {
        'ui_pressAndHold_defaultRingInner': {'x': 0.5, 'y': 0.5},
      }),
      contains('Hold'),
    );
  });

  test('the guide shows the files of the example', () {
    final guide = File('${mcsmRepo()}/docs/modding.md').readAsStringSync();
    for (final f in ['line', 'prompts']) {
      expect(
        guide,
        contains(File('$folder/screens/$f.rfwtxt').readAsStringSync()),
      );
    }
  });
}

int _shots = 0;
