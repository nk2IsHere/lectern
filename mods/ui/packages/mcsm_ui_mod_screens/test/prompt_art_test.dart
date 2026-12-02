import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/play/prompt_art.dart';
import 'package:mcsm_ui_mod_screens/src/play/prompt_inputs.dart';
import 'package:mcsm_ui_mod_screens/src/play/prompt_shapes.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

UiInput _k(LogicalKeyboardKey k) => UiInput.key(k.keyId);
final _identity = [for (var i = 0; i < 16; i++) i];

/// The game's A driven by the physical button [p], and [p] by A.
List<int> _swapA(int p) => [
  for (var i = 0; i < 16; i++) i == 0 ? p : (i == p ? 0 : i),
];

const _q = 'ui_quicktimeEvent_';

void main() {
  tearDown(() {
    UiActiveInput.prompts = null;
    UiActiveInput.bound.value = UiBoundInputs.none;
  });

  group('looks', () {
    test("the game's own prompts stay with Xbox glyphs and no binding", () {
      for (final m in promptFaceMeshes) {
        expect(
          promptLookOf(m.toLowerCase(), UiPadStyle.xbox, UiBoundInputs.none),
          isNull,
        );
      }
      expect(
        promptLookOf(
          '${_q}promptKeyboardQ'.toLowerCase(),
          UiPadStyle.playStation,
          UiBoundInputs.none,
        ),
        isNull,
      );
    });

    test('a style draws its own shape on the same button', () {
      final ps = promptLookOf(
        '${_q}promptFacebuttonDown'.toLowerCase(),
        UiPadStyle.playStation,
        UiBoundInputs.none,
      )!;
      expect(ps.base, '${_q}promptFacebuttonDown');
      expect(ps.rows, promptPlayStation[0]);
      expect(ps.stone, 'prompt_stone_ps_cross');
      // Nintendo's bottom button is B, S2's own B letter.
      final nx = promptLookOf(
        '${_q}promptFacebuttonDown'.toLowerCase(),
        UiPadStyle.nintendo,
        UiBoundInputs.none,
      )!;
      expect(nx.base, '${_q}promptFacebuttonRight');
      expect(nx.rows, isNull);
      final l2 = promptLookOf(
        '${_q}promptTriggerLeft'.toLowerCase(),
        UiPadStyle.playStation,
        UiBoundInputs.none,
      )!;
      expect(l2.rows, promptLabel('L2'));
    });

    test('a prompt shows the input the player bound', () {
      final b = UiBoundInputs({
        _k(LogicalKeyboardKey.keyQ): [_k(LogicalKeyboardKey.keyF), null],
        _k(LogicalKeyboardKey.keyE): [null, _k(LogicalKeyboardKey.space)],
        const UiInput.mouse(1): [_k(LogicalKeyboardKey.keyG), null],
        const UiInput.mouse(2): [null, null],
      }, _swapA(2));
      expect(b.shown(_k(LogicalKeyboardKey.keyQ)), _k(LogicalKeyboardKey.keyF));
      // The second slot when the first is empty, none when both are.
      expect(
        b.shown(_k(LogicalKeyboardKey.keyE)),
        _k(LogicalKeyboardKey.space),
      );
      expect(b.shown(const UiInput.mouse(2)), isNull);
      expect(b.shown(const UiInput.pad(0)), const UiInput.pad(2));
      final f = promptLookOf(
        '${_q}promptKeyboardQ'.toLowerCase(),
        UiPadStyle.xbox,
        b,
      )!;
      expect(f.base, promptKeyMesh);
      expect(f.rows, promptLabel('F'));
      final space = promptLookOf(
        '${_q}promptKeyboardE'.toLowerCase(),
        UiPadStyle.xbox,
        b,
      )!;
      expect(space.base, promptWideKeyMesh);
      final g = promptLookOf(
        '${_q}promptMouseLeft'.toLowerCase(),
        UiPadStyle.xbox,
        b,
      )!;
      expect(g.rows, promptLabel('G'));
      expect(
        promptLookOf('${_q}promptMouseRight'.toLowerCase(), UiPadStyle.xbox, b),
        isNull,
      );
      // The game's A bound to X shows S2's X, PlayStation's square.
      final x = promptLookOf(
        '${_q}promptFacebuttonDown'.toLowerCase(),
        UiPadStyle.xbox,
        b,
      )!;
      expect(x.base, '${_q}promptFacebuttonLeft');
      final square = promptLookOf(
        '${_q}promptFacebuttonDown'.toLowerCase(),
        UiPadStyle.playStation,
        b,
      )!;
      expect(square.rows, promptPlayStation[2]);
      // A key's own input again is the game's own look.
      expect(
        UiBoundInputs({
          _k(LogicalKeyboardKey.keyQ): [_k(LogicalKeyboardKey.keyQ), null],
        }, _identity),
        same(UiBoundInputs.none),
      );
    });

    test('every button has a shape in every style', () {
      for (final s in UiPadStyle.values) {
        for (var c = 0; c < 16; c++) {
          final rows = promptPadRows(c, s);
          expect(rows, isNotEmpty, reason: '$s $c');
          expect(rows.join().contains('#'), isTrue, reason: '$s $c');
        }
      }
      expect(promptKeyRows(_k(LogicalKeyboardKey.f5)), promptLabel('F5'));
      expect(promptKeyRows(_k(LogicalKeyboardKey.space)), promptLabel('SPACE'));
    });
  });

  testWidgets('the prompts in each style and for bound inputs', (tester) async {
    final root = seasonTwo();
    if (root == null) {
      markTestSkipped('no S2 season in the data folder');
      return;
    }
    final look = PlayAssets.of([root]);
    final art = PromptArt.of(look);
    final painter = SceneScreenPainter(
      screen: UiScreen('qte'),
      spec: const SceneScreen('qte'),
      look: look,
      own: look,
    );
    const size = Size(1500, 1150);
    const cell = 125.0;
    final cases = <(int, int, UiPadStyle, UiBoundInputs, String)>[];
    void row(int r, List<(UiPadStyle, UiBoundInputs, String)> items) {
      for (final (i, (s, b, m)) in items.indexed) {
        cases.add((r, i, s, b, m));
      }
    }

    const none = UiBoundInputs.none;
    for (final (r, s) in UiPadStyle.values.indexed) {
      row(r, [
        for (final m in promptFaceMeshes) (s, none, m),
        (s, none, '${_q}promptTriggerLeft'),
        (s, none, '${_q}promptTriggerRight'),
      ]);
    }
    final keys = UiBoundInputs({
      _k(LogicalKeyboardKey.keyQ): [_k(LogicalKeyboardKey.keyF), null],
      _k(LogicalKeyboardKey.keyE): [_k(LogicalKeyboardKey.space), null],
      const UiInput.mouse(1): [_k(LogicalKeyboardKey.f5), null],
      const UiInput.mouse(2): [_k(LogicalKeyboardKey.keyG), null],
    }, _identity);
    row(3, [
      (UiPadStyle.xbox, none, '${_q}promptKeyboardQ'),
      (UiPadStyle.xbox, keys, '${_q}promptKeyboardQ'),
      (UiPadStyle.xbox, none, '${_q}promptKeyboardE'),
      (UiPadStyle.xbox, keys, '${_q}promptKeyboardE'),
      (UiPadStyle.xbox, none, '${_q}promptMouseLeft'),
      (UiPadStyle.xbox, keys, '${_q}promptMouseLeft'),
      (UiPadStyle.xbox, keys, '${_q}promptMouseRight'),
    ]);
    final toX = UiBoundInputs(const {}, _swapA(2));
    final toRb = UiBoundInputs(const {}, _swapA(5));
    final toRt = UiBoundInputs(const {}, _swapA(UiInput.padRightTrigger));
    row(4, [
      for (final s in UiPadStyle.values) (s, toX, promptFaceMeshes[0]),
      for (final s in UiPadStyle.values) (s, toRb, promptFaceMeshes[0]),
      for (final s in UiPadStyle.values) (s, toRt, promptFaceMeshes[0]),
    ]);

    final flats = [
      'ui_reticle_expandDefaultFacebuttonDown',
      'ui_death_facebuttonDown',
      'ui_pressAndHold_actionPrompt',
      'ui_notification_controllerFaceButtonDown',
      'ui_notification_controllerShoulderButtonLeft',
      'ui_notification_controllerTriggerRight',
      'ui_reticle_actionTriggerRight',
    ];

    Future<ui.Image> draw() async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFF26303C),
      );
      for (final (r, i, s, b, m) in cases) {
        UiActiveInput.prompts = s;
        UiActiveInput.bound.value = b;
        final x = (i + 0.5) * cell, y = (r + 0.5) * cell;
        painter.drawAgent(canvas, size, {
          'x': x / size.width,
          'y': y / size.height,
          'sx': 0.65,
          'sy': 0.65,
          'mesh': '$m.d3dmesh',
          'alpha': 1.0,
        });
      }
      // The flat pictures, a row a style, and S2's own in the first.
      UiActiveInput.bound.value = none;
      for (final (r, s) in UiPadStyle.values.indexed) {
        UiActiveInput.prompts = s;
        for (final (i, n) in flats.indexed) {
          final o = look.image(n);
          if (o == null) continue;
          final img = (s == UiPadStyle.xbox ? null : art.flat(n, o)) ?? o;
          final dst = Rect.fromLTWH(
            i * cell + 10,
            (5 + r) * cell + 10,
            cell - 20,
            cell - 20,
          );
          canvas.drawImageRect(
            img,
            Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
            dst,
            Paint()..filterQuality = FilterQuality.none,
          );
        }
      }
      // The timed prompts' flipbooks at frames 1, 3, 5 and 7, the body's
      // picture hidden as the timed show chore hides it.
      for (final (j, (s, b, m)) in [
        (UiPadStyle.xbox, keys, 'promptKeyboardQ'),
        (UiPadStyle.playStation, none, 'promptFacebuttonDown'),
        (UiPadStyle.xbox, none, 'promptKeyboardQ'),
      ].indexed) {
        UiActiveInput.prompts = s;
        UiActiveInput.bound.value = b;
        final t = m.replaceFirst('prompt', 'Prompt');
        final progress = '$_q${t}Progress';
        final fill = m.contains('Keyboard')
            ? '${_q}PromptKeyboardQFill'
            : '$_q${t}Fill';
        for (var f = 1; f < 8; f += 2) {
          final x = (j * 4 + f ~/ 2 + 0.5) * cell + 0.0;
          painter.drawAgent(canvas, size, {
            'x': x / size.width,
            'y': 8.5 * cell / size.height,
            'sx': 0.65,
            'sy': 0.65,
            'mesh': '$_q$m.d3dmesh',
            'alpha': 1.0,
            'tex.$fill': '',
            'su.$progress': 0.25,
            'sv.$progress': 0.25,
            'mu.$progress': (f % 4) * 0.25,
            'mv.$progress': (f ~/ 4) * 0.25,
          });
        }
      }
      UiActiveInput.bound.value = keys;
      UiActiveInput.prompts = null;
      final q = look.image('ui_notification_keyboardAndMouseQ');
      if (q != null) {
        final img = art.flat('ui_notification_keyboardAndMouseQ', q) ?? q;
        canvas.drawImageRect(
          img,
          Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
          Rect.fromLTWH(7 * cell + 10, 5 * cell + 10, cell - 20, cell - 20),
          Paint()..filterQuality = FilterQuality.none,
        );
      }
      return rec.endRecording().toImage(
        size.width.toInt(),
        size.height.toInt(),
      );
    }

    final image = (await tester.runAsync(() async {
      await look.preload(textures: flats);
      await look.preload(textures: ['ui_notification_keyboardAndMouseQ']);
      ui.Image? last;
      for (var k = 0; k < 12; k++) {
        last?.dispose();
        last = await draw();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      return last;
    }))!;
    final bytes = (await tester.runAsync(() => image.toByteData()))!;
    // The middle of the A's gap above its crossbar is the PlayStation
    // cross's centre, where the two pictures differ.
    int at(double x, double y) =>
        bytes.getUint32((y.round() * size.width.round() + x.round()) * 4);
    expect(at(0.5 * cell, 1.5 * cell), isNot(at(0.5 * cell, 0.5 * cell)));
    final out = Platform.environment['MCSM_UI_SHOTS'];
    if (out != null && out.isNotEmpty) {
      final png = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      ))!;
      Directory(out).createSync(recursive: true);
      File('$out/prompts.png').writeAsBytesSync(png.buffer.asUint8List());
    }
  });
}
