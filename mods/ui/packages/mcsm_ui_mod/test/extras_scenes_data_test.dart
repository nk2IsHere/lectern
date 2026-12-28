@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

/// The chores that started and the errors of the scripts in a run.
class _Run {
  final chores = <String>[];
  final errors = <String>[];

  /// The value of the question at the end.
  Object? answer;

  /// The number of chores that started and whose name begins with [name].
  int count(String name) => chores.where((c) => c.startsWith(name)).length;
}

/// Plays [script] of [slice] with [option] of Story Mode Extras. The dialog
/// node [node], of the dialog [dialog] or of the scene's own, starts after a
/// second in place of the scene's own start. The buttons in [answers] answer
/// the questions at their times. The answer [reticle] of a thing that the
/// player clicks on, counted from 1, is taken as it can be. The
/// keys of [held] stay down from their time on, those of [pressed] go down for
/// a moment. The Lua of [ask] or the function [probe] gives the run its answer
/// at the end, and [each] is called after each frame.
_Run _play(
  String slice,
  String script, {
  required String? option,
  required double until,
  String? command,
  String? node,
  String? dialog,
  Map<double, int> answers = const {},
  int? reticle,
  Map<int, double> held = const {},
  Map<double, int> pressed = const {},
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
  final run = _Run();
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
        'GetTotalTime() > 1',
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
    g.tick(1 / fps);
    each?.call(g);
  }
  if (ask != null) run.answer = g.lua.sm.doString(ask).firstOrNull;
  if (probe != null) run.answer = probe(g);
  return run;
}

/// The part of the frame, from 0 to 1, that a box with the corners [low] and
/// [high] fills for the camera at [at] with the front [front] and the height
/// [fov] of its view in degrees.
double _filled(
  Vector3 low,
  Vector3 high,
  Vector3 at,
  Vector3 front,
  double fov,
) {
  const wide = 32, tall = 18;
  final right = Vector3(front.z, 0, -front.x)..normalize();
  final up = front.cross(right);
  final reach = math.tan(fov * math.pi / 360);
  var hits = 0;
  for (var i = 0; i < wide * tall; i++) {
    final x = ((i % wide + 0.5) / wide * 2 - 1) * reach * 16 / 9;
    final y = ((i ~/ wide + 0.5) / tall * 2 - 1) * reach;
    final ray = front + right * x + up * y;
    var from = 0.05, to = double.infinity;
    for (var axis = 0; axis < 3; axis++) {
      final a = (low[axis] - at[axis]) / ray[axis];
      final b = (high[axis] - at[axis]) / ray[axis];
      from = math.max(from, math.min(a, b));
      to = math.min(to, math.max(a, b));
    }
    if (from < to) hits++;
  }
  return hits / (wide * tall);
}

/// The episode [slice] in a game folder that has no other one.
String _alone(String slice) {
  final from = Directory(slice).absolute, name = from.uri.pathSegments;
  final half = name.lastWhere((s) => s.isNotEmpty);
  final game = Directory.systemTemp.createTempSync('game');
  addTearDown(() => game.deleteSync(recursive: true));
  final episode = half.split('_').first;
  for (final n in ['s${episode[2]}', episode, half]) {
    Link('${game.path}/$n').createSync('${from.parent.path}/$n');
  }
  return '${game.path}/$half';
}

