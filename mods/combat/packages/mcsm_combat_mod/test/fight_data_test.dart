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

import 'values.dart';

/// The fight against the zombies in the street of Ep202, played by a hand that
/// goes to the nearest one and swings.
void main() {
  final slice = convertedSlice('ep202_male', season: 's2');
  final skip = Directory(slice).existsSync() ? false : 'no slice at $slice';

  // The part of the UI mod runs the Lua of the player's mods.
  setUpAll(() {
    registerUiMod();
    registerCombatMod();
  });

  /// Turns the mod on or off for the sessions that start.
  void mods({required bool on}) {
    final dir = Directory.systemTemp.createTempSync('combat');
    addTearDown(() {
      PlayerMods.root = null;
      dir.deleteSync(recursive: true);
    });
    File('${dir.path}/${PlayerMods.stateFile}').writeAsStringSync(
      jsonEncode({
        'mods': [
          {'id': combatMod, 'on': on},
        ],
      }),
    );
    PlayerMods.root = dir.path;
  }

  final errors = <String>[];
  setUp(errors.clear);

  GameSession street() =>
      GameSession(
          slice,
          timeSeed: fixedTimeSeed,
          log: (m) {
            if (m.contains('ScriptError')) errors.add(m);
          },
        )
        ..setDevice(1920, 1080)
        ..controls.focused = true;

  void boot(GameSession g) {
    g
      ..bootDebugEntry(g.bootEpisodeSet, 'BeaconTownRebuilt', null)
      ..drive = DriveScript([
        DriveStep(
          'GetTotalTime() > 8',
          'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
              "Game_SetSceneDialog('env_beaconTownRebuilt.dlog') "
              "Dialog_Run('env_beaconTownRebuilt.dlog', 'cs_fightZombies', "
              'false)',
        ),
      ]);
  }

  Fight? fightOf(GameSession g) =>
      (g.extensions.stateOf(combatMod) as CombatState?)?.fight;

  /// One frame of the hand. The mouse turns to the nearest enemy, W goes there
  /// and the button swings with the bar.
  void play(GameSession g, {double dt = 1 / 60}) {
    final keys = g.controls.keysDown..clear();
    if (fightOf(g) case final f?) {
      Foe? near;
      for (final o in f.foes) {
        if (o.alive && (near == null || o.away < near.away)) near = o;
      }
      var turn = 0.0;
      if (near != null) {
        final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
        turn = wrapAngle(way - f.follow.yaw) * 0.1 / math.pi;
        if (near.away > 2.4) keys.add(0x57);
        if (near.away < 2.8 && f.attack.sword.ready >= 1) {
          g
            ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
            ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
        }
      }
      g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
    }
    g.tick(dt);
  }

  List<double> places(Fight f) => [
    f.x, f.z, f.follow.x, f.follow.yaw, f.hearts, f.stamina.left, //
    for (final o in f.foes) ...[o.x, o.z, o.health, o.striking],
  ];

  test('the waves come, the story goes on after the last one, and a snapshot '
      'plays on as the fight', () {
    mods(on: true);
    final a = street();
    boot(a);
    while (fightOf(a) == null && a.clock < 30) {
      play(a);
    }
    final from = a.clock, reg = gameSnapRegistry();
    Object? smokeOf(GameSession g) => g
        .propsOf(g.scenes.findAgent('fx_smokePlume')!)
        .get(symbolOfLua('Emitter - Fade Near Start'))
        ?.value;
    Object? smoke;
    var behind = 0.0;
    GameSession? b;
    var taken = 0, left = 0, most = 0, added = 0, last = '';
    while (fightOf(a) != null && a.clock < from + 120) {
      play(a);
      final f = fightOf(a);
      if (f == null) break;
      most = math.max(most, f.foes.where((o) => o.alive).length);
      added = math.max(added, f.foes.where((o) => o.alive && o.added).length);
      last = f.name;
      smoke = smokeOf(a);
      final e = f.values.effects;
      behind = f.follow.away + e.after + e.over;
      // In the first wave, and with those who came beside the story.
      if (taken == 0 && a.clock > from + 3 || taken == 1 && added > 1) {
        taken++;
        b = street()..readSnapshot(reg, a.writeSnapshot(reg));
        left = 180;
      } else if (b != null) {
        // The restored fight goes on as the first one, played by the same hand.
        play(b);
        expect(places(fightOf(b)!), places(f));
        if (--left == 0) b = null;
      }
    }
    expect(taken, 2);
    expect(smoke, closeTo(behind, 0.06), reason: 'gone up to Jesse');
    expect(smokeOf(a), 1, reason: 'as the game has it after the fight');
    expect(last, 'cs_failZombieFight');
    // The first one of the last wave can fall before the others are there.
    expect(most, inInclusiveRange(4, 5));
    expect(added, inInclusiveRange(4, 5));
    // The story's next scene began, and the copies are gone with the fight.
    for (var i = 0; i < 240; i++) {
      play(a);
    }
    bool isCopy(GameAgent g) => g.name.startsWith('freeCombat_');
    for (final s in a.scenes.active) {
      expect(s.agents.where(isCopy), isEmpty);
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('each key does something in the street', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null && g.clock < 30) {
      g.tick(1 / 60);
    }
    final f = fightOf(g)!;

    /// Holds [keys] until [did] is true, or fails after half a second. Then
    /// lets go and waits for the feet and the arms to be still.
    void press(List<int> keys, bool Function() did, String what) {
      g.controls.keysDown.addAll(keys);
      var works = false;
      for (var i = 0; i < 30 && !works; i++) {
        g.tick(1 / 60);
        works = did();
      }
      g.controls.keysDown.clear();
      expect(works, isTrue, reason: what);
      for (var i = 0; i < 40; i++) {
        g.tick(1 / 60);
      }
    }

    // The speed forward and to the right, seen from the camera.
    double ahead() =>
        f.vx * math.sin(f.follow.yaw) + f.vz * math.cos(f.follow.yaw);
    double right() =>
        f.vz * math.sin(f.follow.yaw) - f.vx * math.cos(f.follow.yaw);
    // First, before an enemy stands in the way.
    press([0x57, 0x10], () => ahead() > f.values.steps.walk * 1.1, 'Shift');
    press([0x57], () => ahead() > 1, 'W');
    press([0x53], () => ahead() < -1, 'S');
    press([0x41], () => right() < -1, 'A');
    press([0x44], () => right() > 1, 'D');
    press([0x20], () => f.feet.inAir && f.y > 0.3, 'Space');
    expect(f.feet.inAir, isFalse, reason: 'and lands');
    // The click comes as an event of the game.
    g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
    press([1], () => f.attack.sword.since < 0.1, 'the left button');
    final h = f.hands;
    if (h.hasShield) {
      press([2], () => h.raised >= 1, 'the right button raises the shield');
    }
    if (h.hasBow) {
      press([0x32], () => h.bowOut, '2');
      press([2], () => h.power > 0.3, 'the right button draws the bow');
      bool shows(String icon) => switch (g.scenes.findAgent(icon)) {
        final a? => !a.hidden,
        null => false,
      };
      expect(shows('ui_combat_weaponItem'), isTrue, reason: 'its picture');
      press([0x31], () => !h.bowOut, '1');
      expect(shows('ui_combat_weaponItem'), isFalse);
      expect(shows('ui_combat_weaponIcon'), isTrue);
    }
    final yaw = f.follow.yaw;
    g
      ..controls.hostCursor = (x: 0.6, y: 0.5)
      ..tick(1 / 60);
    expect(f.follow.yaw, isNot(yaw), reason: 'the mouse');
    expect(g.scenes.findAgent('ui_health_heart10')?.hidden, isFalse);
    expect(errors, isEmpty);
  }, skip: skip);

  test('each button of a gamepad does something in the street', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null && g.clock < 30) {
      g.tick(1 / 60);
    }
    final f = fightOf(g)!, h = f.hands;

    /// Holds [pad] until [did] is true, or fails after half a second.
    void press(PadState pad, bool Function() did, String what) {
      g.controls.pad = pad;
      var works = false;
      for (var i = 0; i < 30 && !works; i++) {
        g.tick(1 / 60);
        works = did();
      }
      g.controls.pad = PadState.idle;
      expect(works, isTrue, reason: what);
      for (var i = 0; i < 40; i++) {
        g.tick(1 / 60);
      }
    }

    PadState button(int b) => PadState.of(buttons: 1 << b);
    double speed() => math.sqrt(f.vx * f.vx + f.vz * f.vz);
    press(
      PadState.of(leftStick: (0, 1), buttons: 1 << PadState.buttonL3),
      () => speed() > f.values.steps.walk * 1.1,
      'the left stick pressed',
    );
    press(PadState.of(leftStick: (0, -1)), () => speed() > 1, 'the left stick');
    final yaw = f.follow.yaw;
    press(
      PadState.of(rightStick: (1, 0)),
      () => (f.follow.yaw - yaw).abs() > 0.05,
      'the right stick',
    );
    press(button(PadState.buttonA), () => f.feet.inAir, 'A');
    press(PadState.of(rt: 1), () => f.attack.sword.since < 0.1, 'RT');
    if (h.hasShield) {
      press(PadState.of(lt: 1), () => h.raised >= 1, 'LT raises the shield');
    }
    if (h.hasBow) {
      press(button(PadState.buttonRB), () => h.bowOut, 'RB');
      press(PadState.of(lt: 1), () => h.power > 0.3, 'LT draws the bow');
      press(button(PadState.buttonLB), () => !h.bowOut, 'LB');
    }
    expect(errors, isEmpty);
  }, skip: skip);

  test('a hit stops the swing and the enemy and sounds at once', () {
    mods(on: true);
    final g = street();
    boot(g);
    final heard = <String>[];
    while (fightOf(g) == null || fightOf(g)!.hits == 0 && g.clock < 40) {
      play(g);
      heard.clear();
      g.extensions.stateOf(combatMod)!.takeSounds((e, _) => heard.add(e));
    }
    final f = fightOf(g)!, k = f.values.impact;
    final foe = f.foes.firstWhere((o) => o.held > 0), x = foe.x, z = foe.z;
    expect(f.impact.held, closeTo(k.stop, 1e-9));
    expect(heard.where((e) => e.startsWith(k.folder)).length, greaterThan(2));
    final yaw = f.follow.yaw;
    play(g);
    play(g);
    expect((foe.x, foe.z), (x, z), reason: 'it holds still');
    expect(f.impact.push, greaterThan(0), reason: 'the camera goes to it');
    for (var i = 0; i < 10; i++) {
      play(g);
    }
    expect(f.impact.held, 0);
    expect((foe.x, foe.z), isNot((x, z)), reason: 'and then goes back');
    expect(f.follow.yaw, isNot(yaw));
  }, skip: skip);

  test('three zombies side by side fall in as many swings as one', () {
    mods(on: true);
    final g = street();
    boot(g);
    while (fightOf(g) == null || fightOf(g)!.foes.length < 3) {
      play(g);
    }
    final f = fightOf(g)!;
    while (f.foes.where((o) => o.alive).length < 3) {
      play(g);
    }
    final row = [
      for (final o in f.foes)
        if (o.alive) o,
    ];
    final order = <Foe>[];
    // The hand stands still from now on, and the whole harm needs the whole
    // cooldown.
    g.controls.keysDown.clear();
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 60);
    }
    var swings = 0;
    for (; row.any((o) => o.alive) && swings < 5; swings++) {
      final a = f.follow.yaw;
      for (final (i, o) in row.indexed) {
        final to = a + (i - 1) * 0.6;
        if (!o.alive) continue;
        o.feet.place(f.x + math.sin(to) * 1.6, f.y, f.z + math.cos(to) * 1.6);
        o.write();
      }
      g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
      final had = {for (final o in row) o: o.health};
      for (var i = 0; i < 60; i++) {
        g.tick(1 / 60);
        for (final o in row) {
          if (swings == 0 && o.health < had[o]! && !order.contains(o)) {
            order.add(o);
          }
        }
      }
    }
    expect(swings, 3);
    // The blade reaches them one after another.
    expect(order, anyOf([row, row.reversed.toList()]));
  }, skip: skip);

  test('the episode has each sound of the fight', () {
    final has = {
      for (final b in SliceAudio.load(slice).banks) ...b.jsonByPath.keys,
    };
    final v = FightValues.read(
      rulesOf('ep202.yml'),
      fightsFile('ep202.yml'),
      [],
    ).single;
    final k = v.impact;
    final picks = [
      ...v.shield.sounds,
      ...k.swish,
      ...v.sword.sweep.sound,
      ...k.hit,
      ...k.critical,
      ...k.last, //
      for (final b in k.blade.values) ...b,
      for (final f in v.foes.values) ...f.struck,
    ];
    expect(picks, hasLength(greaterThan(8)));
    for (final event in [
      for (final p in picks)
        for (final e in p.any) e.startsWith('event:') ? e : k.folder + e,
      v.bow.draws, v.bow.shoots, //
      v.arrows.hits, v.arrows.lands, v.jump.sound, v.jump.land,
    ]) {
      expect(has, contains(event));
    }
  }, skip: skip);

  test('without the mod the session has no part of it', () {
    mods(on: false);
    final g = street();
    boot(g);
    while (g.clock < 13) {
      g.tick(1 / 30);
    }
    expect(g.extensions.stateOf(combatMod), isNull);
    expect(g.lua.sm.doString('return tostring(FreeCombat)').first, 'nil');
    expect(errors, isEmpty);
  }, skip: skip);
}
