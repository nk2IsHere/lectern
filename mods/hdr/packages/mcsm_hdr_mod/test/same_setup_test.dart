// The setup page of the mod's program (mods/hdr/screens/setup.rfwtxt) shows
// the same as the built-in one, step by step to one level of 255, with the S2 season's
// textures. MCSM_UI_SHOTS set to a folder writes both.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hdr_program/src/hdr.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_hdr_mod/mcsm_hdr_mod.dart';
import 'package:mcsm_hdr_mod/src/hdr_pattern.dart' show halfImage;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../../../../../packages/mcsm_ui/test/shots.dart' show seasonTwo;

const _facts = {
  'supported': true,
  'potential': 4.0,
  'current': 2.0,
  'paperWhite': 203.0,
  'peak': 1000.0,
};

/// An image that shows half floats of 0 to 4 as 8 bits, and equal values as
/// equal pixels.
ui.Image _image(ByteData halves, int width, int height) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder), paint = Paint()..isAntiAlias = false;
  for (var y = 0; y < height; y++) {
    var from = 0;
    int at(int x) {
      final v = halfValue(halves.getUint16((y * width + x) * 8, Endian.host));
      return (v / 4 * 255).round().clamp(0, 255);
    }

    for (var x = 1; x <= width; x++) {
      if (x < width && at(x) == at(from)) continue;
      final g = at(from);
      paint.color = Color.fromARGB(255, g, g, g);
      canvas.drawRect(
        Rect.fromLTRB(from + 0.0, y + 0.0, x + 0.0, y + 1.0),
        paint,
      );
      from = x;
    }
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

/// The built-in page with its options.
class _BuiltIn implements UiOptions {
  _BuiltIn() {
    display.settings(prefs);
  }

  final display = HdrDisplay(enabled: true, environment: const {});
  late final page = HdrSettings(display).page(hdrSetupPage, this)!;
  bool shown = true;

  @override
  final prefs = <String, String>{hdrKey: '1'};

  @override
  void setPref(String key, String? value) {
    value == null ? prefs.remove(key) : prefs[key] = value;
    display.settings({...prefs});
  }

  @override
  void open(String page) {}
  @override
  void back() => shown = false;
}

/// The page of the mod's program with its options.
class _Program implements PlayerOrders {
  _Program(this.screens, {required bool nits}) {
    host = PlayerHost.direct(Hdr.new, this, log: fail)
      ..display(
        Display(
          nits: nits,
          canShowHdr: true,
          headroom: 4,
          headroomNow: 2,
          paperWhite: 203,
          peak: 1000,
        ),
      )
      ..options(prefs);
    host.settings('display').last.set(0);
  }

  final ModScreens screens;
  late final PlayerHost host;
  final prefs = <String, String>{hdrKey: '1'};
  bool open = false;

  late final page = ModPage(
    screens: screens,
    screen: screens.screens['hdr.setup']!,
    values: () => host.page('setup'),
    input: (item, action, value) =>
        host.pageInput('setup', PageInput(item, action, value)),
  );

  @override
  void setOption(String name, String? value) {
    value == null ? prefs.remove(name) : prefs[name] = value;
    host.options(prefs);
  }

  @override
  void openPage(String name) => open = name == 'setup';
  @override
  void closePage() => open = false;
  @override
  void showRange(DisplayRange range) {}
  @override
  void lastPassChanged() {}
}

/// Plays which sounds a page asks for.
class _Sounds implements UiSounds {
  final played = <UiSound>[];
  @override
  void play(UiSound s) => played.add(s);
}

Future<Uint8List> _pixels(WidgetTester t, GlobalKey key, String name) async =>
    (await t.runAsync(() async {
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      final raw = await image.toByteData();
      final out = Platform.environment['MCSM_UI_SHOTS'];
      if (out != null && out.isNotEmpty) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
      image.dispose();
      return raw!.buffer.asUint8List();
    }))!;

void main() {
  final root = seasonTwo();
  if (root == null) {
    test('the S2 season', () {}, skip: 'the data folder lacks it');
    return;
  }

  const right = LogicalKeyboardKey.arrowRight,
      left = LogicalKeyboardKey.arrowLeft;
  const enter = LogicalKeyboardKey.enter, escape = LogicalKeyboardKey.escape;
  const down = LogicalKeyboardKey.arrowDown;
  // Goes on by the slider to the last step, moves each slider, back by Escape,
  // on by the buttons and out at the end.
  final keys = [
    left, left, left, right, enter, right, right, enter, left, left, left, //
    right, escape, escape, down, right, enter, enter, left, enter, down,
    enter, escape, escape, escape,
  ];

  for (final nits in [false, true]) {
    for (final size in const [
      Size(1920, 1080),
      Size(1280, 720),
      Size(1800, 1131),
    ]) {
      testWidgets('${nits ? 'nits' : 'headroom'} at $size', (t) async {
        // The slider's sounds have a shortest distance in real time. One size
        // waits for it and compares them too.
        final paced = size.width == 1920;
        final wait = paced ? 20 : 5;
        final platform = HdrDisplay.relative;
        HdrDisplay.relative = !nits;
        halfImage = _image;
        ModBrightMask.makeImage = _image;
        t.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(() {
          HdrDisplay.relative = platform;
          ModBrightMask.makeImage = null;
          t.view.reset();
        });
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('mcsm/display'),
          (call) async => call.method == 'range' ? _facts : 1,
        );
        final (assets, screens) = (await t.runAsync(() async {
          final assets = await UiAssets.load(
            root,
            textures: [
              ...UiSkin.textures,
              'ui_carouselDisplay_imageEpisode1',
              'ui_previouslyOn_titleLogo',
            ],
          );
          const mod = '../..';
          final screens = await ModScreens.load([
            ModFiles(
              'hdr',
              file: (path) => File('$mod/$path'),
              list: (folder) => [
                for (final f in Directory('$mod/$folder').listSync())
                  f.uri.pathSegments.last,
              ],
            ),
          ]);
          return (assets, screens);
        }))!;
        expect(screens.problems, isEmpty);

        final builtIn = _BuiltIn();
        await t.pump();
        final program = _Program(screens, nits: nits);
        expect(program.open, isTrue);

        final frames = <List<Uint8List>>[];
        final sounds = [_Sounds(), _Sounds()];
        final prefs = <List<String>>[];
        final steps = <Object>{};
        for (final (side, page) in [builtIn.page, program.page].indexed) {
          final key = GlobalKey();
          final shots = <Uint8List>[];
          await t.pumpWidget(
            WidgetsApp(
              key: UniqueKey(),
              color: const Color(0xFF000000),
              builder: (_, _) => RepaintBoundary(
                key: key,
                child: UiActiveInputScope(
                  child: UiTheme(
                    kit: UiKit(assets, sounds: sounds[side]),
                    child: page,
                  ),
                ),
              ),
            ),
          );
          final shown = <String>[];
          Future<void> settle(String name) async {
            // The mask is read outside of the fake clock.
            for (var i = 0; i < 6; i++) {
              await t.runAsync(
                () => Future<void>.delayed(Duration(milliseconds: wait)),
              );
              await t.pump(const Duration(milliseconds: 100));
            }
            shots.add(await _pixels(t, key, name));
            shown.add('${side == 0 ? builtIn.prefs : program.prefs}');
            if (side == 1)
              steps.add(program.host.page('setup')['step']!['next']!);
          }

          final file =
              '${nits ? 'nits' : 'headroom'}_${size.width.round()}'
              '_${side == 0 ? 'built_in' : 'program'}';
          await settle('${file}_00');
          for (final (i, k) in keys.indexed) {
            await t.sendKeyEvent(k);
            await settle('${file}_${'${i + 1}'.padLeft(2, '0')}');
          }
          frames.add(shots);
          prefs.add(shown);
        }

        final worst = <String>[];
        for (var i = 0; i < frames[0].length; i++) {
          final a = frames[0][i], b = frames[1][i];
          var pixels = 0, most = 0;
          for (var p = 0; p < a.length; p += 4) {
            var d = 0;
            for (var c = 0; c < 4; c++) {
              final e = (a[p + c] - b[p + c]).abs();
              if (e > d) d = e;
            }
            if (d > 0) pixels++;
            if (d > most) most = d;
          }
          // Key art drawn through another transform rounds a few pixels to
          // the next level. The bevel of the slider's handle, exactly between
          // two pixels, rounds to the other one at two thirds of the size.
          if (pixels > (most > 1 ? 50 : 200)) {
            worst.add('step $i: $pixels pixels, by $most');
          }
        }
        debugPrint(
          'setup ${nits ? 'nits' : 'headroom'} $size: '
          '${worst.isEmpty ? 'the same pixels' : worst.join('; ')}',
        );
        expect(steps, {'Next', 'Done'}, reason: 'the black step showed');
        expect(prefs[1], prefs[0]);
        expect((program.open, builtIn.shown), (false, false));
        const slider = {UiSound.sliderUp, UiSound.sliderDown, UiSound.locked};
        List<UiSound> played(int side) => [
          for (final s in sounds[side].played)
            if (paced || !slider.contains(s)) s,
        ];
        expect(played(1), played(0));
        expect(worst, isEmpty);
      });
    }
  }
}
