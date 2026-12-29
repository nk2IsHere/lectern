@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart'
    show luaRestoreCounters, luaSnapCounters;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show registerUiMod;
import 'package:prismarine_snap/prismarine_snap.dart' show SnapError;
import 'package:test/test.dart';

import '../tool/snap_diff.dart';

/// The mod Original Game Fixes (mods/fixes) on the converted game.
void main() {
  registerUiMod();
  const slices = [
    'ep101_male', 'ep101_female', 'ep102_male', 'ep102_female', //
    'ep105_male', 'ep105_female', 'ep106_male', 'ep106_female',
    'ep107_male', 'ep107_female', 'ep108_male', 'ep108_female',
    'ep201_male', 'ep201_female', 'ep202_male', 'ep202_female',
    'ep203_male', 'ep203_female', 'ep205_male', 'ep205_female',
  ];
  String slice(String name) =>
      convertedSlice(name, season: name.startsWith('ep1') ? 's1' : 's2');
  Object skip(Iterable<String> names) =>
      names.every((n) => SliceOverlays.playable(slice(n))) ? false : 'no slice';

  late Directory player;
  setUp(() {
    player = Directory.systemTemp.createTempSync('fixes_mod');
  });
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    player.deleteSync(recursive: true);
  });

  final changes = readModChores(
    File('${mcsmRepo()}/mods/fixes/chores.yml').readAsStringSync(),
    mod: 'fixes',
  );

  /// Every key of [chore] and of the chores that it embeds, in words.
  List<String> keys(ChoreData chore) => [
    for (final r in chore.resources) ...[
      for (final c in [...r.controls.values, ?r.targetedBlocking])
        for (final k in c.values.keys)
          '${c.name} ${k.time} ${k.tangent} ${switch (k.value) {
            final Trs t => '${t.translation} ${t.rotation}',
            final v => v,
          }}',
      if (r.embeddedChore case final e?) ...keys(e),
    ],
  ];

  /// The keys of the chore or the clip [file] in [index], or null when the
  /// slice lacks it. The changed clips are those of props and of the shulkers.
  List<String>? keysOf(SliceIndex index, String file) {
    if (file.endsWith('.chore')) {
      return switch (index.chore(file)) {
        final c? => keys(c),
        null => null,
      };
    }
    return switch (index.propClip(file) ??
        index.clip('skM0_shulkerSnow', file)) {
      final Clip c => [
        for (final t in [...c.properties.values, ...c.movers])
          for (final k in t.values.keys) '${t.crc} ${k.time} ${k.value}',
      ],
      null => null,
    };
  }

  test('without the mods of the player the game plays its own data', () {
    for (final name in slices) {
      final index = SliceIndex(slice(name));
      expect(index.fixes, isFalse);
      for (final file in {for (final c in changes) c.file}) {
        final f = sliceGameFile(slice(name), 'json/chore/$file.json');
        if (f == null) continue;
        expect(
          keysOf(index, file),
          keys(ChoreData.load(f)),
          reason: '$file of $name',
        );
      }
    }
  }, skip: skip(slices));

  test('each record fits its chore and changes it', () {
    final files = {for (final c in changes) c.file};
    final own = [
      for (final name in slices)
        if (SliceIndex(slice(name)) case final index)
          {for (final f in files) f: keysOf(index, f)},
    ];
    PlayerMods.root = player.path;
    final used = <ChoreChange>{};
    for (final (i, name) in slices.indexed) {
      final log = <String>[];
      final index = SliceIndex(slice(name))..onLeftOut = log.add;
      final names = SliceOverlays.of(slice(name)).stackNames;
      for (final file in files) {
        final before = own[i][file];
        if (before == null) continue;
        final mine = [
          for (final c in changes)
            if (c.file == file && (c.only == null || names.contains(c.only))) c,
        ];
        used.addAll(mine);
        final now = keysOf(index, file);
        if (mine.isEmpty) continue;
        expect(now, isNot(before), reason: '$file of $name');
      }
      expect(log, isEmpty, reason: name);
    }
    expect(used, hasLength(changes.length));
    for (final c in changes) {
      expect(c.reason, isNotEmpty, reason: c.file);
    }
  }, skip: skip(slices));

  test('the switch gives the game its own data again', () {
    PlayerMods.root = player.path;
    const file = 'env_theNetherTrainTile_cs_trackSwitch_1.chore';
    List<double> turn() =>
        (SliceIndex(slice('ep101_male'))
                    .chore(file)!
                    .resources
                    .firstWhere(
                      (r) => '${r.name}'.endsWith('_lowersCarts.chore'),
                    )
                    .targetedBlocking!
                    .values
                    .valueAt(0)!
                as Trs)
            .rotation;
    expect(turn(), [0, -0.7071068, 0, 0.7071068]);
    PlayerMods.setOn('fixes', false);
    expect(turn(), [0, 0, 0, 0]);
  }, skip: skip(['ep101_male']));

  test('snapshots and recordings of a session know the mod', () {
    PlayerMods.root = player.path;
    const chore = 'env_seaTempleInterior_center_use_runes_1.chore';
    // One function for all sessions, as they keep it.
    void quiet(String _) {}
    GameSession session() => GameSession(
      slice('ep201_male'),
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
      log: quiet,
    )..controls.focused = true;
    List<double> nurm(GameSession g) => [
      ...g.runtime.world.worldOf('Nurm').storage.skip(12).take(3),
    ];
    final g = session();
    g.bootDebugEntry(
      g.bootEpisodeSet,
      'SeaTempleInteriorCenter.lua',
      "LogicSet('bEnteredSeaTempleInteriorCenter', true)",
    );
    while (g.runtime.time < 3) {
      g.tick();
    }
    g.lua.sm.doString('''
      ChorePlay("adv_seaTempleInteriorCenter_lowestLevelEveryonePosition03.chore", -1000)
      ControllerSetTime(ChorePlay("$chore", 9900), 29.3)
    ''');
    final reg = gameSnapRegistry();
    double time() => g.runtime.engine.playing
        .firstWhere((c) => c.data.name == chore)
        .controller
        .time;
    Uint8List? taken;
    final after = <List<double>>[];
    do {
      g.tick();
      if (taken != null) after.add(nurm(g));
      if (time() > 29.6) taken ??= g.writeSnapshot(reg);
    } while (time() < 29.8);
    // The shipped data puts him at (9, 10, -161) in this time.
    for (final [x, y, z] in after) {
      expect(
        [x, y, z],
        [closeTo(-3.24, 0.02), closeTo(17.99, 0.01), closeTo(-323, 0.3)],
      );
    }
    // The mods that are on by default, all at once as a player has them.
    expect([
      for (final m in (g.extensions.routeHeader['mods']! as List).cast<Map>())
        m['id'],
    ], unorderedEquals(['dialog_log', 'fixes', 'flowchart']));
    // Nothing of the live session is missing in the snapshot.
    final lua = luaSnapCounters(), serial = GameAgent.nextSerial;
    final copy = session()..readSnapshot(reg, g.writeSnapshot(reg));
    luaRestoreCounters(lua);
    GameAgent.nextSerial = serial;
    g.runtime.engine.releaseClocks();
    expect(deepDiff(g, copy, rules: snapDiffRules), isEmpty);
    final r = session()..readSnapshot(reg, taken!);
    for (final place in after) {
      r.tick();
      expect(nurm(r), place);
    }
    PlayerMods.setOn('fixes', false);
    expect(
      () => session().readSnapshot(reg, taken!),
      throwsA(isA<SnapError>()),
    );
  }, skip: skip(['ep201_male']));

  test('a voice line without a mouth of the game gets one', () {
    const line = 'env_ellieCourtyard_cs_calvin_19.chore';
    Set<Object?> shapes() {
      final g = GameSession(
        slice('ep102_male'),
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
        log: (_) {},
      )..controls.focused = true;
      g.bootDebugEntry(g.bootEpisodeSet, 'EllieCourtyard', null);
      while (g.runtime.time < 2) {
        g.tick();
      }
      for (final i in [...g.runtime.engine.playing]) {
        i.controller.kill();
      }
      g.lua.sm.doString('ControllerSetTime(ChorePlay("$line", 9900), 3.9)');
      final out = <Object?>{};
      for (var i = 0; i < 60; i++) {
        g.tick();
        out.add(
          g.runtime
              .agentSet('Olivia')
              .get(symbolOfLua('Speaker - Mouth Shape'))
              ?.value,
        );
      }
      return out;
    }

    PlayerMods.root = null;
    final had = shapes();
    PlayerMods.root = player.path;
    SliceOverlays.forgetAll();
    // "Guess we'll need to get another repeater."
    expect(shapes(), containsAll(['EE', 'LL', 'AA', 'MM', 'Default']));
    expect(had, isNot(contains('MM')));
  }, skip: skip(['ep102_male']));

  test('a replay and a snapshot take the quick cuts of their run', () {
    PlayerMods.root = player.path;
    void quiet(String _) {}
    GameSession session() => GameSession(
      slice('ep107_male'),
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
      log: quiet,
    );
    InputReplay route(Object? mods) => InputReplay.lines([
      jsonEncode({'mcsmRoute': 1, 'seed': 1, 'mods': ?mods}),
    ]);
    Object with_(Map<String, Object?> options) => [
      {'id': 'fixes', 'options': options},
    ];
    // The option is on from the start, and a recording's header has it.
    final fresh = session();
    expect(fresh.slice.quickCuts, isTrue);
    final header = (fresh.extensions.routeHeader['mods']! as List).cast<Map>();
    expect(route(header).quickCuts, isTrue);
    for (final (mods, quick) in [
      (null, false),
      (with_({}), false),
      (with_({'quick_cuts': false}), false),
      (with_({'quick_cuts': true}), true),
    ]) {
      final g = session();
      route(mods).bootWindow(g);
      expect(g.slice.quickCuts, quick, reason: '$mods');
      expect(g.render.lateSwitch != null, quick);
      const shot = 'env_labMesaUnderground_cs_portalNetwork_15.chore';
      expect(g.slice.chore(shot), isNotNull);
    }
    final reg = gameSnapRegistry();
    final off = session()..quickCuts = false;
    off.bootDebugEntry(off.bootEpisodeSet, 'LabMesaUnderground', null);
    off.tick();
    final r = session()..readSnapshot(reg, off.writeSnapshot(reg));
    expect(r.slice.quickCuts, isFalse);
    // Without the mod a recording with the option gives none.
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    final plain = session();
    route(with_({'quick_cuts': true})).bootWindow(plain);
    expect(plain.slice.quickCuts, isFalse);
  }, skip: skip(['ep107_male']));

  test('a quick cut waits for a switch of the chore with the camera', () {
    PlayerMods.root = player.path;
    final g = GameSession(
      slice('ep108_male'),
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'arenaSpleef', null);
    while (g.runtime.time < 2) {
      g.tick();
    }
    for (final i in [...g.runtime.engine.playing]) {
      i.controller.kill();
    }
    const shot = 'env_arenaSpleef_amb_littleLessGreen_1.chore';
    double waits(double at) {
      g.lua.sm.doString('''
        if shot then ControllerKill(shot) end
        shot = ChorePlay("$shot", 9900)
        ControllerPause(shot)
        ControllerSetTime(shot, $at)
      ''');
      g.tick();
      return g.render.lateSwitch!(4 / 60);
    }

    // Red03 runs, and the next cycle of his clip starts 34 ms after the cut.
    expect(waits(5.499), closeTo(0.0338, 0.001));
    // Inner chores wait here for their time, such as a puff of smoke.
    expect(waits(4.0675), 0);
  }, skip: skip(['ep108_male']));

  test('a frame with a cut runs up to the cut first', () {
    PlayerMods.root = player.path;
    final g =
        GameSession(
            slice('ep102_male'),
            timeSeed: fixedTimeSeed,
            dt: 1 / 60,
            log: (_) {},
          )
          ..controls.focused = true
          ..quickCuts = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'NetherTransition', null);
    while (g.runtime.time < 1) {
      g.tick();
    }
    for (final i in [...g.runtime.engine.playing]) {
      i.controller.kill();
    }
    // The camera jumps at 0.8014, 1.3968 and 2.2876 s. Jesse turns away from it
    // 21 ms after the second one, and the game looks for the focus before that.
    g.lua.sm.doString('''
      local shot = ChorePlay("env_theNetherTransition_bg_weaponSelect_2.chore", 9900)
      ControllerSetTime(shot, 0.7)
    ''');
    final shot = g.runtime.engine.playing.firstWhere(
      (c) => c.data.name == 'env_theNetherTransition_bg_weaponSelect_2.chore',
    );
    final cuts = QuickCuts(g)..budget = double.infinity;
    final onIt = <double>[];
    while (shot.controller.time < 2.4) {
      final start = g.clock;
      g.tick(cuts.frame(1 / 60));
      onIt.addAll([
        for (final cut in shot.data.cuts)
          if (shot.controller.time - cut case final after
              when after >= 0 && after < 1 / 60)
            after,
      ]);
      cuts.follow(() {});
      expect(g.clock - start, closeTo(1 / 60, 0.0035));
    }
    expect(onIt, hasLength(3));
    expect(onIt, everyElement(inExclusiveRange(soonAfterCut, afterCut)));
    expect(g.averageFrameTime, closeTo(1 / 60, 1e-4));
  }, skip: skip(['ep102_male']));

  test('a quick cut waits for a switch of an inner chore that hardly runs', () {
    PlayerMods.root = player.path;
    final g =
        GameSession(
            slice('ep106_male'),
            timeSeed: fixedTimeSeed,
            dt: 1 / 30,
            log: (_) {},
          )
          ..controls.focused = true
          ..quickCuts = true;
    g.bootDebugScene(g.bootEpisodeSet, 'CreepyMansionInterior');
    while (g.runtime.time < 1) {
      g.tick();
    }
    for (final i in [...g.runtime.engine.playing]) {
      i.controller.kill();
    }
    // The insert at 17.84 s lets the dinner's own chore run at a hundredth of
    // its pace, and its guests go to their places 0.1 ms later by its clock.
    g.lua.sm.doString('''
      local shot = ChorePlay(
        "env_creepyMansionInterior_dinner_cs_Enter_43.chore", 9900)
      ControllerPause(shot)
      ControllerSetTime(shot, 17.841)
    ''');
    g.tick();
    expect(g.render.lateSwitch!(0.05), inInclusiveRange(0.002, 0.05));
  }, skip: skip(['ep106_male']));

  test('a quick cut waits for a chore that begins with it', () {
    PlayerMods.root = player.path;
    final g =
        GameSession(
            slice('ep203_male'),
            timeSeed: fixedTimeSeed,
            dt: 1 / 120,
            log: (_) {},
          )
          ..controls.focused = true
          ..quickCuts = true;
    g.bootDebugScene(
      g.bootEpisodeSet,
      'PrisonZombieMine',
      logic: {'Debug ID': 1.0},
    );
    while (g.runtime.time < 1) {
      g.tick();
    }
    final run = g.runtime.engine.playing.firstWhere(
      (c) => c.data.name == 'env_prisonZombieMine_cs_run_7.chore',
    );
    run.controller.time = 18.8;
    final cuts = QuickCuts(g)..budget = double.infinity;
    void frame() {
      g.tick(cuts.frame(1 / 120));
      cuts.follow(() {});
    }

    // The cut at 19.05 s gives the inmates' group a chore, which puts one of
    // them in his place 6 ms after its start.
    while (run.controller.time < 19.045) {
      frame();
    }
    List<double> place() => [
      ...g.runtime.world.worldOf('Inmate4').storage.skip(12).take(3),
    ];
    double way(List<double> a, List<double> b) =>
        (a[0] - b[0]).abs() + (a[2] - b[2]).abs();
    final before = place();
    do {
      frame();
      // Also a chore that begins later never holds longer than asked.
      expect(g.render.lateSwitch!(1e-3), lessThan(1.1e-3));
    } while (!g.render.drawn || run.controller.time < 19.0505);
    final shown = place();
    for (var i = 0; i < 12; i++) {
      frame();
    }
    expect(way(before, place()), greaterThan(2));
    expect(way(shown, place()), lessThan(0.05));
  }, skip: skip(['ep203_male']));

  test('a shot that ends within the hold of the game never shows', () {
    PlayerMods.root = player.path;
    final g =
        GameSession(
            slice('ep203_male'),
            timeSeed: fixedTimeSeed,
            dt: 1 / 60,
            log: (_) {},
          )
          ..controls.focused = true
          ..quickCuts = true;
    g.bootDebugScene(
      g.bootEpisodeSet,
      'PrisonZombieMine',
      logic: {'Debug ID': 1.0},
    );
    while (g.runtime.time < 1) {
      g.tick();
    }
    for (final i in [...g.runtime.engine.playing]) {
      i.controller.kill();
    }
    // The cuts at 1.8 and 1.812 s leave 12 ms for the shot between them.
    g.lua.sm.doString('''
      local shot = ChorePlay("env_previouslyOn_cs_stellaChoice_1.chore", 9900)
      ControllerSetTime(shot, 1.3)
    ''');
    final shot = g.runtime.engine.playing.firstWhere(
      (c) => c.data.name == 'env_previouslyOn_cs_stellaChoice_1.chore',
    );
    for (final rate in [47, 60, 72, 120]) {
      shot.controller.time = 1.3;
      final cuts = QuickCuts(g)..budget = double.infinity;
      final shown = <double>[];
      while (shot.controller.time < 2) {
        g.tick(cuts.frame(1 / rate));
        cuts.follow(() {});
        if (g.render.drawn) shown.add(shot.controller.time);
      }
      final before = shown.lastWhere((t) => t < 1.8);
      final after = shown.firstWhere((t) => t > before);
      expect(after, greaterThan(1.812 + afterCut), reason: '$rate');
      expect(after - before, lessThan(0.013 + 3 / rate), reason: '$rate');
    }
    // The clock of an inner chore leaps to the next shot at 4.9893 s.
    shot.controller.kill();
    g.lua.sm.doString('''
      local shot = ChorePlay("env_previouslyOn_cs_adminChampion_3.chore", 9900)
      ControllerPause(shot)
      ControllerSetTime(shot, 4.98)
    ''');
    g.tick();
    expect(g.toNextCut(1 / 60), closeTo(0.0092, 1e-4));
  }, skip: skip(['ep203_male']));

  test('the borrowed textures have the size of the ones that they replace', () {
    final lists = readModBorrows(
      File('${mcsmRepo()}/mods/fixes/s1/borrow.yml').readAsStringSync(),
    );
    final names = {for (final b in lists) ...b.textures};
    int size(String ep, String name) {
      final f = sliceGameFile(slice(ep), 'textures/$name.ktx2')!;
      final head = ByteData.sublistView(f.range(0, 28));
      return head.getUint32(20, Endian.little) << 16 |
          head.getUint32(24, Endian.little);
    }

    const episodes = ['ep101_male', 'ep102_female', 'ep103_male', 'ep105_male'];
    for (final ep in episodes) {
      expect(replacedTextures(slice(ep)), isEmpty);
      final own = {
        for (final n in names)
          if (sliceGameFile(slice(ep), 'textures/$n.ktx2') != null)
            n: size(ep, n),
      };
      PlayerMods.root = player.path;
      final now = replacedTextures(slice(ep));
      expect(now, isNotEmpty);
      for (final MapEntry(key: name, value: form) in now.entries) {
        expect(
          form.width << 16 | form.height,
          own[name.toLowerCase()],
          reason: '$name of $ep',
        );
      }
      PlayerMods.root = null;
    }
  }, skip: skip(slices));

  test('the shot that the shipped game cannot load plays once it is there', () {
    const shot = 'env_labMesaUnderground_cs_portalNetwork_16.chore';
    final node = ExchangeNode(
      NodeHeader(
        id: 1,
        name: FlowSym.zero,
        next: FlowLink(nullDlgObjId, 1),
        props: FlowObjectProps.none,
      ),
      priority: 9900,
      chore: FlowHandle(symbolOfLua(shot), shot),
      entries: const [],
    );
    String? plays() {
      SliceOverlays.forgetAll();
      final g = GameSession(
        slice('ep107_male'),
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
        log: (_) {},
      );
      expect(g.slice.exeCannotLoad(shot), isTrue);
      final c = SessionFlowHost(g).playExchange(node, 9900);
      return c == null ? null : g.runtime.engine.playing.last.data.name;
    }

    expect(plays(), isNull);
    PlayerMods.root = player.path;
    expect(plays(), isNull);
    // The shot before it stands in for the one of the player's own game.
    final other = sliceGameFile(
      slice('ep107_male'),
      'json/chore/${shot.replaceFirst('16', '15')}.json',
    )!;
    final m = PlayerMods.all().firstWhere((m) => m.id == PlayerMods.fixesMod);
    File('${m.restored}/ep107_male/json/chore/$shot.json')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(other.bytes());
    File('${m.restored}/${ModRestores.record}').writeAsStringSync(
      jsonEncode({
        'files': {
          'ep107_male': ['json/chore/$shot.json'],
        },
      }),
    );
    expect(plays(), shot.replaceFirst('16', '15'));
    PlayerMods.setOn('fixes', false);
    expect(plays(), isNull);
  }, skip: skip(['ep107_male']));

  test('the ground under Jesse stays open in Rival Town', () {
    for (final on in [false, true]) {
      PlayerMods.root = on ? player.path : null;
      final log = <String>[];
      final g = GameSession(
        slice('ep201_male'),
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
        log: log.add,
      )..bootDebugEntry('Minecraft201', 'RivalTown.lua', null);
      while (g.runtime.time < 2) {
        g.tick();
      }
      // He stands there after a look at the town. Lluna walks by.
      g.lua.sm.doString('RivalTown_MonitorWalkboxes(true)');
      for (var i = 0; i < 20; i++) {
        // Nothing of the scene moves the two.
        for (final c in [...g.runtime.engine.playing]) {
          c.controller.kill();
        }
        g.lua.sm.doString('''
          AgentSetWorldPos("Lluna", Vector(0.7, 2, 109.9))
          if $i < 3 then
            AgentSetWorldPos("Jesse", Vector(0.653, 2, 109.904))
          end
        ''');
        g.tick();
      }
      final at = g.runtime.world.worldOf('Jesse').storage;
      expect(log.where((l) => l.contains('ScriptError')), isEmpty);
      final stays = closeTo(0.653, 0.01);
      expect(at[12], on ? stays : isNot(stays));
      // Where the talk with Petra and Lluna leaves him is no ground.
      g.lua.sm.doString('''
        RivalTown_MonitorWalkboxes(false)
        Game_PushMode(eModeNavigate)
        AgentSetWorldPos("Jesse", Vector(5.976, 2, 107.157))
      ''');
      for (var i = 0; i < 3; i++) {
        for (final c in [...g.runtime.engine.playing]) {
          c.controller.kill();
        }
        g.tick();
      }
      final then = g.runtime.world.worldOf('Jesse').storage;
      expect(then[12], closeTo(on ? 5.068 : 5.976, 0.01));
      expect(log.where((l) => l.contains('ScriptError')), isEmpty);
    }
  }, skip: skip(['ep201_male']));

  test('a free run with a fight goes on as without the mod', () {
    // The spiders of Ep201's tunnels chase Jesse, whom the game's Lua moves.
    List<List<double>> run({required bool on}) {
      PlayerMods.root = on ? player.path : null;
      final g =
          GameSession(
              slice('ep201_male'),
              timeSeed: fixedTimeSeed,
              dt: 1 / 30,
              log: (_) {},
            )
            ..bootDebugEntry(
              'Minecraft201',
              'CaveWondersTunnels.lua',
              "LogicSet('1 - Debug Spider Fight', true)",
            )
            ..controls.focused = true;
      final out = <List<double>>[];
      for (var second = 1; second <= 40; second++) {
        while (g.runtime.time < second) {
          g.tick();
        }
        out.add([...g.runtime.world.worldOf('Jesse').storage.skip(12).take(3)]);
      }
      return out;
    }

    final off = run(on: false);
    expect(
      (off.last[0] - off.first[0]).abs() + (off.last[2] - off.first[2]).abs(),
      greaterThan(10),
    );
    expect(run(on: true), off);
  }, skip: skip(['ep201_male']));
}
