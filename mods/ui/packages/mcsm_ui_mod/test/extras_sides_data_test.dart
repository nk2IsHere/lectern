@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'scene_run.dart';

/// Lua for where [agent] is in the frame. The first number is the place across,
/// from -1 at the left edge to 1 at the right one. The others are the parts of
/// the frame above the top of the head, the chin and the knees. These are 2.15,
/// 1.5 and 0.45 m above the feet in the meshes of the game's people.
String _placeLua(String agent) =>
    '''
  local view = SceneGetCamera(AgentGetScene("Jesse"))
  local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
  local to = AgentGetWorldPos("$agent") - at
  local flat = math.sqrt(front.x * front.x + front.z * front.z)
  local side = (front.x * to.z - front.z * to.x) / flat
  local ahead = (front.x * to.x + front.z * to.z) / flat
  local reach = math.tan(math.rad(AgentGetProperty(view, "Field of View") / 2))
  local all = { side / (ahead * flat) / reach * 9 / 16 }
  for _, height in ipairs{ 2.15, 1.5, 0.45 } do
    local up = to.y + height
    local depth = ahead * flat + up * front.y
    all[#all + 1] = 0.5 - (up * flat - ahead * front.y) / depth / reach / 2
  end
  return table.concat(all, " ")
''';

typedef _Place = ({double across, double top, double chin, double knees});

_Place _place(Object? answer) {
  final [across, top, chin, knees] = [
    for (final v in '$answer'.split(' ')) double.parse(v),
  ];
  return (across: across, top: top, chin: chin, knees: knees);
}

