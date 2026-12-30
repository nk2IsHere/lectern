@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:lectern_mod/lectern_mod.dart' show ModFolders;
import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_programs/host.dart';
import 'package:test/test.dart';

import 'programs/walker.dart' show Walker;

/// The part `Game` of a mod in a session: made in this isolate and as a
/// program of its own in the JIT.
void main() {
  final slice = convertedSlice('ep105_male', season: 's1');
  final Object skip = Directory(slice).existsSync() ? false : 'no slice $slice';
  final log = <String>[];

  tearDown(() {
    GameExtensions.clear();
    log.clear();
  });

  GameSession session(JoinGame join) {
    GameExtensions.clear();
    GameExtensions.register(
      GameProgram(
        'walker',
        version: 1,
        join: join,
        folders: const ModFolders(own: 'the folder', data: '', cache: ''),
      ),
    );
    return GameSession(slice, timeSeed: fixedTimeSeed, log: log.add)
      ..setDevice(1920, 1080)
      ..controls.focused = true
      ..controls.hostCursor = (x: 0.5, y: 0.5);
  }

  /// Goes to the scene before the fortress.
  GameSession booted(JoinGame join) {
    final g = session(join);
    g.bootDebugEntry(g.bootEpisodeSet, 'JungleFortressNight', null);
    while (g.clock < 3) {
      g.tick(1 / 60);
    }
    // The scene would move Jesse itself.
    g.lua.sm.doString(
      'local id = Dialog_GetCurrentID() if id then DlgStop(id) end',
    );
    for (var i = 0; i < 30; i++) {
      g.tick(1 / 60);
    }
    return g;
  }

  List<String> lua(GameSession g, String text) => g.lua.sm.doString(text);

  GameProgramState walker(GameSession g) =>
      g.extensions.stateOf('walker')! as GameProgramState;

  /// The places and the poses of all agents.
  List<Object?> frameOf(GameSession g) {
    final at = Float64List(7);
    return [
      for (final s in g.scenes.active)
        for (final a in s.agents)
          if (a.alive) ...[a.name, a.hidden, ...(a..worldInto(at, 0), at).$2],
      for (final MapEntry(:key, :value) in g.runtime.states.entries) ...[
        key,
        for (final j in value.pose.values) '$j',
        '${value.transientProperties}',
      ],
    ];
  }

  const begin = '''
turned = 0
Walker.OnTurn(function(agent, frames, word, yes, none)
  assert(AgentGetName(agent) == "Jesse" and word == "turn" and yes == true)
  assert(none == nil)
  local now, who = Walker.Frames()
  assert(now == frames and who == agent)
  turned = turned + Walker.Doubles(1)
end)
return Walker.Begin("Jesse")''';

  void cases(JoinGame Function() join) {
    late GameSession g;
    setUp(() => g = booted(join()));
    tearDown(() => g.dispose());

    test('a mod moves an agent, and a script calls it inside its frame', () {
      expect(lua(g, begin), ['true']);
      expect(lua(g, 'return Walker.Begin("Jesse")'), ['false']);
      final jesse = g.scenes.findAgent('Jesse')!, from = jesse.world.$1;
      for (var i = 0; i < 90; i++) {
        g.tick(1 / 60);
      }
      final to = jesse.world.$1;
      expect((to.x - from.x).abs() + (to.z - from.z).abs(), greaterThan(0.5));
      expect(lua(g, 'return turned'), ['6']);
      final layers = g.runtime.engine.clipLayers.where(
        (l) => l.agent == 'Jesse' && l.controller.priority == -560,
      );
      expect(layers.single.controller.ownContribution, 0.75);
      final sounds = <(String, double)>[];
      for (var i = 0; i < 10; i++) {
        g.tick(1 / 60);
        g.extensions.takeSounds((e, v) => sounds.add((e, v)));
      }
      expect(sounds, [('event:/walker/step', 0.75)]);
      g.extensions.afterTick(g);
      expect(g.extensions.takeFrame(), {
        'walker': [1, 100],
      });
      expect(lua(g, 'Walker.End()'), isEmpty);
      for (var i = 0; i < 30; i++) {
        g.tick(1 / 60);
      }
      expect(
        g.runtime.engine.clipLayers.where((l) => l.controller.manualTime),
        isEmpty,
      );
      expect(log.where((l) => l.contains('Error')), isEmpty);
      expect(log, contains('mod walker: the walker begins'));
    });

    test('its functions reach the parts of the game', () {
      String one(String text) => lua(g, 'return $text').join(' ');
      expect(one('Walker.Doubles(1, 2.5)'), '2 5');
      expect(one('Walker.Echo("a text")'), 'a text');
      expect(one('Walker.Echo({1, "b", true})[2]'), 'b');
      expect(one('AgentGetName(Walker.Echo(AgentFind("Jesse")))'), 'Jesse');
      final jesse = g.scenes.findAgent('Jesse')!, at = jesse.world.$1;
      expect(lua(g, 'return Walker.Facts("Jesse")').take(6).toList(), [
        'Jesse',
        ...lua(g, 'return ${at.x}, ${at.y}, ${at.z}'),
        'true',
        'false',
      ]);
      final [bones, _, spine, _, _, head, _] = [
        for (final v in lua(g, 'return Walker.Bones("Jesse")')) double.parse(v),
      ];
      expect(bones, 2);
      expect(head, greaterThan(spine));
      expect(
        double.parse(lua(g, 'return Walker.Skeleton("Jesse")').first),
        greaterThan(20),
      );
      final [length, count, _] = lua(
        g,
        'return Walker.Path("Jesse", "skM1_minecraftGM_walk")',
      );
      expect(double.parse(length), greaterThan(0));
      expect(count, '49');
      const walk = 'skM1_minecraftGM_walk';
      final sk = g.slice.skeleton(jesse.data.skeleton!)!.joints;
      final clip = g.runtime.engine.clipFor('Jesse', '$walk.anm')!;
      final [at0, joints, w0] = lua(
        g,
        'local h, n, q = Walker.Pose("Jesse", "$walk") return h, n, q[4]',
      );
      final name = sk[int.parse(at0)].name;
      expect(
        [name, int.parse(joints)],
        [anyOf('head', symbolOf('head')), sk.length],
      );
      expect(double.parse(w0), closeTo(clip.sample(name, 0)!.rotation.w, 1e-6));
      final beside = lua(g, 'local n, l = Walker.Beside("Jesse") return n, #l');
      expect(int.parse(beside[0]), jesse.scene.agents.length);
      expect(int.parse(beside[1]), greaterThan(3));
      expect(lua(g, 'return Walker.Values("Jesse")'), ['0.5', 'a name', '7']);
      expect(one('AgentGetProperty("Jesse", "Health - Current")'), '7');
      lua(g, 'Walker.Sound() Walker.Hide("Petra")');
      expect(g.extensions.loudness, 0.25);
      expect(g.scenes.findAgent('Petra')!.hidden, isTrue);
      expect(one('Walker.Seed()'), isNotEmpty);
      expect(one('Walker.Mesh("nobody")'), 'nil');
      final [own, last, scene] = lua(
        g,
        'local own, all, scene = Walker.About("Jesse") '
        'return own, all[1], scene',
      );
      expect([own, last], ['the folder', startsWith('ep105')]);
      expect(scene.toLowerCase(), 'adv_junglefortressnight.scene');
      expect(one('Walker.Line(0)'), 'nil');
      lua(g, 'Walker.Camera(true)');
      expect(g.render.ownCamera, isTrue);
      lua(g, 'Walker.Camera(false)');
      expect(g.render.ownCamera, isFalse);
      expect(log.where((l) => l.contains('Error')), isEmpty);
    });

    test('the space of the scene is the one of the session', () {
      final [found, hit, floor, places] = lua(
        g,
        'return Walker.Space("Jesse")',
      );
      expect(found, 'true');
      expect(double.parse(hit), closeTo(double.parse(floor), 0.3));
      expect(int.parse(places), greaterThan(100));
    });

    test('a script blocks walk boxes in the middle of a call', () {
      final jesse = g.scenes.findAgent('Jesse')!, at = jesse.world.$1;
      final boxes = g.walkBoxesOf(jesse)!, out = Float64List(3);
      final had = boxes.nearestFlat(at.x, at.y, at.z, out);
      // All triangles but the last one.
      final [before, after, x, y, z] = [
        for (final v in lua(
          g,
          'return Walker.Blocks("Jesse", function() '
          'for i = 0, ${boxes.triCount - 2} do '
          'WalkBoxesDisableTri("${boxes.name}", i) end end)',
        ))
          double.parse(v),
      ];
      expect(before, closeTo(had, 1e-6));
      expect(after, greaterThan(before + 0.1));
      expect(after, closeTo(boxes.nearestFlat(at.x, at.y, at.z, out), 1e-6));
      expect([x, y, z], [for (final v in out) closeTo(v, 1e-6)]);
      expect(log.where((l) => l.contains('Error')), isEmpty);
    });

    test('a chore plays on the upper body, and its row goes with it', () {
      final [chore, length] = lua(
        g,
        'local c, l = Walker.Play("skM1_action_zombieHitReactNoMover.chore", '
        '"Jesse") Walker.OnUpper("Jesse") return ControllerIsPlaying(c), l',
      );
      expect(chore, 'true');
      final inst = g.runtime.engine.playing.singleWhere((i) => i.part != null);
      expect(inst.part!.agent, 'Jesse');
      expect(inst.controller.ownSoundVolume, 0);
      final rows = walker(g).rows;
      expect(rows.playing.nonNulls, hasLength(1));
      for (var i = 0; i < double.parse(length) * 60 + 30; i++) {
        g.tick(1 / 60);
      }
      expect(rows.playing.nonNulls, isEmpty);
    });

    test('a snapshot goes on as the session does', () {
      final reg = gameSnapRegistry();
      lua(g, begin);
      for (var i = 0; i < 40; i++) {
        g.tick(1 / 60);
      }
      final bytes = g.writeSnapshot(reg);
      final b = session(join())..readSnapshot(reg, bytes);
      addTearDown(b.dispose);
      for (var i = 0; i < 100; i++) {
        final keys = i > 50 ? const [0x57] : const <int>[];
        for (final s in [g, b]) {
          s.controls.keysDown
            ..clear()
            ..addAll(keys);
          s.tick(1 / 60);
        }
        expect(frameOf(b), frameOf(g), reason: 'frame $i');
      }
      expect(lua(b, 'return turned'), lua(g, 'return turned'));
      expect(lua(b, 'return turned'), ['8']);
    });

    test('a mod that throws in each frame does not flood the log', () {
      lua(g, 'Walker.ThrowInFrames()');
      final from = log.length, clock = Stopwatch()..start();
      for (var i = 0; i < 300; i++) {
        g.tick(1 / 60);
        g.extensions.afterTick(g);
      }
      // The end of its frame goes well, thus the mod goes on.
      expect(walker(g).isEnded, isFalse);
      final most = 22 * (clock.elapsedMilliseconds ~/ 1000 + 2);
      expect(log.length - from, inInclusiveRange(20, most));
      expect(log.join('\n'), contains('too many texts'));
    });

    test('a mod that throws in a row ends and gives back what it holds', () {
      final hid = g.controls.cursorHidden;
      lua(g, begin);
      g.tick(1 / 60);
      expect(lua(g, 'return Walker.Throw()'), isEmpty);
      expect(walker(g).isEnded, isFalse);
      for (var i = 0; i < 2; i++) {
        lua(g, 'Walker.Throw()');
      }
      expect(walker(g).isEnded, isTrue);
      expect(log.join('\n'), contains('the walker throws'));
      expect(log.last, contains('stopped'));
      expect(g.controls.cursorHidden, hid);
      for (var i = 0; i < 60; i++) {
        g.tick(1 / 60);
      }
      expect(lua(g, 'return Walker.Doubles(1)'), isEmpty);
      expect(
        g.runtime.engine.clipLayers.where((l) => l.controller.manualTime),
        isEmpty,
      );
    });
  }

  group(
    'made in this isolate',
    () => cases(() => directGame(Walker.new)),
    skip: skip,
  );

  group('as a program', () {
    late Program program;
    setUpAll(() async {
      program = await Program.start(File('test/programs/walker.dart'), api: 1);
    });
    tearDownAll(() => program.stop());
    cases(() => programGame(program.handle));
  }, skip: skip);
}
