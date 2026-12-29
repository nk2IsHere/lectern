@Tags(['slicedata'])
library;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'scene_run.dart';

/// What the story keeps, the inventory and what Jesse has on. The mood of the
/// face is no part of it, as a scene that ends early leaves another one.
const _kept = '''
  local all = {}
  for _, agent in ipairs{ "logic_game", "logic_inventory", "Jesse" } do
    local set = AgentExists(agent) and AgentGetProperties(agent)
    for _, key in ipairs(set and PropertyGetKeys(set) or {}) do
      local value = PropertyGet(set, key)
      local mood = agent == "Jesse" and type(value) ~= "boolean"
      if type(value) ~= "table" and not mood then
        all[#all + 1] = agent .. tostring(key) .. tostring(value)
      end
    end
  end
  table.sort(all)
  return table.concat(all, "|")
''';

/// The shapes of Jesse's mouth, and the number of the line that has the
/// subtitle, which the Dialog Log asks for in each frame.
const _said = '''
  local id = Subtitle_GetCurrentID()
  return tostring(AgentGetProperty("Jesse", "Speaker - Mouth Shape")),
    id ~= -1 and SubtitleGetLangResID(id) or ""
''';

/// A step of a dialog in which Jesse speaks: where it is and the line.
typedef _Step = ({
  String slice,
  String script,
  String dialog,
  String node,
  String chore,
  String line,
});

/// The shapes of an open mouth in a line.
const _open = {'AA', 'AH', 'EE', 'I', 'O', 'U', 'SH', 'NN', 'SS', 'LL'};

/// How a step went.
class _Seen {
  late SceneRun run;

  /// The seconds of its scene.
  double length = 0;

  /// The seconds of the scene in which the line has a voice.
  final voice = <double>[];

  /// The frames with its subtitle.
  int subtitle = 0;

  /// The shape of the mouth at each second of the scene.
  final mouth = <(double, String)>[];

  /// The shapes that only speech gives an open mouth, in the time of the line
  /// of [other]. A smile and an effort have shapes of their own.
  Set<String> speech(_Seen other) => {
    for (final (at, shape) in mouth)
      if (at >= other.voice.first && at <= other.voice.last)
        if (_open.contains(shape)) shape,
  };
}

_Seen _play(_Step step, String? option) {
  final seen = _Seen();
  double? from;
  seen.run = playScene(
    step.slice,
    step.script,
    dialog: '${step.dialog}.dlog',
    node: 'dlg_id: ${step.node}',
    // Some places fade in, and the start of the scene is over by then.
    start: 8,
    option: option,
    until: 24,
    ask: _kept,
    each: (g) {
      if (g.clock < 8) return;
      final playing = g.runtime.engine.playing.any(
        (c) => c.data.name == '${step.chore}.chore',
      );
      if (playing) {
        from ??= g.clock;
        seen.length = g.clock - from!;
      }
      final [mouth, line] = g.lua.sm.doString(_said);
      if (playing) seen.mouth.add((seen.length, mouth));
      if (line == step.line) seen.subtitle++;
      for (final s in g.subtitles.byId.values) {
        if ('${s.line?.id}' != step.line || !s.active) continue;
        if (s.binding.controller.soundVolume > 0) seen.voice.add(seen.length);
      }
    },
  );
  expect(seen.run.errors, isEmpty);
  expect(from, isNotNull, reason: 'the scene of the line does not play');
  return seen;
}

/// The scenes and the sounds of the interface that a step brings, without the
/// idles, which take turns at random.
Iterable<String> _scenes(_Seen seen) =>
    seen.run.chores.where((c) => c.startsWith('env_'));

/// Fewer Obvious Lines of Story Mode Extras. Original Game Fixes and the Dialog
/// Log are on beside it, as they are from the start.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  final cottage = convertedSlice('ep104_male', season: 's1');
  final prison = convertedSlice('ep203_male', season: 's2');
  Object skip(String slice) =>
      SliceOverlays.playable(slice) ? false : 'no slice';

  _Step basement(String node, String chore, String line) => (
    slice: cottage,
    script: 'FarlandsCottageBasement',
    dialog: 'env_farlandsCottageBasement',
    node: node,
    chore: 'env_farlandsCottageBasement_$chore',
    line: line,
  );
  _Step mushRoom(String node, String chore, String line) => (
    slice: prison,
    script: 'PrisonMushRoom',
    dialog: 'env_prisonMushRoom',
    node: node,
    chore: 'env_prisonMushRoom_$chore',
    line: line,
  );

  for (final (name, step, length) in [
    // A scene of words alone ends at once.
    (
      'the hopper of Ep104',
      basement('11787293543205151631', 'ambient_hopper_1', '367298619'),
      0.1,
    ),
    // Jesse stands up with the mushroom and looks at the next one meanwhile.
    (
      'the mushrooms of Ep203',
      mushRoom('8297949585723661846', 'use_redMushroom_2', '386512262'),
      null,
    ),
    // The shot of the wall stays for a moment and has no words.
    (
      'the wall of Ep203',
      mushRoom('8762265009205618892', 'use_secretDoor_3', '386513630'),
      4.1,
    ),
  ]) {
    test('Fewer Obvious Lines keeps quiet at $name', () {
      final plain = _play(step, null), quiet = _play(step, 'obvious_lines');
      // The player hears, reads and sees the line without the option.
      expect(plain.voice.length, greaterThan(20));
      expect(plain.subtitle, greaterThan(20));
      expect(quiet.voice, isEmpty);
      expect(quiet.subtitle, 0);
      expect(plain.speech(plain).length, greaterThan(2));
      expect(quiet.speech(plain), isEmpty);
      // The scene is as long as before or ends early.
      expect(quiet.length, closeTo(length ?? plain.length, 0.1));
      expect(quiet.length, lessThanOrEqualTo(plain.length));
      // All that comes after it and all that the story keeps are the same.
      expect(_scenes(quiet), _scenes(plain));
      expect(quiet.run.answer, plain.run.answer);
    }, skip: skip(step.slice));
  }

  test('Fewer Obvious Lines leaves the line beside a quiet one', () {
    // The number of the quiet line at the wall is one higher. A number of the
    // game's Lua holds both as the same.
    final next = mushRoom(
      '6593257468939779540',
      'use_secretDoor_4',
      '386513629',
    );
    final seen = _play(next, 'obvious_lines');
    expect(seen.voice, isNotEmpty);
    expect(seen.subtitle, isPositive);
  }, skip: skip(prison));
}
