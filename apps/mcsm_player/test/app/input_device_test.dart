import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/launch/launcher.dart';
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

/// The launcher's Input choice: Auto, keyboard and mouse, or one controller.
void main() {
  const xbox = PadDevice(
    uuid: '030000005e040000130b000001050000',
    name: 'Xbox Wireless Controller',
  );
  const xbox2 = PadDevice(
    uuid: '030000005e040000130b000001050000',
    nth: 1,
    name: 'Xbox Wireless Controller',
  );
  const sense = PadDevice(
    uuid: '030000004c050000e60c000000010000',
    name: 'DualSense Wireless Controller',
  );

  test('--input-device: auto by default; kbm reads no pads; pad, pad:<name '
      'or number>; unattended runs read none', () {
    final a = PlayerArgs.parse(['--slice=/s']);
    expect(
      (a.inputDevice, a.inputDeviceGiven, a.readPads),
      (InputDevice.auto, false, true),
    );
    final k = PlayerArgs.parse(['--slice=/s', '--input-device=kbm']);
    expect(
      (k.inputDevice.kind, k.inputDeviceGiven, k.readPads),
      (InputKind.kbm, true, false),
    );
    final p = PlayerArgs.parse(['--slice=/s', '--input-device=pad']);
    expect(
      (p.inputDevice.kind, p.inputDevice.specific),
      (InputKind.pad, false),
    );
    final n = PlayerArgs.parse(['--slice=/s', '--input-device=pad:dualsense']);
    expect((n.inputDevice.match, n.inputDevice.specific), ('dualsense', true));
    final b = PlayerArgs.parse([
      '--slice=/s',
      '--background=on',
      '--input-device=pad',
    ]);
    expect((b.inputDevice.kind, b.readPads), (InputKind.pad, false));
    for (final bad in ['mouse', 'pad:', 'controller']) {
      expect(
        () => PlayerArgs.parse(['--slice=/s', '--input-device=$bad']),
        throwsA(isA<UsageError>()),
      );
    }
  });

  test('a chosen pad: by GUID and place, else by name; a name or number '
      'from the command line; a bare pad reads any', () {
    const chosen = InputDevice(InputKind.pad, pad: xbox2);
    expect(chosen.resolve([xbox, xbox2, sense]), xbox2);
    // Only one Xbox pad now: the first of that name.
    expect(chosen.resolve([sense, xbox]), xbox);
    expect(chosen.resolve([sense]), isNull);
    expect(InputDevice.parse('pad:2')!.resolve([xbox, sense]), sense);
    expect(InputDevice.parse('pad:DualSense')!.resolve([xbox, sense]), sense);
    expect(InputDevice.parse('pad:9')!.resolve([xbox]), isNull);
    expect(InputDevice.parse('pad')!.resolve([xbox]), isNull);
    expect(InputDevice.parse('pad')!.specific, isFalse);
  });

  test('the choice is kept across launches', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_launcher');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/launcher.json';
    expect(LauncherSettings(path).inputDevice, InputDevice.auto);
    LauncherSettings(path).inputDevice = const InputDevice(
      InputKind.pad,
      pad: sense,
    );
    final back = LauncherSettings(path).inputDevice;
    expect(back.kind, InputKind.pad);
    expect(back.pad, sense);
    expect(back.pad!.name, sense.name);
    LauncherSettings(path).inputDevice = InputDevice.kbm;
    expect(LauncherSettings(path).inputDevice, InputDevice.kbm);
    File(path).writeAsStringSync('not json');
    expect(LauncherSettings(path).inputDevice, InputDevice.auto);
  });

  testWidgets('the launcher lists the devices and reports a pick', (t) async {
    // Real fonts, so the picture can be looked at.
    final root = Platform.environment['FLUTTER_ROOT'];
    for (final (family, path) in [
      ('Arial', '/System/Library/Fonts/Supplemental/Arial.ttf'),
      if (root != null)
        (
          'MaterialIcons',
          '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ),
    ]) {
      final font = File(path);
      if (!font.existsSync()) continue;
      await (FontLoader(family)..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    t.view.physicalSize = const Size(1000, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var device = InputDevice.auto;
    var pads = [xbox, sense];
    final key = GlobalKey();
    Future<void> pump() => t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark(useMaterial3: true).copyWith(
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Arial'),
          ),
          home: Launcher(
            gameSaves: const [],
            debugSaves: const [],
            debugMenu: const [],
            inputDevice: device,
            pads: pads,
            onInputDevice: (d) => device = d,
            onNewGame: (_) {},
            onContinue: (_) {},
            onDebugSave: (_) {},
            onDebugEntry: (_) {},
          ),
        ),
      ),
    );
    await pump();
    await t.tap(find.byType(DropdownButton<InputDevice>));
    await t.pumpAndSettle();
    for (final label in [
      'Keyboard and Mouse',
      'Xbox Wireless Controller',
      'DualSense Wireless Controller',
    ]) {
      expect(find.text(label), findsWidgets);
    }
    await t.tap(find.text('DualSense Wireless Controller').last);
    await t.pumpAndSettle();
    expect(device.kind, InputKind.pad);
    expect(device.pad, sense);
    await pump();
    expect(find.textContaining('controller prompts'), findsOneWidget);
    // The DualSense goes away: kept as the choice, marked not connected.
    pads = [xbox];
    await pump();
    expect(
      find.text('DualSense Wireless Controller (not connected)'),
      findsOneWidget,
    );
    // MCSM_LAUNCHER_PNG=<file>: the picture of the launcher with its list
    // open (to look at).
    if (Platform.environment['MCSM_LAUNCHER_PNG'] case final out?) {
      pads = [xbox, sense];
      await pump();
      await t.tap(find.byType(DropdownButton<InputDevice>));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}
