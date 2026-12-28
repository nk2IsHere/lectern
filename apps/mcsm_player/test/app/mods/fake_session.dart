import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:mcsm_game/mcsm_game.dart' show CameraShift;
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/platform/input_names.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreens, UiInput;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

final class FakeControls implements ScriptControls {
  final calls = <String>[];
  @override
  double speed = 1;
  @override
  bool held = false;
  @override
  bool press(UiInput input, double seconds) {
    calls.add('press ${inputName(input)} $seconds');
    return true;
  }

  void Function()? leave;
  @override
  bool pauseAt(String screen) {
    pausedAt = screen;
    return true;
  }

  /// The screen of the last [pauseAt].
  String? pausedAt;

  @override
  bool askToLeave(void Function() onYes) {
    leave = onYes;
    return true;
  }

  @override
  void click(Offset at) => calls.add(
    'click ${at.dx.toStringAsFixed(3)} ${at.dy.toStringAsFixed(3)}',
  );

  @override
  bool hold(bool on) {
    held = on;
    return true;
  }

  CameraShift? shift;

  /// The times that the camera's change was sent.
  int moves = 0;
  @override
  void camera(CameraShift? s) {
    shift = s;
    moves++;
  }

  Map<String, String?> set = const {};
  @override
  void options(Map<String, String?> options) => set = options;

  List<double>? matrix;
  @override
  void colors(List<double>? m) => matrix = m;

  @override
  bool forward({required bool scene}) {
    calls.add('forward $scene');
    return true;
  }
}

final class FakeSession implements ScriptSession {
  FakeSession(
    this.slice, {
    this.episode = 'ep901',
    this.playthrough = 'saveslot2.bundle',
  });

  final model = UiModel();
  final _replica = UiReplica();
  final posted = <UiEvent>[];

  /// The game sends the values of [body] as its Lua does.
  void game(void Function(UiModel m) body) {
    model.open(modsScreen);
    body(model);
    _replica.apply(model.takeDelta()!);
  }

  void message(String mod, int n, String name, Object? value) =>
      _entry('$mod#out', n, name, value);

  /// The event [name] of the game, such as `choice`.
  void event(int n, String name, Object? value) =>
      _entry(eventsItem, n, name, value);

  void _entry(String item, int n, String name, Object? value) => game(
    (m) => m
      ..set(
        modsScreen,
        item,
        'm${n % modMessages}',
        jsonEncode([n, name, value]),
      )
      ..set(modsScreen, item, 'n', n.toDouble()),
  );

  @override
  final String slice;
  @override
  final String episode;
  @override
  String? scene, camera;
  @override
  bool paused = false;
  @override
  bool aiming = false;
  @override
  int saves = 0;
  @override
  double time = 0;
  @override
  final String? playthrough;
  @override
  List<(String, UiReplica)> get uis => [('ui', _replica)];
  @override
  ModScreens screens = ModScreens();
  @override
  UiScreen? get mods => _replica.screens[modsScreen];
  @override
  void post(UiEvent e) => posted.add(e);
  @override
  final FakeControls controls = FakeControls();
}
