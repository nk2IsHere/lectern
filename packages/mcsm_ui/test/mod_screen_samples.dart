// Sample screens of a mod for the tests, and the helpers that open them.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

/// A page of rows, a slider, buttons and a legend.
const pageSample = '''
import core;
import lectern;

widget root = Stack(children: [
  Positioned(start: 135.0, top: 60.0, child: Text(text: data.page.title, style: "title")),
  Positioned(start: 135.0, top: 190.0, child: Column(
    crossAxisAlignment: "start",
    children: [
      ListRow(label: "Show the clock", value: data.clock.text, onStep: event "step" { item: "clock" }),
      ListRow(label: "Best run", value: data.best.text, onPress: event "best" { item: "best" }),
      ListRow(label: "Locked until chapter 3", value: "-", enabled: false),
      Slider(label: "Size", value: data.size.value, min: 1, max: 5, step: 0.5,
        onChange: event "size" { item: "size" }),
      SizedBox(height: 24.0),
      Row(children: [
        Button(label: "Reset", width: 280, onPress: event "reset" { item: "reset" }),
        SizedBox(width: 24.0),
        Button(label: "Delete all runs", color: 0xFFC04040, onPress: event "delete" { item: "delete" }),
        SizedBox(width: 24.0),
        Button(label: "Locked", enabled: false),
      ]),
    ],
  )),
  Positioned(end: 80.0, top: 190.0, child: Panel(look: "window", width: 640, padding: [40.0], child: Column(
    crossAxisAlignment: "start",
    children: [
      Text(text: "Best run", style: "header"),
      SizedBox(height: 16.0),
      Text(text: ["Chapter ", data.best.chapter, " in ", data.best.text, ". The next one starts at the temple."],
        style: "body", width: 560),
      SizedBox(height: 24.0),
      Picture(name: "map", width: 256, height: 128, nearest: true),
    ],
  ))),
  Positioned(start: 135.0, bottom: 60.0, child: Legend(entries: [
    { label: "Select", input: "press" },
    { label: "Change", input: "sides" },
    { label: "Back", input: "back" },
  ])),
]);
''';

/// A chart of nodes and lines from the lists `nodes` and `lines`.
const chartSample = '''
import core;
import lectern;

widget root = Stack(children: [
  SizedBoxExpand(child: Panel(color: 0xE0101010, padding: [0.0], child:
    PanZoom(width: data.chart.width, height: data.chart.height, x: data.chart.x, y: data.chart.y,
      scale: 1, minScale: 0.2, maxScale: 2, children: [
        ...for l in data.lines:
          Line(x1: l.x1, y1: l.y1, x2: l.x2, y2: l.y2, width: 6,
            color: switch l.taken { true: 0xFFFFD866, default: 0xFF606060 }),
        ...for n in data.nodes:
          Positioned(start: n.x, top: n.y, child:
            Button(label: n.label, width: 300, height: 90,
              color: switch n.taken { true: 0xFF58A840, default: 0xFFFFFFFF },
              onPress: event "open" { item: n.id })),
      ]))),
  Positioned(start: 60.0, top: 40.0, child: Text(text: "Choices of this episode", style: "title")),
  Positioned(start: 60.0, bottom: 40.0, child: Legend(entries: [
    { label: "Open", input: "press" },
    { label: "Zoom", input: "zoom" },
    { label: "Back", input: "back" },
  ])),
]);
''';

/// A small panel at the screen's edge while the game runs.
const hudSample = '''
import core;
import lectern;

widget root = Align(alignment: { x: 1.0, y: -1.0 }, child: Padding(padding: [40.0], child:
  Panel(look: "plain", width: 420, padding: [24.0, 16.0], child: Column(
    mainAxisSize: "min", crossAxisAlignment: "stretch",
    children: [
      Text(text: ["Coins: ", data.coins.count], style: "label"),
      SizedBox(height: 12.0),
      Button(label: "Spend one", onPress: event "spend" { item: "coins" }),
    ]))));
''';

/// The model of [chartSample] with [count] nodes, each joined to its parent.
UiModel chartModel(int count, {String screen = 'chart.main'}) {
  final m = UiModel()..open(screen);
  void set(String item, Map<String, Object> v) =>
      v.forEach((k, v) => m.set(screen, item, k, v));
  final at = <Offset>[];
  for (var i = 0; i < count; i++) {
    final depth = (i + 1).bitLength - 1;
    final place = i + 1 - (1 << depth);
    at.add(
      Offset(100 + depth * 460.0, 80 + (place + 0.5) * 8192 / (1 << depth)),
    );
    final taken = place == 0 && depth < 4;
    set('nodes#$i', {
      'x': at[i].dx,
      'y': at[i].dy,
      'label': i == 0 ? 'Start' : 'Choice $i',
      'taken': taken,
    });
    if (i == 0) continue;
    final from = at[(i - 1) ~/ 2];
    set('lines#$i', {
      'x1': from.dx + 290,
      'y1': from.dy + 45,
      'x2': at[i].dx + 10,
      'y2': at[i].dy + 45,
      'taken': taken,
    });
  }
  set('chart', {
    'width': 100.0 + 460 * count.bitLength,
    'height': 8400.0,
    'x': 2100.0,
    'y': 4141.0,
  });
  return m;
}

/// Writes [files] of a mod and loads its screens as a session does.
Future<ModScreens> loadMod(
  WidgetTester tester,
  String id,
  Map<String, Object> files,
) async => (await tester.runAsync(() async {
  final dir = Directory.systemTemp.createTempSync('mod_screens');
  addTearDown(() => dir.deleteSync(recursive: true));
  files.forEach((path, content) {
    final f = File('${dir.path}/$path')..parent.createSync(recursive: true);
    content is String
        ? f.writeAsStringSync(content)
        : f.writeAsBytesSync(content as List<int>);
  });
  return ModScreens.load([
    ModFiles(
      id,
      file: (p) {
        final f = File('${dir.path}/$p');
        return f.existsSync() ? f : null;
      },
      list: (folder) {
        final d = Directory('${dir.path}/$folder');
        return [
          if (d.existsSync())
            for (final e in d.listSync()) e.uri.pathSegments.last,
        ];
      },
    ),
  ]);
}))!;

/// Follows [model] with a replica.
final class Follow {
  Follow(this.model) {
    ui.apply(model.takeDelta()!);
  }

  final UiModel model;
  final ui = UiReplica();
  final events = <UiEvent>[];

  void send() {
    if (model.takeDelta() case final d?) ui.apply(d);
  }

  /// The screens as the pause menu shows one.
  Widget keys(ModScreens mods, String name, {VoidCallback? onBack}) =>
      ModScreenView(
        screens: mods,
        screen: mods.screens[name]!,
        ui: ui,
        post: events.add,
        keys: true,
        onBack: onBack,
      );

  /// The layer of the open ones over the game.
  Widget layer(ModScreens mods, UiKit kit, {bool Function()? pointer}) =>
      ModScreenLayer(
        screens: mods,
        ui: ui,
        kit: ValueNotifier(kit),
        screenOf: (s) => Offset.zero & s,
        post: events.add,
        pointer: pointer,
      );
}

/// The app around a screen without a window's chrome.
Widget host(Widget child, {UiKit? kit}) => WidgetsApp(
  color: const Color(0xFF000000),
  builder: (_, _) => UiActiveInputScope(
    child: UiTheme(kit: kit ?? UiKit.empty(), child: child),
  ),
);
