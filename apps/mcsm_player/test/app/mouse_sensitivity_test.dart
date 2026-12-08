import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart' show PlayerOptions;
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/platform/mouse_sensitivity.dart';
import 'package:mcsm_player/src/app/platform/pointer_travel.dart';
import 'package:prismarine_loop/prismarine_loop.dart'
    show MouseLook, MouseLookHost;

// The game turns its camera and moves its reticle by the cursor's offset
// from the place that it re-centred the cursor to in the frame before
// [SRC ReticleController.lua, UpdateMouse]. The tests read that offset as
// the turn of a frame over a 400 by 200 point render area at 2 device
// pixels a point, re-centred to (0.5, 0.5) each frame.
const _area = (left: 0.0, top: 0.0, width: 400.0, height: 200.0);
const _ratio = 2.0;

/// A runner that holds the pointer and sums the mouse's movement.
final class _Host implements MouseLookHost {
  @override
  double sumX = 0, sumY = 0;
  @override
  bool hold(double x, double y) => true;
  @override
  void letGo(double x, double y) {}
}

/// The turns of a frame each, as the game reads them from the cursors that
/// mouse-look posts with [prefs] while the mouse moves [moves] points a
/// frame.
List<(double, double)> _heldTurns(
  Map<String, String> prefs,
  List<(double, double)> moves,
) {
  final host = _Host();
  final look = MouseLook(host)..hold(200, 100, 0.5, 0.5);
  final scale = LookScale()..set(0.5, 0.5);
  final turns = <(double, double)>[];
  for (final (dx, dy) in moves) {
    host
      ..sumX += dx
      ..sumY += dy;
    look.read(_area, _ratio);
    look.cursor.sample();
    final (x, y) = scale.apply(
      (look.cursor.x, look.cursor.y),
      prefs,
      look: true,
    );
    turns.add((x - 0.5, y - 0.5));
    look.cursor.set(0.5, 0.5);
    scale.set(0.5, 0.5);
  }
  return turns;
}

/// [_heldTurns] for a platform that warps the pointer back to the centre
/// after each frame and has no time for the warp.
List<(double, double)> _warpTurns(
  Map<String, String> prefs,
  List<(double, double)> moves,
) {
  final travel = PointerTravel()..event(200, 100, 0);
  travel.sample();
  final scale = LookScale();
  var id = travel.set(0.5, 0.5);
  scale.set(0.5, 0.5);
  travel.warped(id, tx: 200, ty: 100);
  final turns = <(double, double)>[];
  var t = 0;
  for (final (dx, dy) in moves) {
    travel.event(200 + dx, 100 + dy, t += 1000);
    travel.sample();
    final c = travel.cursor(_area, _ratio)!;
    final (x, y) = scale.apply(c, prefs, look: true);
    turns.add((x - 0.5, y - 0.5));
    id = travel.set(0.5, 0.5);
    scale.set(0.5, 0.5);
    travel.warped(id, tx: 200, ty: 100);
  }
  return turns;
}

const _moves = [(3.25, -1.5), (0.5, 0.25), (-7.0, 4.75), (12.0, 0.0)];

