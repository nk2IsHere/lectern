import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show CameraCurve;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/scripts/script_look.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';

import 'fake_session.dart';

/// The drawn camera, the Graphics options and the colours of the player
/// scripts.
void main() {
  late Directory tmp;
  late String root, slice;
  late List<String> lines;
  late PlayerScripts scripts;
  late FakeSession s;

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A mod that is on, below those before it.
  void mod(String id, String player, {String parts = 'camera'}) {
    write(
      'mods/$id/metadata.yml',
      'title: $id\nversion: "1.0"\napi: 1\ndependencies: [s9]\n'
          'player: [$parts]\n',
    );
    write('mods/$id/player.lua', 'local Player = ...\n$player');
    PlayerMods.setOn(id, true);
  }

  String session(String body) => 'Player.On("session", function()\n$body\nend)';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('script_look');
    root = slashed(tmp.path);
    write('game/s9/metadata.yml', 'order: 1\n');
    write('game/ep901/metadata.yml', 'dependencies: [s9]\n');
    slice = '$root/game/ep901';
    PlayerMods.shipped = false;
    PlayerMods.root = '$root/mods';
    lines = [];
    scripts = PlayerScripts(log: lines.add);
    s = FakeSession(slice);
  });

  tearDown(() {
    scripts.flush();
    SessionModErrors.dropPlayer();
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  test('the higher mod decides on a thing that both change', () {
    mod('high', session('Player.Camera.Offset{up = 1, yaw = 5}'));
    mod(
      'low',
      session('''
Player.Camera.Offset{up = 9}
Player.Camera.Ease(0.5, "out", 3, 40)
Player.Look.Set("shadow edges", "Original")
Player.Look.Set("Bokeh", "Default")
'''),
    );
    scripts
      ..menuShown()
      ..opened(s)
      ..frame(0.1);
    final c = s.controls.shift!;
    expect((c.up, c.yaw, c.right), (1, 5, 0));
    expect(
      (c.easeSeconds, c.curve, c.distance, c.angle),
      (0.5, CameraCurve.out, 3, 40),
    );
    expect(s.controls.set, {
      'Render - Shadow Edges': '1',
      'Render - Bokeh Quality': null,
    });
    expect(s.controls.matrix, isNull);
    expect(lines.where((l) => l.contains('rror')), isEmpty);
    // A frame without a change sends nothing.
    final moves = s.controls.moves;
    scripts.frame(0.1);
    expect(s.controls.moves, moves);
    // The game aims.
    s.aiming = true;
    scripts.frame(0.1);
    expect((s.controls.shift!.aiming, s.controls.shift!.up), (true, 1));
  });

  test('everything goes back with the session and with the script', () {
    mod('one', '''
local n = 0
Player.On("session", function()
  n = n + 1
  if n > 1 then return end
  Player.Camera.Offset{fov = 10}
  Player.Look.Set("Bokeh", "Off")
  Player.Look.Grade{saturation = 0}
end)
''');
    scripts
      ..menuShown()
      ..opened(s)
      ..frame(0.1);
    expect(s.controls.shift?.fov, 10);
    expect(s.controls.matrix, isNotNull);
    final next = FakeSession(slice);
    scripts
      ..opened(next)
      ..frame(0.1);
    expect(next.controls.shift, isNull);
    expect(next.controls.set, isEmpty);
    expect(next.controls.matrix, isNull);
    // Switched off during the session.
    scripts
      ..sync(force: true)
      ..frame(0.1);
    expect(next.controls.shift?.fov, 10);
    PlayerMods.setOn('one', false);
    scripts
      ..sync()
      ..frame(0.1);
    expect(next.controls.shift, isNull);
    expect(next.controls.set, isEmpty);
    expect(next.controls.matrix, isNull);
  });

  test('a fade goes to its colour and back in game time', () {
    mod('one', '''
Player.On("session", function() Player.Look.Fade(1, "#ff0000") end)
Player.On("scene", function() Player.Look.Fade(0.5) end)
''');
    scripts
      ..menuShown()
      ..opened(s)
      ..frame(0.25);
    expect(s.controls.matrix![4], closeTo(255 * 0.25, 1e-6));
    expect(s.controls.matrix![0], closeTo(0.75, 1e-6));
    scripts
      ..frame(0.75)
      ..frame(0);
    expect(s.controls.matrix![4], closeTo(255, 1e-6));
    s.scene = 'a.scene';
    scripts.frame(0.25);
    expect(s.controls.matrix![4], closeTo(127.5, 1e-6));
    scripts.frame(0.25);
    expect(s.controls.matrix, isNull);
  });

  test('the matrix of the colours', () {
    const black = Color(0xFF000000);
    List<double> of(List<double> m, List<double> c) => [
      for (var r = 0; r < 3; r++)
        m[r * 5] * c[0] +
            m[r * 5 + 1] * c[1] +
            m[r * 5 + 2] * c[2] +
            m[r * 5 + 4],
    ];
    Matcher near(List<double> v) =>
        pairwiseCompare<double, double>(v, (a, b) => (a - b).abs() < 0.6, 'is');
    const c = [200.0, 100.0, 50.0];
    expect(of(gradeMatrix(const FrameGrade(), 0, black), c), near(c));
    expect(
      of(gradeMatrix(const FrameGrade(saturation: 0), 0, black), c),
      near([117.7, 117.7, 117.7]),
    );
    expect(
      of(gradeMatrix(const FrameGrade(contrast: 2), 0, black), c),
      near([272.5, 72.5, -27.5]),
    );
    expect(
      of(gradeMatrix(const FrameGrade(exposure: -2.2), 0, black), c),
      near([100, 50, 25]),
    );
    expect(
      of(gradeMatrix(const FrameGrade(tint: Color(0xFF00FFFF)), 0.5, black), c),
      near([0, 50, 25]),
    );
  });

  test('wrong values and a call at a wrong time are errors', () {
    mod('one', '''
Player.Log((select(2, pcall(Player.Camera.Ease, 1))))
Player.On("session", function()
  local function try(f, ...) Player.Log((select(2, pcall(f, ...)))) end
  try(Player.Camera.Ease, 11)
  try(Player.Camera.Ease, 1, "wild")
  try(Player.Camera.Offset, {left = 1})
  try(Player.Camera.Offset, {pitch = 100})
  try(Player.Look.Set, "Fog", "Off")
  try(Player.Look.Set, "Bokeh", "Huge")
  try(Player.Look.Grade, {tint = "red"})
end)
''');
    mod('two', session('Player.Camera.Offset{up = 1}'), parts: 'input');
    scripts
      ..menuShown()
      ..opened(s)
      ..frame(0.1);
    for (final part in [
      'Call it in the event session',
      'the value 1 has to be from 0 to 10',
      'The curves are linear, smooth, out',
      "there is no field 'left'",
      "'pitch' has to be a number from -90 to 90",
      "there is no option 'Fog'",
      'Its values are Default, Off, Low, High',
      "a colour is a text such as '#ffcc00'",
      "'player: [input, camera]'",
    ]) {
      expect(lines.join('\n'), contains(part));
    }
    expect(s.controls.shift, isNull);
  });
}