/// Each new prompt of Story Mode Extras in its own scene, without an error of a
/// script.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  Object skip(String slice) =>
      SliceOverlays.playable(slice) ? false : 'no slice';

  final arena = convertedSlice('ep108_male', season: 's1');
  group('More Hearts', () {
    _Run race(String? option) => _play(
      arena,
      'ArenaLavaRace',
      command: "LogicSet('2 Lava Race - Skip to Action', true)",
      node: 'cs_tunnelsConverge',
      option: option,
      until: option == null ? 20 : 150,
    );

    test('the lava race has no hearts of its own', () {
      final run = race(null);
      expect(run.count('ui_health'), 0);
      expect(run.errors, isEmpty);
    });

    test('ten missed prompts lose the lava race', () {
      final run = race('more_hearts');
      expect(run.count('ui_health_show'), 1);
      expect(run.count('ui_health_heartLoseFull'), 10);
      expect(run.count('ui_death_show'), 1);
      expect(run.errors, isEmpty);
    });

    test('the hearts fill again in the pit of the walls battle', () {
      final run = _play(
        arena,
        'ArenaWalls',
        command: "LogicSet('3 ArenaWalls - Skip to Respawn', true)",
        option: 'more_hearts',
        until: 12,
      );
      expect(run.count('ui_health_show'), 1);
      expect(run.count('ui_health_heartRegainFull'), 10);
      expect(run.errors, isEmpty);
    });

    test('the hearts go as Em finishes the lava race', () {
      final run = _play(
        arena,
        'ArenaLavaRace',
        command: "LogicSet('2 Lava Race - Skip to Action', true)",
        node: 'cs_emFinishesRace',
        option: 'more_hearts',
        until: 5,
      );
      expect(run.count('ui_health_show'), 1);
      expect(run.count('ui_health_hide'), 1);
      expect(run.errors, isEmpty);
    });
  }, skip: skip(arena));

  test('Fake Death shows the screen of a lost game and loads nothing', () {
    _Run defeat(String? option) => _play(
      arena,
      'ArenaWalls',
      command: "LogicSet('3 ArenaWalls - Skip to Battle', true)",
      node: 'cs_jesseEliminated',
      option: option,
      until: 55,
      pressed: {39: 0x0D},
    );
    final without = defeat(null), run = defeat('fake_death');
    expect(without.count('ui_death'), 0);
    expect(run.count('ui_death_show'), 1);
    expect(run.count('ui_death_hide'), 1);
    // The scenes after it start once, in their order.
    List<String> scenes(_Run r) => [
      for (final c in r.chores)
        if (c.startsWith('env_arenaWalls_battle')) c,
    ];
    expect(scenes(run), scenes(without).take(scenes(run).length));
    expect(run.count('env_arenaWalls_battle_cs_cavalryRescues_1'), 1);
    expect([...run.errors, ...without.errors], isEmpty);
  }, skip: skip(arena));

  test('Farmland lies under the wheat unless Ep104 is missing', () {
    _Run village(String slice) => _play(
      slice,
      'SnowyVillage',
      option: 'farmland',
      until: 1.5,
      ask: 'return tostring(AgentExists("obj_extraFarmland_14"))',
    );
    final run = village(arena), alone = village(_alone(arena));
    expect([run.answer, alone.answer], ['true', 'false']);
    expect([...run.errors, ...alone.errors], isEmpty);
  }, skip: Platform.isWindows ? 'links need rights' : skip(arena));

  final storm = convertedSlice('ep104_male', season: 's1');
  test('Hold On to Reuben shows a struggle and leaves the scene its time', () {
    _Run sacrifice(String? option) => _play(
      storm,
      'WitherstormInterior',
      node: 'cs_reubensUltimateSacrifice',
      option: option,
      until: 18,
      pilot: true,
    );
    final without = sacrifice(null), run = sacrifice('hold_reuben');
    expect(without.count('ui_struggle'), 0);
    expect(run.count('ui_struggle_mashShow'), 1);
    expect(run.count('ui_struggle_mashFinish'), 0);
    expect([
      for (final c in run.chores)
        if (!c.toLowerCase().contains('struggle')) c,
    ], without.chores);
    expect([...run.errors, ...without.errors], isEmpty);
  }, skip: skip(storm));

  final temple = convertedSlice('ep201_male', season: 's2');
  group('More Buttons', () {
    _Run escape(
      String script, {
      String? node,
      int key = 0x57,
      double from = 0,
    }) => _play(
      temple,
      script,
      command: "LogicSet('bEnteredSeaTempleInteriorCenter', true)",
      node: node,
      option: 'more_buttons',
      until: from + 22,
      held: {key: from},
      pressed: {from + (key == 0x57 ? 5.6 : 3.1): key == 0x57 ? 0x45 : 0x51},
    );

    test('the run through the cave asks for three and ends without two', () {
      final run = escape('CaveWonders', from: 33.6);
      expect(run.count('ui_quicktimeEvent_promptShow'), 3);
      expect(run.count('ui_quicktimeEvent_promptSucceed'), 1);
      expect(run.count('ui_quicktimeEvent_promptFail'), 2);
      expect(run.count('env_caveWonders_return_amb_runEnd'), 1);
      expect(run.errors, isEmpty);
    });

    test('the swim out of the temple asks for three and ends without two', () {
      final run = escape(
        'SeaTempleInteriorCenter',
        node: 'cs_escapeRouteOpens',
        key: 0x53,
        from: 26,
      );
      expect(run.count('ui_quicktimeEvent_promptShow'), 3);
      expect(run.count('ui_quicktimeEvent_promptSucceed'), 1);
      expect(run.count('ui_quicktimeEvent_promptFail'), 2);
      expect(run.count('env_seaTempleInterior_escape_amb_avoidGrabWater'), 1);
      expect(run.errors, isEmpty);
    });
  }, skip: skip(temple));

  final ride = convertedSlice('ep202_male', season: 's2');
  test('Wooden Button leaves the button of stone without Ep203', () {
    _Run gallery(String slice) => _play(
      slice,
      'WonderlandRideB',
      option: 'wooden_button',
      until: 2,
      ask: 'return ResourceGetName(AgentGetProperty("obj_button", "D3D Mesh"))',
    );
    final run = gallery(ride);
    expect(run.answer, 'obj_buttonWood201.d3dmesh');
    final alone = gallery(_alone(ride));
    expect(alone.answer, 'obj_button201.d3dmesh');
    expect([...run.errors, ...alone.errors], isEmpty);
  }, skip: Platform.isWindows ? 'links need rights' : skip(ride));

  final maze = convertedSlice('ep203_male', season: 's2');
  group('Block Chips', () {
    /// Expects chips in the air [from] seconds after the start and none when
    /// they are [gone].
    void flies(_Run Function(double until) play, double from, double gone) {
      final during = play(from), after = play(gone);
      expect([during.answer, after.answer], ['true', 'false']);
      expect([...during.errors, ...after.errors], isEmpty);
    }

    String asked(String block) =>
        'return tostring(AgentExists("obj_extraChip_${block}_1"))';

    test('fly from a pane that Jesse breaks in the tower', () {
      flies(
        (until) => _play(
          maze,
          'PrisonMaze',
          command: "LogicSet('bEnteredPrisonMaze', true)",
          dialog: 'env_prisonMaze_tower.dlog',
          node: 'cs_escape',
          option: 'block_chips',
          until: until,
          pilot: true,
          ask: asked('obj_buildingBreakablePrisonMaze06'),
        ),
        10.5,
        11.5,
      );
    }, skip: skip(maze));

    final mansion = convertedSlice('ep106_male', season: 's1');
    test('fly from the sand in the parlor', () {
      flies(
        (until) => _play(
          mansion,
          'CreepyMansionGraveyard',
          command:
              "LogicSet('Debug - Dialog', 'env_creepyMansionGraveyard_parlor.dlog')",
          node: 'cs_failDig',
          option: 'block_chips',
          until: until,
          ask: asked('obj_blockSandGraveyardF'),
        ),
        5.2,
        6,
      );
    }, skip: skip(mansion));
  });

  test('Maze Explosion throws stones and leaves the scene its time', () {
    _Run explosion(String? option, double until) => _play(
      maze,
      'PrisonMaze',
      node: 'amb_spiderCreeperAhead',
      option: option,
      until: until,
      pilot: true,
      ask:
          'return tostring(AgentExists("obj_extraChip_obj_mazeWallPieceCapA_40"))'
          ' .. " " .. tostring(AgentExists("fx_extraMazeDust"))',
    );
    final without = explosion(null, 20);
    final during = explosion('maze_explosion', 11.5);
    final after = explosion('maze_explosion', 20);
    expect(
      [without.answer, during.answer, after.answer],
      ['false false', 'true true', 'false true'],
    );
    expect(after.chores, without.chores);
    expect([...without.errors, ...during.errors, ...after.errors], isEmpty);
  }, skip: skip(maze));

  test(
    'Dodge the Golem ends with a failed prompt and leaves the scene its time',
    () {
      _Run corner(String? option) => _play(
        maze,
        'PrisonMaze',
        node: 'cs_lookStairs',
        option: option,
        until: 28,
        pressed: {20: 0x41, 20.8: 0x44},
      );
      final without = corner(null), run = corner('golem');
      expect(without.count('ui_quicktimeEvent_arrow'), 0);
      expect(run.count('ui_quicktimeEvent_arrowShow'), 3);
      expect(run.count('ui_quicktimeEvent_arrowSucceed'), 2);
      expect(run.count('ui_quicktimeEvent_arrowFail'), 1);
      expect(run.count('env_prisonMaze_fail'), 0);
      expect(run.count('env_prisonMaze_cs_Exit_1'), 1);
      expect([...run.errors, ...without.errors], isEmpty);
    },
    skip: skip(maze),
  );

  test("Gauntlet's Power glows with the pickaxe and leaves the scene its "
      'time', () {
    _Run escape(String? option, double until) => _play(
      ride,
      'WonderlandSpire',
      dialog: 'env_wonderlandSpire_escape.dlog',
      node: 'cs_destroyShit',
      option: option,
      until: until,
      pilot: true,
      ask:
          'return tostring(AgentExists("light_extraGauntlet"))'
          ' .. " " .. tostring(PropertyIsLocal(AgentGetTransientProperties('
          '"Jesse"), "material_skM1_jesse201_gauntletPrismarine_obj_'
          'gauntletPrismarine_M - Emissive Intensity"))',
    );
    final without = escape(null, 18);
    final during = escape('gauntlet_power', 13.5);
    final after = escape('gauntlet_power', 18);
    expect(
      [without.answer, during.answer, after.answer],
      ['false false', 'true true', 'false false'],
    );
    expect(without.count('env_wonderlandSpire_escape_struggle'), isPositive);
    expect(after.chores, without.chores);
    expect([...without.errors, ...during.errors, ...after.errors], isEmpty);
  }, skip: skip(ride));

  final underneath = convertedSlice('ep204_male', season: 's2');
  test('Pickaxes for the Stone are gone after the struggle and leave the scene '
      'its time', () {
    _Run stone(String? option, double until) => _play(
      underneath,
      'UnderneathXaraTown',
      command: 'LogicSet(kAct, 3)',
      dialog: 'env_underneathXaraTown_return.dlog',
      node: 'cs_destroyStuff',
      option: option,
      until: until,
      pilot: true,
      ask:
          'return tostring(AgentExists("obj_extraPickaxeJesse")) .. " " .. '
          'tostring(AgentExists("obj_extraPickaxePetra"))',
    );
    final without = stone(null, 20);
    final before = stone('stone_pickaxe', 14);
    final during = stone('stone_pickaxe', 16);
    final after = stone('stone_pickaxe', 20);
    expect(
      [without.answer, before.answer, during.answer, after.answer],
      ['false false', 'false false', 'true true', 'false false'],
    );
    expect(after.count('env_underneathXaraTown_return_cs_portal_1'), 1);
    expect(after.chores, without.chores);
    expect([...without.errors, ...during.errors, ...after.errors], isEmpty);
  }, skip: skip(underneath));

  test('Dropper throws the arrow out and leaves the scene its time', () {
    _Run button(String? option, double until) => _play(
      ride,
      'WonderlandRideB',
      node: 'use_hopper',
      reticle: 2,
      option: option,
      until: until,
      ask:
          'local arrow = AgentGetWorldPos("obj_arrowA") return '
          'tostring(AgentExists("obj_extraDropper")) .. '
          'string.format(" %.1f %.1f", arrow.x, arrow.y)',
    );
    // On the floor below the hopper, in front of the dropper and in the hand.
    expect(button(null, 5.5).answer, 'false -19.2 0.1');
    expect(button('dropper', 5.5).answer, 'true -18.3 0.1');
    final without = button(null, 8), run = button('dropper', 8);
    expect(run.answer, '${without.answer}'.replaceFirst('false', 'true'));
    expect(run.count('env_wonderLandRideB_use_arrows_2'), 1);
    expect(run.chores, without.chores);
    expect([...without.errors, ...run.errors], isEmpty);
  }, skip: skip(ride));

  final town = convertedSlice('ep205_male', season: 's2');
  group('A Look at You', () {
    /// The parts of Jesse's drawn face by the time, from the end of the last
    /// line on: the degrees of the head and those from its front to the
    /// camera, and the places in the head in millimetres.
    (_Run, List<(double, Map<String, double>)>) talk(
      String? option,
      double until,
    ) {
      final faces = <(double, Map<String, double>)>[];
      final run = _play(
        town,
        'BeaconTownTwisted',
        command: 'LogicSet(kAct, 3)',
        dialog: 'env_beaconTownTwisted_return.dlog',
        node: 'cs_stayInBeaconTown',
        answers: {40: 3, 75: 3},
        option: option,
        until: until,
        fps: 60,
        each: (g) {
          // The line ends 8.9 seconds after the start of its scene.
          final time = g.clock - 76.667 - 8.9;
          if (time < 0) return;
          final world = g.runtime.world;
          final head = world.jointLocal('Jesse', 'head')!;
          final inHead = head.clone()..invert();
          final turned = head.getRotation();
          final front = turned.transformed(Vector3(0, 0, 1));
          final right = turned.transformed(Vector3(1, 0, 0));
          Vector3 joint(String name) => inHead.transform3(
            world.jointLocal('Jesse', name)!.getTranslation(),
          );
          final at = g.lua.sm.doString(
            'local at = AgentWorldToLocal("Jesse", '
            'AgentGetWorldPos("cam_cutsceneChore")) return at.x, at.y, at.z, '
            'AgentGetProperty("Jesse", "Speaker - Mouth Shape")',
          );
          final camera = inHead.transform3(
            Vector3.array([for (final v in at.take(3)) double.parse(v)]),
          );
          double degrees(double radians) => radians * 180 / math.pi;
          faces.add((
            time,
            {
              'turn': degrees(math.atan2(front.x, front.z)),
              'nod': degrees(math.asin(front.y)),
              'tilt': degrees(math.asin(right.y)),
              'camera': degrees(math.atan2(camera.x, camera.z - 0.2)),
              // A millimetre is a degree of the look.
              'pupil': (joint('eye_L').x - 0.123) * 1000,
              'left lid': joint('eyelidUpper_L').y * 1000,
              'right lid': joint('eyelidUpper_R').y * 1000,
              'lower lid': joint('eyelidLower_L').y * 1000,
              'left brow': joint('brow_L').y * 1000,
              'right brow': joint('brow_R').y * 1000,
              // The mouths are meshes that take turns.
              'smile': at[3] == 'Happy' ? 1 : 0,
            },
          ));
        },
      );
      return (run, faces);
    }

    test('ends as before without the option', () {
      final (run, faces) = talk(null, 86);
      expect(run.errors, isEmpty);
      final face = faces.last.$2;
      expect(face['camera'], closeTo(-24, 1));
      expect(face['pupil'], closeTo(0, 1));
    });

    test('moves each part of the face in its own time', () {
      final (run, faces) = talk('camera_look', 88.05);
      expect(run.errors, isEmpty);
      // The times at which a part has done a tenth and nine tenths of its way,
      // which begins and ends in the span.
      (double, double) way(String part, double from, double to) {
        final span = [
          for (final (time, face) in faces)
            if (time >= from && time <= to) (time, face[part]!),
        ];
        final start = span.first.$2;
        final end = span
            .map((f) => f.$2)
            .reduce((a, b) => (a - start).abs() >= (b - start).abs() ? a : b);
        double at(double done) =>
            span.firstWhere((f) => (f.$2 - start) / (end - start) >= done).$1;
        return (at(0.1), at(0.9));
      }

      final ways = {
        'eyes': way('pupil', 0, 0.4),
        'blink': way('left lid', 0.35, 0.55),
        'turn': way('turn', 0.35, 1.05),
        'brows': way('right brow', 0.4, 1.2),
        'tilt': way('tilt', 0.5, 1.5),
        'left brow': way('left brow', 1.1, 1.45),
        'smile': way('smile', 1.4, 1.95),
        'wink': way('right lid', 1.95, 2.13),
      };
      final starts = [for (final (start, _) in ways.values) start];
      for (var i = 1; i < starts.length; i++) {
        // No two parts set off in the same frame.
        expect(starts[i] - starts[i - 1], greaterThan(0.02), reason: '$ways');
      }
      double long(String part) => ways[part]!.$2 - ways[part]!.$1;
      expect(long('eyes'), lessThan(0.06));
      expect(long('left brow'), closeTo(0.09, 0.03));
      expect(long('turn'), closeTo(0.3, 0.04));
      expect(long('tilt'), closeTo(0.58, 0.06));

      // The eyes stay in the camera while the head comes round, and the head
      // turns, nods or drifts all the time.
      const head = ['turn', 'nod', 'tilt'];
      var still = 0.0;
      for (final (i, (time, face)) in faces.indexed) {
        if (time > 0.32 && time < 2.4) {
          expect(face['pupil'], closeTo(face['camera']!, 1.6), reason: '$time');
        }
        // The lids are open but for the blink and the wink.
        if ((time < 0.38 || time > 0.62) && (time < 2 || time > 2.34)) {
          for (final lid in ['left lid', 'right lid']) {
            expect(face[lid], greaterThan(280), reason: '$lid $time');
          }
        }
        for (final (later, next) in faces.skip(i)) {
          if (head.any((p) => (next[p]! - face[p]!).abs() >= 0.1)) break;
          still = math.max(still, later - time);
        }
      }
      expect(still, lessThan(0.3));
      final face = faces.lastWhere((f) => f.$1 < 1.95).$2;
      expect(face['camera'], closeTo(-10, 2));
      expect(face['tilt'], closeTo(-4, 1));
      expect(face['left brow']! - face['right brow']!, greaterThan(35));
      expect(face['smile'], 1);
    });

    test('leaves the next scene as it is', () {
      final (run, faces) = talk('camera_look', 88.4);
      expect(run.errors, isEmpty);
      expect(run.count('env_beaconTownTwisted_return_cs_finalChoice_29'), 1);
      final face = faces.last.$2;
      expect(face['smile'], 0);
      expect(face['left brow'], closeTo(face['right brow']!, 1));
    });
  }, skip: skip(town));

  test('Dropper stays out of the shots that look past the hopper', () {
    // The most that the two blocks fill of a frame, by the scene.
    Map<String, double> filled(int answer) {
      final most = <String, double>{};
      final run = _play(
        ride,
        'WonderlandRideB',
        node: 'use_hopper',
        reticle: answer,
        option: 'dropper',
        until: 17,
        each: (g) {
          if (g.clock < 2.6) return;
          final v = g.lua.sm.doString('''
            local view = AgentGetName(SceneGetCamera(AgentGetScene("Jesse")))
            local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
            local name = "drawn"
            for _, c in ipairs(AgentGetControllers(view) or {}) do
              local chore = ResourceGetName(ControllerGetChore(c))
              if chore and chore:find("use_arrows") then name = chore end
            end
            return at.x, at.y, at.z, front.x, front.y, front.z,
              AgentGetProperty(view, "Field of View"),
              tostring(AgentIsHidden("obj_extraDropper")), name
          ''');
          if (v[7] == 'true') return;
          final [x, y, z, fx, fy, fz, fov] = [
            for (final n in v.take(7)) double.parse(n),
          ];
          final part = _filled(
            Vector3(-20, 0.94, -1.04),
            Vector3(-19, 2.94, -0.04),
            Vector3(x, y, z),
            Vector3(fx, fy, fz),
            fov,
          );
          final name = v[8];
          most[name] = math.max(most[name] ?? 0, part);
        },
      );
      expect(run.errors, isEmpty);
      return most;
    }

    // The first shot of both answers shows the blocks from the front. In the
    // scene after them they stand seven metres behind Jesse. The other shot of
    // the answers would have two fifths.
    for (final answer in [1, 2]) {
      final most = filled(answer);
      expect(most.keys, contains(contains('use_arrows_$answer')));
      for (final MapEntry(:key, :value) in most.entries) {
        final first = key.contains(RegExp('use_arrows_[12]'));
        expect(value, lessThan(first ? 0.3 : 0.2), reason: '$answer $key');
      }
    }
  }, skip: skip(ride));

  final graveyard = convertedSlice('ep106_male', season: 's1');
  test('Look Both Ways turns the camera to the side of an answer', () {
    // The camera of the scene, and whether the arrows of the peek are there.
    _Run question(
      String? option,
      double until, {
      Map<double, int> pressed = const {},
      Map<double, int> answers = const {},
    }) => _play(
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
    const left = 0x41, right = 0x44;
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
    // How far the head of an agent is from the middle of the frame, from -1 at
    // its left edge to 1 at its right one.
    double across(String agent, int? key) => double.parse(
      '${_play(graveyard, 'CreepyMansionGraveyard', dialog: 'env_creepyMansionGraveyard_parlor.dlog', node: 'cs_cassieEscapes', option: 'both_ways', until: 18, pressed: {17: ?key}, ask: '''
        local view = "cam_cutsceneChore"
        local at, front = AgentGetWorldPos(view), AgentGetForwardVec(view)
        local to = AgentGetWorldPos("$agent") - at
        local flat = math.sqrt(front.x * front.x + front.z * front.z)
        local side = (front.x * to.z - front.z * to.x) / flat
        local ahead = (front.x * to.x + front.z * to.z) / flat
        local reach = math.tan(math.rad(AgentGetProperty(view, "Field of View") / 2))
        return side / ahead / reach * 9 / 16
      ''').answer}',
    );
    // The answers of the parlor: Stacy, and Stampy, who digs.
    expect(across('StacyPlays', null), inInclusiveRange(-1, -0.2));
    expect(across('StampyCat', null), inInclusiveRange(0.2, 1));
    expect(across('StacyPlays', 0x41), closeTo(0, 0.25));
    expect(across('StampyCat', 0x44), closeTo(0, 0.25));
  }, skip: skip(graveyard));

  test('Falling Blocks break loose, bounce and rest on the ground', () {
    // The lowest corner of each block that shows, how many corners are at that
    // height and where the block is, by the time.
    const corners = '''
      local all = {}
      for index = 1, 60 do
        local name = "obj_extraFalling_" .. index
        if AgentExists(name) and not AgentIsHidden(name) then
          local size = AgentGetProperty(name, "Render Global Scale")
          local tall = size * AgentGetProperty(name, "Render Axis Scale").y
          local low, count, wide = 1000, 0, size / 2
          for _, x in ipairs{ -wide, wide } do for _, z in ipairs{ -wide, wide } do
            for _, y in ipairs{ 0, tall } do
              local height = AgentLocalToWorld(name, Vector(x, y, z)).y
              if height < low - 0.005 then low, count = height, 1
              elseif height < low + 0.005 then count = count + 1 end
            end
          end end
          local at = AgentLocalToWorld(name, Vector(0, tall / 2, 0))
          all[#all + 1] = string.format("%.3f %d %.3f %.3f %.3f", low, count, at.x, at.y, at.z)
        end
      end
      return table.concat(all, "|")
    ''';
    (_Run, List<(double, List<List<double>>)>) smash(
      String? option,
      double until,
    ) {
      final seen = <(double, List<List<double>>)>[];
      final run = _play(
        ride,
        'BeaconTownDamaged',
        dialog: 'env_beaconTownDamaged_fight.dlog',
        node: 'amb_roofSmash',
        option: option,
        until: until,
        pilot: true,
        fps: 60,
        each: (g) {
          final all = g.lua.sm.doString(corners).first;
          if (all.isEmpty) return;
          seen.add((
            g.clock,
            [
              for (final block in all.split('|'))
                [for (final v in block.split(' ')) double.parse(v)],
            ],
          ));
        },
      );
      return (run, seen);
    }

    final (without, none) = smash(null, 12);
    final (run, seen) = smash('falling_blocks', 12);
    expect(none, isEmpty);
    expect(run.chores, without.chores);
    expect([...run.errors, ...without.errors], isEmpty);

    // They stand in the house as the hit takes its pieces away. In the seconds
    // after it each one flies, meets the ground twice and rests.
    final (hit, first) = seen.first;
    expect(first.length, 47);
    final starts = <double>[], rests = <double>[];
    for (var block = 0; block < first.length; block++) {
      final way = [for (final (time, all) in seen) (time - hit, all[block])];
      final ground = way.last.$2[0].roundToDouble();
      expect(ground, anyOf(0, 1));
      expect(way.first.$2[0], greaterThan(ground));
      bool moved((double, List<double>) a, (double, List<double>) b) =>
          [2, 3, 4].any((v) => (a.$2[v] - b.$2[v]).abs() > 0.002);
      starts.add(way.firstWhere((w) => moved(w, way.first)).$1);
      rests.add(way.lastWhere((w) => moved(w, way.last)).$1);
      var bounces = 0;
      for (var i = 1; i < way.length; i++) {
        expect(way[i].$2[0], greaterThan(ground - 0.02), reason: '$block');
        final down = i > 1 && way[i - 1].$2[3] < way[i - 2].$2[3];
        if (down && way[i].$2[3] > way[i - 1].$2[3]) bounces++;
      }
      expect(bounces, 2, reason: '$block');
      // It lies on a face, whose four corners are on the ground.
      expect(way.last.$2[0], closeTo(ground, 0.005));
      expect(way.last.$2[1], 4);
    }
    starts.sort();
    expect(starts.last - starts.first, inInclusiveRange(0.3, 0.6));
    expect(starts.toSet().length, greaterThan(20));
    // All rest before the scene cuts, 3.6 seconds after the hit.
    expect(rests.reduce(math.max), lessThan(3.4));
    final last = seen.last.$2;
    for (final (i, a) in last.indexed) {
      for (final b in last.skip(i + 1)) {
        final apart = math.sqrt(
          math.pow(a[2] - b[2], 2) + math.pow(a[4] - b[4], 2),
        );
        expect(apart, greaterThan(1));
      }
    }
  }, skip: skip(ride));
}