/// Lua for the people whom the camera is too close to while the mod has it. It
/// gives those of whom a part is in the frame and less than 1.5 m away, where a
/// body fills it, and those whom the near plane cuts open. A person is a box of
/// 0.7 m by 2.15.
const _tooClose = '''
  local scene = AgentGetScene("Jesse")
  local view = SceneGetCamera(scene)
  if not PropertyIsLocal(AgentGetTransientProperties(view), "Field of View") then return "" end
  local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
  local flat = math.sqrt(front.x * front.x + front.z * front.z)
  local right = Vector(-front.z / flat, 0, front.x / flat)
  local up = Vector(-front.y * front.x / flat, flat, -front.y * front.z / flat)
  local reach = math.tan(math.rad(AgentGetProperty(view, "Field of View") / 2))
  local near = AgentGetProperty(view, "Clip Plane - Near")
  local all = {}
  for _, agent in ipairs(SceneGetAgents(scene)) do
    local name = AgentGetName(agent)
    if AgentHasProperty(agent, "Skeleton File") and not AgentIsHidden(agent)
        and not name:find("^obj_") and not name:find("^fx_") then
      local feet, shown, cut, close = AgentGetWorldPos(agent), false, false, false
      for x = -0.35, 0.36, 0.175 do for z = -0.35, 0.36, 0.175 do for y = 0, 2.16, 0.215 do
        local to = Vector(feet.x + x, feet.y + y, feet.z + z) - at
        local depth = VectorDot(to, front)
        if depth > 0 and math.abs(VectorDot(to, right)) < depth * reach * 16 / 9
            and math.abs(VectorDot(to, up)) < depth * reach then
          if depth < near then cut = true else
            shown = true
            if VectorLength(to) < 1.5 then close = true end
          end
        end
      end end end
      if shown and (cut or close) then all[#all + 1] = name end
    end
  end
  return table.concat(all, " ")
''';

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
      void Function(GameSession)? each,
    }) => playScene(
      graveyard,
      'CreepyMansionGraveyard',
      dialog: 'env_creepyMansionGraveyard_parlor.dlog',
      node: 'cs_cassieEscapes',
      option: option,
      pressed: pressed,
      answers: answers,
      until: until,
      each: each,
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
    // An answer taken from a side ends the look, and no person was in the way.
    final close = <String>{};
    final answered = question(
      'both_ways',
      21,
      pressed: {15.5: left, 16.5: right, 17.5: right},
      answers: {19: 2},
      each: (g) => close.add(g.lua.sm.doString(_tooClose).first),
    );
    expect(close, {''});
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
    ).across;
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
    Map<double, String> clicks = const {},
    bool record = false,
    InputReplay? replay,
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
    clicks: clicks,
    record: record,
    replay: replay,
    ask: ask,
    each: each,
  );

  test('Look Both Ways shows each armor as long as the question waits', () {
    // Where the two are, at these times.
    const at = [84.0, 86.0, 89.0, 106.0, 109.0];
    final seen = <(_Place, _Place)>[], near = <double>[];
    final close = <String>{};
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
        close.add(g.lua.sm.doString(_tooClose).first);
        if (seen.length == at.length || g.clock < at[seen.length]) return;
        _Place place(String agent) =>
            _place(g.lua.sm.doString(_placeLua(agent)).first);
        seen.add((place('Ellie'), place('Magnus')));
        near.add(
          double.parse(
            g.lua.sm.doString('''
              return tostring(AgentGetProperty(
                SceneGetCamera(AgentGetScene("Jesse")), "Clip Plane - Near"))
            ''').first,
          ),
        );
      },
    );
    expect(run.errors, isEmpty);
    // The camera goes close by Jesse into the stair, which ends 4 m before it.
    // The near plane leaves out both.
    expect(close, {''});
    expect(near.first, lessThan(0.5));
    expect(near.skip(1), everyElement(inInclusiveRange(4, 4.5)));
    // Ellegaard is on the left of the waiting shot and Magnus on the right.
    expect(seen[0].$1.across, inInclusiveRange(-1, 0));
    expect(seen[0].$2.across, inInclusiveRange(0.2, 1));
    // Each look is for the armor of one of them, from the knees to the top of
    // the head. The buttons begin at 0.77 of the frame.
    for (final (shown, other) in [
      (seen[1].$1, seen[1].$2),
      (seen[3].$1, seen[3].$2),
      (seen[2].$2, seen[2].$1),
      (seen[4].$2, seen[4].$1),
    ]) {
      expect(shown.across.abs(), lessThan(0.4));
      expect(shown.top, inInclusiveRange(0.05, 0.15));
      expect(shown.knees, inInclusiveRange(0.65, 0.76));
      expect(shown.chin - shown.top, lessThan(0.25));
      expect(other.across.abs(), greaterThan(0.8));
    }
  }, skip: skip(valley));

  test('Look Both Ways leaves the choice of the armor as it is', () {
    // All that the save keeps, all of Jesse with the armor on, and the view.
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
      local view = SceneGetCamera(AgentGetScene("Jesse"))
      for _, key in ipairs{ "Clip Plane - Near", "Field of View" } do
        all[#all + 1] = tostring(AgentGetProperty(view, key))
      end
      return tostring(LogicGet("3 - Chose Magnus")) .. table.concat(all, "|")
    ''';
    const shot = '''
      local at = AgentGetWorldPos(SceneGetCamera(AgentGetScene("Jesse")))
      if VectorDistance(at, Vector(-1.06, 1, -83.25)) < 0.1 then return "side" end
      return VectorDistance(at, Vector(-1.55, 4.24, -83.9)) < 0.5 and "question" or "other"
    ''';
    for (final (button, magnus) in [(2, false), (3, true)]) {
      final without = armor(null, 108, answer: button, ask: kept);
      final shots = <String>{};
      final run = armor(
        'both_ways',
        108,
        pressed: {85: left, 87: right, 88: right},
        answer: button,
        ask: kept,
        each: (g) {
          if (g.clock < 90 || g.clock > 95) return;
          shots.add(g.lua.sm.doString(shot).first);
        },
      );
      // The scene of the answer cuts in without the shot of the question.
      expect(shots, contains('side'));
      expect(shots, isNot(contains('question')));
      expect(without.answer, startsWith('$magnus'));
      expect(run.answer, without.answer);
      expect(run.chores.where((c) => !c.contains('ui_peek')), without.chores);
      expect([...run.errors, ...without.errors], isEmpty);
    }
  }, skip: skip(valley));

  // The buttons that show, and whether the interface draws the first answer on
  // the left.
  (String, bool) buttons(GameSession g) => (
    g.lua.sm.doString('''
      local all = {}
      for _, kind in ipairs{ "mouse", "controller" } do for index = 1, 4 do
        local button = "ui_dialog_" .. kind .. index
        if AgentExists(button) and not AgentIsHidden(button) then
          all[#all + 1] = kind .. index
        end
      end end
      return table.concat(all, " ")
    ''').first,
    g.prismUi!.model.get('dialog', 'scene', 'firstLeft') == true,
  );

  test('Look Both Ways puts the answers on the sides of their places', () {
    final seen = <(String, bool)>{}, without = <(String, bool)>{};
    final run = armor(
      'both_ways',
      108,
      clicks: {106.0: 'ui_dialog_mouse2'},
      each: (g) => seen.add(buttons(g)),
    );
    expect(run.errors, isEmpty);
    // The first answer is Ellegaard's, who is on the left. The button that is
    // picked alone still stays where it was.
    expect(
      seen,
      containsAll([('mouse2 mouse3', true), ('mouse2', true), ('', false)]),
    );
    expect(seen, isNot(contains(('mouse2', false))));
    armor(null, 88, each: (g) => without.add(buttons(g)));
    expect(without.every((s) => !s.$2), isTrue);
    // The first answer of the parlor is to dig, which is on the right already.
    final parlor = <(String, bool)>{};
    playScene(
      graveyard,
      'CreepyMansionGraveyard',
      dialog: 'env_creepyMansionGraveyard_parlor.dlog',
      node: 'cs_cassieEscapes',
      option: 'both_ways',
      until: 17,
      each: (g) => parlor.add(buttons(g)),
    );
    expect(parlor, contains(('mouse2 mouse3', false)));
    expect(parlor.every((s) => !s.$2), isTrue);
  }, skip: skip(valley));

  // The scenes after the answers: Ellegaard's armor, and Magnus's.
  const scenes = [
    'env_sorenValley_cs_thePerfectWitherstorm_10',
    'env_sorenValley_cs_thePerfectWitherstorm_11',
  ];

  test('A change of the device presses nothing with Look Both Ways', () {
    // The text of each button that shows, after each change of them.
    final seen = <String>[];
    final run = armor(
      'both_ways',
      96,
      clicks: {91.0: 'ui_dialog_mouse3'},
      each: (g) {
        if (g.clock > 85 && g.clock < 88) {
          g.controls.pad = padOf([if (g.clock < 85.2) const PadInput('lb')]);
        }
        final now = g.lua.sm.doString('''
          local all = {}
          for _, name in ipairs{ "mouse2", "mouse3", "controller2", "controller3" } do
            local button = "ui_dialog_" .. name
            if AgentExists(button) and not AgentIsHidden(button) then
              local text = AgentGetProperty(button, "Text String")
              all[#all + 1] = name .. (text:find("Magnus") and " Magnus" or " Ellegaard")
            end
          end
          return table.concat(all, ", ")
        ''').first;
        if (seen.isEmpty || seen.last != now) seen.add(now);
      },
    );
    // On a pad the game itself has the first answer on X, at the left. The
    // first click after it only brings the mouse back.
    const mouse = 'mouse2 Ellegaard, mouse3 Magnus';
    expect(seen.skipWhile((s) => s != mouse), [
      mouse,
      'controller2 Magnus, controller3 Ellegaard',
      mouse,
    ]);
    expect(scenes.map(run.count), [0, 0]);
    expect(run.errors, isEmpty);
  }, skip: skip(valley));

  test('A recorded click gives the same answer with Look Both Ways', () {
    for (final answer in [0, 1]) {
      final made = armor(
        null,
        92,
        clicks: {90.0: 'ui_dialog_mouse${answer + 2}'},
        record: true,
      );
      for (final option in [null, 'both_ways']) {
        final again = armor(
          option,
          92,
          replay: InputReplay.lines(made.recording),
        );
        expect(again.count(scenes[answer]), 1, reason: '$answer $option');
        expect(again.count(scenes[1 - answer]), 0, reason: '$answer $option');
        expect(again.chores.where((c) => !c.contains('ui_peek')), made.chores);
        expect(again.errors, isEmpty);
      }
    }
  }, skip: skip(valley));
}
