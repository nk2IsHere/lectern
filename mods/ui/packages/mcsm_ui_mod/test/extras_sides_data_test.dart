@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'scene_run.dart';

/// Lua for how far [agent] is from the middle of the frame, from -1 at its left
/// edge to 1 at its right one, and how far the top of the head is, from -1 at
/// the lower edge to 1 at the upper one. The heads end 2.1 m above the feet.
String _placeLua(String agent) =>
    '''
  local view = SceneGetCamera(AgentGetScene("Jesse"))
  local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
  local to = AgentGetWorldPos("$agent") - at
  local flat = math.sqrt(front.x * front.x + front.z * front.z)
  local side = (front.x * to.z - front.z * to.x) / flat
  local ahead = (front.x * to.x + front.z * to.z) / flat
  local reach = math.tan(math.rad(AgentGetProperty(view, "Field of View") / 2))
  local up = 2.1 + to.y - ahead * front.y / flat
  return side / ahead / reach * 9 / 16 .. " " .. up / ahead / reach
''';

(double, double) _place(Object? answer) {
  final [across, top] = '$answer'.split(' ');
  return (double.parse(across), double.parse(top));
}

/// Look Both Ways of Story Mode Extras at each of its questions.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  Object skip(String slice) =>
      SliceOverlays.playable(slice) ? false : 'no slice';

  // The keys A and D.
  const left = 0x41, right = 0x44;

  final graveyard = convertedSlice('ep106_male', season: 's1');
  test('Look Both Ways turns the camera to the side of an answer', () {
    // The camera of the scene, and whether the arrows of the peek are there.
    SceneRun question(
      String? option,
      double until, {
      Map<double, int> pressed = const {},
      Map<double, int> answers = const {},
    }) => playScene(
      graveyard,
      'CreepyMansionGraveyard',
      dialog: 'env_creepyMansionGraveyard_parlor.dlog',
      node: 'cs_cassieEscapes',
      option: option,
      pressed: pressed,
      answers: answers,
      until: until,
      ask:
          'local at = AgentGetWorldPos("cam_cutsceneChore") return '
          'string.format("%.1f %.1f ", at.x, at.z) .. '
          'tostring(AgentExists("ui_peek_arrow3"))',
    );
    // The question opens at 15.1 seconds and answers itself 7 seconds later.
    final plain = '${question(null, 20).answer}';
    expect(plain, endsWith('false'));
    final middle = plain.replaceFirst('false', 'true');
    expect(question('both_ways', 20).answer, middle);
    expect(
      question('both_ways', 18, pressed: {17: left}).answer,
      '4.9 147.5 true',
    );
    expect(
      question('both_ways', 20, pressed: {17: left, 18: right}).answer,
      middle,
    );
    expect(
      question('both_ways', 18, pressed: {17: right}).answer,
      '6.0 150.8 true',
    );

    // Without a key the scene is as before, to the end of the answer.
    final without = question(null, 24), run = question('both_ways', 24);
    expect(run.chores.where((c) => !c.contains('ui_peek')), without.chores);
    expect(run.answer, without.answer);
    // An answer taken from a side ends the look.
    final answered = question(
      'both_ways',
      19,
      pressed: {17: right},
      answers: {18: 2},
    );
    expect(answered.count('env_creepyMansionGraveyard_parlor_cs_'), isPositive);
    expect(answered.answer, endsWith('false'));
    expect([...run.errors, ...answered.errors], isEmpty);
  }, skip: skip(graveyard));

  test('Look Both Ways goes left to what is on the left of the frame', () {
    double side(String agent, int? key) => _place(
      playScene(
        graveyard,
        'CreepyMansionGraveyard',
        dialog: 'env_creepyMansionGraveyard_parlor.dlog',
        node: 'cs_cassieEscapes',
        option: 'both_ways',
        until: 18,
        pressed: {17: ?key},
        ask: _placeLua(agent),
      ).answer,
    ).$1;
    // The answers of the parlor: Stacy, and Stampy, who digs.
    expect(side('StacyPlays', null), inInclusiveRange(-1, -0.2));
    expect(side('StampyCat', null), inInclusiveRange(0.2, 1));
    expect(side('StacyPlays', left), closeTo(0, 0.25));
    expect(side('StampyCat', right), closeTo(0, 0.25));
  }, skip: skip(graveyard));

  final valley = convertedSlice('ep103_male', season: 's1');
  // The question of the armor opens at 83 seconds. The chore that shows it ends
  // 21 seconds later, and the question waits on.
  SceneRun armor(
    String? option,
    double until, {
    Map<double, int> pressed = const {},
    int? answer,
    String? ask,
    void Function(GameSession)? each,
  }) => playScene(
    valley,
    'SorenValley',
    dialog: 'env_sorenValley.dlog',
    node: 'cs_thePerfectWitherstorm',
    option: option,
    until: until,
    pressed: pressed,
    answers: {30.5: 1, 90: ?answer},
    ask: ask,
    each: each,
  );

  test('Look Both Ways shows each armor as long as the question waits', () {
    // Where the two are, at these times.
    const at = [84.0, 86.0, 89.0, 106.0, 109.0];
    final seen = <((double, double), (double, double))>[];
    final run = armor(
      'both_ways',
      110,
      pressed: {
        85: left,
        87: right,
        88: right,
        104.5: left,
        105: left,
        107: right,
        108: right,
      },
      each: (g) {
        if (seen.length == at.length || g.clock < at[seen.length]) return;
        (double, double) place(String agent) =>
            _place(g.lua.sm.doString(_placeLua(agent)).first);
        seen.add((place('Ellie'), place('Magnus')));
      },
    );
    expect(run.errors, isEmpty);
    // Ellegaard is on the left of the waiting shot and Magnus on the right.
    expect(seen[0].$1.$1, inInclusiveRange(-1, 0));
    expect(seen[0].$2.$1, inInclusiveRange(0.2, 1));
    // Each look holds one of them up to the top of the head, a quarter off the
    // middle, and no part of the other. A body is 0.3 to each side.
    for (final (ellegaard, magnus) in [seen[1], seen[3]]) {
      expect(ellegaard.$1, closeTo(0.25, 0.1));
      expect(ellegaard.$2, inInclusiveRange(0.7, 0.98));
      expect(magnus.$1, greaterThan(1.3));
    }
    for (final (ellegaard, magnus) in [seen[2], seen[4]]) {
      expect(magnus.$1, closeTo(-0.25, 0.1));
      expect(magnus.$2, inInclusiveRange(0.7, 0.98));
      expect(ellegaard.$1, lessThan(-1.3));
    }
  }, skip: skip(valley));

  test('Look Both Ways leaves the choice of the armor as it is', () {
    // All that the save keeps, and all of Jesse with the armor, after it is on.
    const kept = '''
      local all = {}
      for _, agent in ipairs{ "logic_game", "Jesse" } do
        local set = AgentGetProperties(agent)
        for _, key in ipairs(PropertyGetKeys(set)) do
          local value = PropertyGet(set, key)
          if type(value) ~= "table" then
            all[#all + 1] = agent .. tostring(key) .. tostring(value)
          end
        end
      end
      table.sort(all)
      return tostring(LogicGet("3 - Chose Magnus")) .. table.concat(all, "|")
    ''';
    for (final (button, magnus) in [(2, false), (3, true)]) {
      final without = armor(null, 108, answer: button, ask: kept);
      final run = armor(
        'both_ways',
        108,
        pressed: {85: left, 87: right, 88: right},
        answer: button,
        ask: kept,
      );
      expect(without.answer, startsWith('$magnus'));
      expect(run.answer, without.answer);
      expect(run.chores.where((c) => !c.contains('ui_peek')), without.chores);
      expect([...run.errors, ...without.errors], isEmpty);
    }
  }, skip: skip(valley));
}
