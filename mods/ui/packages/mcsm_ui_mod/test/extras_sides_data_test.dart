@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import 'scene_run.dart';

/// Lua for where [agent] is in the frame. The first number is the place across,
/// from -1 at the left edge to 1 at the right one. The others are the parts of
/// the frame above the top of the head, the chin and the knees. These are 2.15,
/// 1.5 and 0.45 m above the feet in the meshes of the game's people. The game
/// draws three quarters of "Field of View" from the bottom to the top.
String _placeLua(String agent) =>
    '''
  local view = SceneGetCamera(AgentGetScene("Jesse"))
  local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
  local to = AgentGetWorldPos("$agent") - at
  local flat = math.sqrt(front.x * front.x + front.z * front.z)
  local side = (front.x * to.z - front.z * to.x) / flat
  local ahead = (front.x * to.x + front.z * to.z) / flat
  local reach = math.tan(math.rad(AgentGetProperty(view, "Field of View") * 0.75 / 2))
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

/// Boxes round the drawn meshes of Ellegaard and Magnus in the space of their
/// joints, each as wide as the wider of the two. Nobody else but Jesse comes
/// near the camera.
final _body = <String, (Vector3, Vector3)>{
  'head': (Vector3(-0.44, -0.04, -0.33), Vector3(0.44, 0.59, 0.24)),
  'spine1': (Vector3(-0.26, 0.03, -0.12), Vector3(0.26, 0.1, 0.13)),
  'spine4': (Vector3(-0.26, -0.03, -0.12), Vector3(0.26, 0.28, 0.13)),
  for (final side in ['L', 'R']) ...{
    'arm_$side': (Vector3(-0.13, -0.12, -0.14), Vector3(0.13, 0.14, 0.14)),
    'elbow_$side': (Vector3(-0.12, -0.12, 0.12), Vector3(0.12, 0.12, 0.43)),
    'leg_$side': (Vector3(-0.12, -0.26, -0.12), Vector3(0.12, 0, 0.13)),
    'ankle_$side': (Vector3(-0.14, -0.13, -0.14), Vector3(0.13, 0, 0.15)),
  },
};

/// The two of Ep103 who offer their armor. They stand in their places, but a
/// start in the middle of the scene leaves them hidden.
const _offering = ['Ellie', 'Magnus'];

/// The camera of the scene in this frame.
class _View {
  /// Null while the scene and not the mod has the camera.
  static _View? of(GameSession g) {
    final all = g.lua.sm.doString('''
      local view = SceneGetCamera(AgentGetScene("Jesse"))
      if not PropertyIsLocal(AgentGetTransientProperties(view), "Field of View") then return "" end
      local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
      return string.format("%f %f %f %f %f %f %f %f", at.x, at.y, at.z, front.x, front.y, front.z,
        AgentGetProperty(view, "Field of View"), AgentGetProperty(view, "Clip Plane - Near"))
    ''').first;
    if (all.isEmpty) return null;
    return _View([for (final n in all.split(' ')) double.parse(n)]);
  }

  _View(List<double> v)
    : at = Vector3(v[0], v[1], v[2]),
      front = Vector3(v[3], v[4], v[5]),
      right = Vector3(-v[5], 0, v[3])..normalize(),
      reach = math.tan(v[6] * 0.75 * math.pi / 360),
      near = v[7];

  final Vector3 at, front, right;
  late final up = right.cross(front);

  /// Half the height of the frame a metre before the camera.
  final double reach;
  final double near;
}

/// The eight corners of the box from [low] to [high] at a joint of [agent].
Iterable<Vector3> _corners(
  GameSession g,
  GameAgent agent,
  String joint,
  Vector3 low,
  Vector3 high,
) sync* {
  final pose = g.runtime.world.jointLocal(agent.name, joint);
  if (pose == null) return;
  final (place, turn) = agent.world;
  for (var i = 0; i < 8; i++) {
    final p = pose.transform3(
      Vector3(
        i & 1 == 0 ? low.x : high.x,
        i & 2 == 0 ? low.y : high.y,
        i & 4 == 0 ? low.z : high.z,
      ),
    );
    final w = place + turn.rotate(Vec(p.x, p.y, p.z));
    yield Vector3(w.x, w.y, w.z);
  }
}

/// The part of the frame above [agent]'s hair or cap. Nobody's drawn head
/// reaches more than 0.65 m above its joint.
double _above(GameSession g, _View view, String agent) => [
  for (final corner in _corners(
    g,
    g.scenes.findAgent(agent)!,
    'head',
    Vector3(-0.3, 0, -0.3),
    Vector3(0.3, 0.65, 0.25),
  ))
    if (corner - view.at case final to)
      0.5 - to.dot(view.up) / to.dot(view.front) / view.reach / 2,
].reduce(math.min);

/// What is wrong in the frame while the mod has the camera. The cover with which
/// a scene fades in has to be gone. Nobody in the frame may be nearer than
/// 1.5 m, where a body fills it. The near plane has a person wholly before it or
/// at least 0.3 m behind it, as it would cut that person open.
String _wrong(GameSession g) {
  final view = _View.of(g);
  if (view == null) return '';
  final wrong = <String>[];
  final cover = g.scenes.findAgent('ui_overlay');
  if (cover != null && !cover.hidden) wrong.add(cover.name);
  for (final agent in g.scenes.findAgent('Jesse')!.scene.agents) {
    final there = !agent.hidden || _offering.contains(agent.name);
    if (!there || g.runtime.world.jointLocal(agent.name, 'head') == null) {
      continue;
    }
    var closest = double.infinity, first = double.infinity, last = 0.0;
    for (final MapEntry(key: joint, value: (low, high)) in _body.entries) {
      for (final corner in _corners(g, agent, joint, low, high)) {
        final to = corner - view.at, depth = to.dot(view.front);
        // A corner a little beside the frame can belong to a part in it.
        if (depth <= 0 ||
            to.dot(view.right).abs() > depth * view.reach * 16 / 9 + 0.2 ||
            to.dot(view.up).abs() > depth * view.reach + 0.2) {
          continue;
        }
        first = math.min(first, depth);
        last = math.max(last, depth);
        if (depth > view.near) closest = math.min(closest, to.length);
      }
    }
    if (last > view.near && (closest < 1.5 || first < view.near + 0.3)) {
      wrong.add(agent.name);
    }
  }
  return wrong.join(' ');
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
      each: (g) => close.add(_wrong(g)),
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
    // Stampy stands a little beside the right edge.
    expect(side('StampyCat', null), inInclusiveRange(1, 1.5));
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
        close.add(_wrong(g));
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
    // The near plane leaves out both and cuts nobody.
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

  // The questions that address one of two sides of a quarrel: the start, the
  // seconds at which the question opens and closes, and who is at its left and
  // its right. The map room fades in until second 7.4. The leaders wait for an
  // answer without an end, and move as long as their chore of 25 seconds.
  final map = convertedSlice('ep102_male', season: 's1');
  final meeting = convertedSlice('ep105_male', season: 's1');
  for (final (slice, script, dialog, node, start, opens, closes, who) in [
    (
      map,
      'TempleHub',
      'env_templeHub',
      'cs_enterMapRoom_withEllie',
      8.0,
      130.4,
      142.5,
      ('Ellie', 'Axel'),
    ),
    (
      map,
      'TempleHub',
      'env_templeHub',
      'cs_enterMapRoom_withMagnus',
      8.0,
      163.5,
      178.0,
      ('Magnus', 'Olivia'),
    ),
    (
      meeting,
      'NewWorld',
      'env_newWorld_return',
      'cs_taleOfTwoLeaders',
      1.0,
      58.5,
      86.0,
      ('Milo', 'Isa'),
    ),
  ]) {
    for (final (key, shown) in [(left, who.$1), (right, who.$2)]) {
      test('Look Both Ways looks at $shown as long as it can', () {
        // The largest and the smallest value of all frames of the look, as the
        // people in it move while they wait.
        final across = <double>[], above = <double>[], chin = <double>[];
        final wrong = <String>{};
        final run = playScene(
          slice,
          script,
          dialog: '$dialog.dlog',
          node: node,
          start: start,
          option: 'both_ways',
          until: closes - 0.1,
          pressed: {opens + 0.2: key},
          each: (g) {
            // This one is there in the story, and a start in the middle of the
            // scene can leave its people hidden.
            if (g.clock < start + 0.5) {
              g.lua.sm.doString('AgentHide("$shown", false)');
            }
            if (g.clock < opens) return;
            wrong.add(_wrong(g));
            if (g.clock < opens + 1) return;
            if (g.scenes.findAgent(shown)!.hidden) wrong.add('$shown hidden');
            final place = _place(g.lua.sm.doString(_placeLua(shown)).first);
            across.add(place.across.abs());
            chin.add(place.chin);
            above.add(_above(g, _View.of(g)!, shown));
          },
        );
        expect(run.errors, isEmpty);
        expect(wrong, {''});
        // Head and chest are above the buttons, whose upper row begins at 0.69.
        expect(across.reduce(math.max), lessThan(0.5));
        expect(above.reduce(math.min), inInclusiveRange(0.05, 0.3));
        expect(chin.reduce(math.max), lessThan(0.6));
      }, skip: skip(slice));
    }
  }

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