void main() {
  test('the default is 100 % and gives the exe\'s turn bit for bit', () {
    expect(mouseSensitivityOf(const {}), 100);
    for (final turns in [_heldTurns, _warpTurns]) {
      final plain = turns(const {}, _moves);
      final hundred = turns(const {mouseSensitivityKey: '100'}, _moves);
      expect(hundred, plain);
      // Without the scale the turn is the whole-pixel travel itself.
      expect(plain.first.$1, closeTo(6 / 800, 1e-12));
      expect(plain.first.$2, closeTo(-3 / 400, 1e-12));
    }
    const c = (0.4999999999999999, 0.7000000000000001);
    expect(identical(lookCursor(c, 0.3, 0.1, 1), c), isTrue);
  });

  test('the sensitivity multiplies the turn of every frame', () {
    for (final turns in [_heldTurns, _warpTurns]) {
      final plain = turns(const {}, _moves);
      for (final (pref, scale) in [('50', 0.5), ('200', 2.0), ('25', 0.25)]) {
        final scaled = turns({mouseSensitivityKey: pref}, _moves);
        for (final (i, (x, y)) in scaled.indexed) {
          expect(x, closeTo(plain[i].$1 * scale, 1e-12), reason: pref);
          expect(y, closeTo(plain[i].$2 * scale, 1e-12), reason: pref);
        }
      }
    }
  });

  test('the scale keeps the cursor on the render area', () {
    expect(lookCursor((0.9, 0.05), 0.5, 0.5, 4), (1.0, 0.0));
  });

  test('the menus\' pointer and a cursor the game leaves alone keep their '
      'speed', () {
    final scale = LookScale()..set(0.5, 0.5);
    const prefs = {mouseSensitivityKey: '400'};
    expect(scale.apply((0.6, 0.5), prefs, look: false), (0.6, 0.5));
    expect(
      scalesLook(hidden: true, recentred: true, platformPointer: false),
      isTrue,
    );
    // The pause menu shows the platform's pointer, a cutscene hides the
    // cursor and leaves it alone and a menu shows it.
    expect(
      scalesLook(hidden: true, recentred: true, platformPointer: true),
      isFalse,
    );
    expect(
      scalesLook(hidden: true, recentred: false, platformPointer: false),
      isFalse,
    );
    expect(
      scalesLook(hidden: false, recentred: true, platformPointer: false),
      isFalse,
    );
    // Before the game sets its cursor there is no place to scale from.
    expect(LookScale().apply((0.6, 0.5), prefs, look: true), (0.6, 0.5));
  });

  test('a new value applies from the next read', () {
    final scale = LookScale()..set(0.5, 0.5);
    expect(scale.apply((0.6, 0.5), const {}, look: true), (0.6, 0.5));
    final (x, _) = scale.apply(
      (0.6, 0.5),
      const {mouseSensitivityKey: '50'},
      look: true,
    );
    expect(x, closeTo(0.55, 1e-12));
  });

  test('the slider is logarithmic from 25 % to 400 % with 100 % in the '
      'middle and 50 % and 200 % on its steps', () {
    expect(mouseSensitivityShare(25), 0);
    expect(mouseSensitivityShare(100), 0.5);
    expect(mouseSensitivityShare(400), closeTo(1, 1e-12));
    expect(mouseSensitivityValue(0.5), '100');
    expect(mouseSensitivityValue(4 * mouseSensitivityStep), '50');
    expect(mouseSensitivityValue(12 * mouseSensitivityStep), '200');
    expect(mouseSensitivityValue(0), '25');
    expect(mouseSensitivityValue(1), '400');
    // A value in whole percent is within a tenth of a step of its step.
    for (var i = 0; i <= 16; i++) {
      final v = mouseSensitivityValue(i * mouseSensitivityStep);
      expect(
        mouseSensitivityShare(int.parse(v)) / mouseSensitivityStep,
        closeTo(i, 0.1),
        reason: v,
      );
    }
    expect(mouseSensitivityOf(const {mouseSensitivityKey: '1000'}), 400);
    expect(mouseSensitivityOf(const {mouseSensitivityKey: 'x'}), 100);
  });

  test('the row keeps its value in the player\'s options and the launcher '
      'keeps them across starts', () {
    final prefs = <String, String>{};
    PlayerOptions options() => PlayerOptions(
      inputDevice: InputDevice.auto,
      pads: const [],
      renderPrefs: {...prefs},
      onInputDevice: (_) {},
      onRenderPref: (k, v) => v == null ? prefs.remove(k) : prefs[k] = v,
      bindings: InputBindings.defaults(),
      onBindings: (_) {},
    );
    var row = mouseSensitivityRow(options());
    expect(row.label, 'Mouse Sensitivity');
    expect(row.value, 0.5);
    expect(row.text, '100 %');
    expect(row.step, mouseSensitivityStep);
    row.onChanged(row.value + 4 * row.step);
    expect(prefs, {mouseSensitivityKey: '200'});
    row = mouseSensitivityRow(options());
    expect(row.text, '200 %');
    expect(row.value, closeTo(0.75, 1e-12));
    final tmp = Directory.systemTemp.createTempSync('mcsm_sensitivity');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/launcher.json';
    LauncherSettings(path).renderPrefs = prefs;
    expect(mouseSensitivityOf(LauncherSettings(path).renderPrefs), 200);
    // Back at 100 % the option goes, as the exe's own speed needs none.
    row.onChanged(0.5);
    expect(prefs, isEmpty);
  });
}
