@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_audio/mcsm_audio.dart' show SliceAudio;
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'enemies.dart';

/// The first fights of the game, in the wilderness of Ep101, played by a hand
/// that goes to the nearest zombie and swings.
void main() {
  final slice = convertedSlice('ep101_male', season: 's1');
  final skip = Directory(slice).existsSync() ? false : 'no slice at $slice';

  setUpAll(() {
    registerUiMod();
    registerCombatMod();
    final dir = Directory.systemTemp.createTempSync('combat');
    File('${dir.path}/${PlayerMods.stateFile}').writeAsStringSync(
      jsonEncode({
        'mods': [
          {
            'id': combatMod,
            'on': true,
            'options': {'difficulty': 'Normal'},
          },
        ],
      }),
    );
    PlayerMods.root = dir.path;
    addTearDown(() {
      PlayerMods.root = null;
      dir.deleteSync(recursive: true);
    });
  });

  final errors = <String>[];
  setUp(errors.clear);

  /// The night from the dialog [node] on.
  GameSession night(String node) {
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      log: (m) {
        if (m.contains('ScriptError') || m.contains('Free Combat')) {
          errors.add(m);
        }
      },
    );
    g
      ..setDevice(1920, 1080)
      ..controls.focused = true
      ..bootDebugEntry(g.bootEpisodeSet, 'Wilderness', null)
      ..drive = DriveScript([
        DriveStep(
          'GetTotalTime() > 4',
          'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
              "Game_SetSceneDialog('env_wilderness.dlog') "
              "Dialog_Run('env_wilderness.dlog', '$node', false)",
        ),
      ]);
    return g;
  }

  Fight? fightOf(GameSession g) =>
      (g.extensions.stateOf(combatMod) as CombatState?)?.fight;

  bool plays(GameSession g, String chore) => g.runtime.engine.playing.any(
    (i) => (g.choreOf[i.controller] ?? '').toLowerCase().contains(chore),
  );
  final kHearts = symbolOfLua('Health - Current');

  /// One frame of the hand.
  void play(GameSession g) {
    final keys = g.controls.keysDown..clear();
    if (fightOf(g) case final f?) {
      Foe? near;
      for (final o in f.foes) {
        if (o.alive && (near == null || o.away < near.away)) near = o;
      }
      var turn = 0.0;
      if (near != null) {
        final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
        turn = wrapAngle(way - f.follow.yaw) * 0.12 / math.pi;
        if (near.away > 2.4) keys.add(0x57);
        if (near.away < 1.6) keys.add(0x53);
        if (near.away < 2.8 && f.attack.sword.ready >= 1) {
          g
            ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
            ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
        }
      }
      g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
    }
    g.tick(1 / 60);
  }

  /// Plays until [done], at most [seconds].
  void until(GameSession g, bool Function() done, double seconds, String what) {
    final to = g.clock + seconds;
    while (!done() && g.clock < to) {
      play(g);
    }
    expect(done(), isTrue, reason: what);
  }

  test('the first hit and the last one have their scenes, then five zombies '
      'come and the story goes on', () {
    final g = night('cs_combatBegins');
    until(g, () => fightOf(g) != null, 30, 'the first fight');
    final first = fightOf(g)!;
    expect(first.x, closeTo(196.53, 0.1));
    expect(first.z, closeTo(5.09, 0.1));
    expect(first.foes.single.agent.name, 'Zombie01');
    expect(first.foes.single.z, closeTo(2.3, 0.1));
    // The name of the only weapon is a text in this episode.
    expect(first.attack.swordOf(g)?.name, 'obj_swordWooden');
    until(g, () => plays(g, 'cs_firsthit'), 15, 'the scene of the first hit');
    expect(fightOf(g), isNull);
    until(g, () => fightOf(g) != null, 8, 'the fight goes on');
    // Where the scene left Jesse and the zombie.
    final again = fightOf(g)!, zombie = again.foes.single;
    expect(again.starts, isFalse);
    expect((again.x - first.x).abs() + (again.z - first.z).abs(), lessThan(9));
    until(g, () => zombie.health == 2, 0.5, 'with what the first hit left');
    until(g, () => plays(g, 'zombiedeathblow1'), 20, 'the scene of the death');
    until(g, () => fightOf(g) != null, 20, 'the second fight');

    final f = fightOf(g)!, watch = EnemyWatch(), from = g.clock;
    expect(f.x, closeTo(209.21, 0.1));
    expect(f.z, closeTo(10.65, 0.1));
    var held = 0, dead = 0;
    while (fightOf(g) != null && g.clock < from + 90) {
      play(g);
      watch.see(f, g.dt);
      dead = f.stage.dead;
      if (g.clock > from + 0.5 && !f.stage.isOver && g.render.held) held++;
    }
    expect((fightOf(g), dead), (null, 5));
    // A camera that the player turns does not stand still at a death.
    expect(held, 0);
    expect(watch.longestOff, lessThan(0.4));
    expect(watch.turns, 1);
    expect(watch.longestStill, lessThan(3));
    // The scene after the last death, without the one of the first of two.
    expect(plays(g, 'zombiedeathblow2_1'), isTrue);
    for (var i = 0; i < 240; i++) {
      play(g);
    }
    bool isCopy(GameAgent a) => a.name.startsWith('freeCombat_');
    for (final s in g.scenes.active) {
      expect(s.agents.where(isCopy).map((a) => a.name), isEmpty);
    }
    expect(layersOf(g), isEmpty);
    expect(errors, isEmpty);
  }, skip: skip);

  test('who loses the second fight begins it again', () {
    final g = night('cs_combatBegins');
    bool second() =>
        fightOf(g)?.values.place.stage.chore.contains('SecondWave') ?? false;
    until(g, second, 60, 'the second fight');
    // The game's row of hearts comes in the first frames.
    for (var i = 0; i < 30; i++) {
      g.tick(1 / 60);
    }
    final from = g.clock;
    while (fightOf(g) != null && g.clock < from + 30) {
      g.propsOf(fightOf(g)!.player).set(kHearts, 0.1);
      g.tick(1 / 60);
    }
    expect(fightOf(g), isNull, reason: 'the fight is lost');
    final lost = g.clock;
    var was = false;
    while (fightOf(g) == null && g.clock < lost + 40) {
      final on = g.clock > lost + 6 && (g.clock * 2).floor().isEven;
      if (on != was) g.post(InputEvent(0x0d, on ? 0 : 1));
      was = on;
      g.tick(1 / 60);
    }
    expect(second(), isTrue);
    final f = fightOf(g)!;
    expect(f.x, closeTo(209.21, 0.1));
    expect(f.foes.map((o) => o.agent.name), ['Zombie02', 'Zombie03']);
    // Nothing else moves the zombies, and they come.
    for (var i = 0; i < 480; i++) {
      g.tick(1 / 60);
    }
    expect(f.foes.map((o) => o.away), everyElement(lessThan(5)));
    expect(errors, isEmpty);
  }, skip: skip);

  test('the episode has each sound of the fight', () {
    final g = night('cs_combatBegins');
    until(g, () => fightOf(g) != null, 30, 'the first fight');
    final v = fightOf(g)!.values, k = v.impact, zombie = v.foes['ZombieSpawn']!;
    final has = {
      for (final b in SliceAudio.load(slice).banks) ...b.jsonByPath.keys,
    };
    for (final event in [
      for (final p in [
        ...k.swish, ...k.hit, ...k.critical, ...k.last, ...zombie.struck, //
        ...zombie.pretend.voices, ...v.sword.sweep.sound,
        for (final b in k.blade.values) ...b,
      ])
        for (final e in p.any) e.startsWith('event:') ? e : k.folder + e,
      v.jump.sound, v.jump.land, //
    ]) {
      expect(has, contains(event));
    }
  }, skip: skip);
}
