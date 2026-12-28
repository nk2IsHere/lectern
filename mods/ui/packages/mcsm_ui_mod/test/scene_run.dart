import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The chores that started and the errors of the scripts in a run.
class SceneRun {
  final chores = <String>[];
  final errors = <String>[];

  /// The value of the question at the end.
  Object? answer;

  /// The lines of the recording, if the run made one.
  List<String> recording = const [];

  /// The number of chores that started and whose name begins with [name].
  int count(String name) => chores.where((c) => c.startsWith(name)).length;
}

/// Plays [script] of [slice] with [option] of Story Mode Extras. The dialog
/// node [node], of the dialog [dialog] or of the scene's own, starts at second
/// [start] in place of the scene's own start. A scene that opens with a fade
/// needs a later one, as it stays black without it. The buttons in [answers]
/// answer the questions at their times. The answer [reticle] of a thing that the
/// player clicks on, counted from 1, is taken as it can be. The
/// keys of [held] stay down from their time on, those of [pressed] go down for
/// a moment. The mouse clicks on the agents of [clicks] at their times. With
/// [record] the run has its input as a recording, whose input [replay] plays.
/// The Lua of [ask] or the function [probe] gives the run its answer
/// at the end, and [each] is called after each frame.
SceneRun playScene(
  String slice,
  String script, {
  required String? option,
  required double until,
  String? command,
  String? node,
  String? dialog,
  double start = 1,
  Map<double, int> answers = const {},
  int? reticle,
  Map<int, double> held = const {},
  Map<double, int> pressed = const {},
  Map<double, String> clicks = const {},
  bool record = false,
  InputReplay? replay,
  bool pilot = false,
  int fps = 30,
  String? ask,
  Object? Function(GameSession)? probe,
  void Function(GameSession)? each,
}) {
  final mods = Directory.systemTemp.createTempSync('extras');
  addTearDown(() => mods.deleteSync(recursive: true));
  File('${mods.path}/${PlayerMods.stateFile}').writeAsStringSync(
    jsonEncode({
      'mods': [
        {
          'id': 'extras',
          'on': true,
          'options': {?option: true},
        },
      ],
    }),
  );
  PlayerMods.root = mods.path;
  final run = SceneRun();
  final g = GameSession(
    slice,
    timeSeed: fixedTimeSeed,
    log: (m) {
      if (m.contains('ScriptError')) run.errors.add(m);
    },
  )..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
  if (node != null) {
    g.drive = DriveScript([
      DriveStep(
        'GetTotalTime() > $start',
        'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
            '${dialog == null ? 'Game_RunDialog(' : "Game_SetSceneDialog("
                      "'$dialog') Dialog_Run('$dialog', "}'
            "'$node', false)",
      ),
      for (final MapEntry(key: at, value: button) in answers.entries)
        DriveStep(
          'GetTotalTime() > $at',
          'ThreadStart(Dialog_ActivateChoice, $button)',
        ),
      if (reticle != null)
        DriveStep(
          'GetTotalTime() > 2.5 and (DlgGetChoices(Dialog_GetCurrentID()) or '
              '{})[$reticle] ~= nil',
          'local id = Dialog_GetCurrentID() '
              "DlgSelectChoice(id, DlgGetChoices(id)[$reticle]['Choice ID'])",
        ),
    ]);
  }
  g.runtime.log.listen((line) {
    if (line['type'] == 'chore_start') run.chores.add('${line['file']}');
  });
  final autopilot = pilot ? Autopilot(g) : null;
  final mouse = InputScriptRunner(
    g,
    InputScript([
      for (final e in clicks.entries) InputStep(at: e.key, click: e.value),
    ]),
  );
  final recorder = record ? InputRecorder(g, seed: fixedTimeSeed) : null;
  final keys = [
    for (final e in held.entries) (e.value, InputEvent(e.key, 0)),
    for (final e in pressed.entries) ...[
      (e.key, InputEvent(e.value, 0)),
      (e.key + 0.1, InputEvent(e.value, 1)),
    ],
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  while (g.clock < until) {
    while (keys.isNotEmpty && g.clock >= keys.first.$1) {
      g.post(keys.removeAt(0).$2);
    }
    autopilot?.beforeTick();
    if (clicks.isNotEmpty) mouse.beforeTick();
    g.tick(replay == null ? 1 / fps : replay.beforeTick(g) ?? 1 / fps);
    each?.call(g);
  }
  if (recorder != null) run.recording = recorder.lines;
  if (ask != null) run.answer = g.lua.sm.doString(ask).firstOrNull;
  if (probe != null) run.answer = probe(g);
  return run;
}
