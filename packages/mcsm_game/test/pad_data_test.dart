@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;
import 'package:test/test.dart';

import 'support/slice.dart';

/// The treehouse played with a game pad only (docs/formats/engine-api.md
/// "Game pads"): the exe's pad poll feeds S1's own input scripts, which
/// switch the game to pad mode (cursor hidden, the dialog's controller
/// layout, face-button prompts) and take A/B/X/Y for the choices, the left
/// stick for walking and A for mashing.
void main() {
  Object? lua(GameSession s, String expr) {
    s.runMain('__pad_probe = function() return $expr end');
    final fn = s.lua.vm.globals.get('__pad_probe') as LuaFunction;
    final r = s.lua.sm.pcallMain(fn, const []);
    return r.isEmpty ? null : r.first;
  }

  bool started(GameSession s, String chore) => s.runtime.log.lines.any(
    (l) => l['type'] == 'chore_start' && '${l['file']}'.contains(chore),
  );

  test('pad mode: the first press switches the dialog to its controller '
      'layout, the next A takes choice 1, the stick walks Jesse', () {
    final s = GameSession(slicePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..boot()
      ..controls.focused = true
      ..controls.pad = PadState.idle;
    final log = s.runtime.log.lines;
    double? choicesAt() => log
        .where((l) => l['type'] == 'choices')
        .map((l) => l['t'] as double)
        .firstOrNull;
    while (choicesAt() == null && s.runtime.time < 60) {
      s.tick(1 / 30);
    }
    expect(lua(s, 'Input_UseCursor()'), isTrue);
    expect(lua(s, 'InputHasJoystick() and Input_HasLeftStick()'), isTrue);
    // The dialog's map is on about 0.5 s after the choices show.
    final t0 = choicesAt()!;
    final a = PadState(buttons: 1 << PadState.buttonA);
    void at(double t, PadState p) {
      while (s.runtime.time < t) {
        s.tick(1 / 30);
      }
      s.controls.pad = p;
      s.tick(1 / 30);
    }

    at(t0 + 1.0, a);
    at(t0 + 1.1, PadState.idle);
    expect(lua(s, 'Input_UseCursor()'), isFalse);
    expect(started(s, 'ui_dialog_transitionMouseController'), isTrue);
    // That press only switched the layout (Dialog.imap is off while the
    // transition plays): no choice yet.
    expect(log.where((l) => l['type'] == 'choice'), isEmpty);
    // The round's timer runs 2 s from t0 + 0.5; the layout's transition
    // ends at t0 + 1.5.
    at(t0 + 1.8, a);
    at(t0 + 1.9, PadState.idle);
    while (!log.any((l) => l['type'] == 'choice') && s.runtime.time < t0 + 8) {
      s.tick(1 / 30);
    }
    final choice = log.firstWhere((l) => l['type'] == 'choice');
    // A is mapped choice 1: "Huh?" (dialog index 0) in the controller
    // layout (GameDialog.lua SetChoices).
    expect(choice['default'], isNull);
    expect(choice['index'], 0);
    // Taken once Olivia's line ends (GameDialog.lua waits for it).
    expect((choice['t'] as num) - t0, lessThan(8));

    // Free walk: the left stick walks Jesse (Navigate_OnLeftStick).
    while (s.runtime.time < 165) {
      s.tick(1 / 30);
    }
    (double, double) pos() {
      final (p, _) = s.scenes.findAgent('Jesse')!.world;
      return (p.x, p.z);
    }

    final before = pos();
    s.controls.pad = PadState.of(leftStick: (0, 1));
    for (var i = 0; i < 45; i++) {
      s.tick(1 / 30);
    }
    s.controls.pad = PadState.idle;
    s.tick(1 / 30);
    final after = pos();
    final d = (after.$1 - before.$1).abs() + (after.$2 - before.$2).abs();
    expect(d, greaterThan(1.0), reason: '$before → $after');
    expect(lua(s, 'Input_UseCursor()'), isFalse);
  }, skip: sliceSkip);

  test('the montage on the pad: A mashes, the face-button finishing move '
      'and the QTEs, pad prompts shown, to the slice end', () {
    final s = GameSession(slicePath, log: (_) {}, timeSeed: fixedTimeSeed)
      ..boot()
      ..controls.focused = true
      ..controls.pad = PadState.idle;
    // The free walk's golden route (mouse and keys) gets to the montage.
    final script = InputScriptRunner(
      s,
      InputScript.parse(
        File(
          '${Directory.current.path}/../../apps/mcsm_player/tool/routes/adv_forestTreehouse.json',
        ).readAsStringSync(),
      ),
    );
    final pilot = Autopilot(s, pad: true);
    final meshes = <String>{};
    var padMode = false;
    while (s.sliceEnded == null && s.runtime.time < 640) {
      script.beforeTick();
      pilot.beforeTick();
      s.tick(1 / 30);
      if (s.runtime.time > 360 && s.frame % 15 == 0) {
        padMode = padMode || lua(s, 'Input_UseCursor()') == false;
        for (final sc in s.scenes.active) {
          if (sc.hidden) continue;
          for (final ag in sc.agents) {
            final m = s.propsOf(ag).get(symbolOfLua('D3D Mesh'))?.value;
            if (m is Map && '${m['file']}'.toLowerCase().contains('prompt')) {
              meshes.add('${m['file']}'.toLowerCase());
            }
          }
        }
      }
    }
    expect(padMode, isTrue);
    expect(pilot.mashes, greaterThan(40));
    expect(pilot.finishes, greaterThan(0));
    expect(pilot.qtePresses, greaterThan(10));
    // Pad prompts: face-button meshes, no keyboard keys.
    expect(
      meshes.any((m) => m.contains('facebutton')),
      isTrue,
      reason: '$meshes',
    );
    expect(started(s, 'ui_struggle_mashFinish'), isTrue);
    expect(s.sliceEnded, 'adv_forestStage.scene');
    expect(s.runtime.time, lessThan(470));
  }, skip: sliceSkip);
}
