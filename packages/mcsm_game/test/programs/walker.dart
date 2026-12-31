// A mod for the tests of the part `Game`. It takes Jesse over in a circle and
// has a function for the scripts of each thing that a mod can do.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart';
import 'package:lectern_mod/lectern_mod.dart';
import 'package:lectern_mod/space.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, game: Walker.new);

const _alpha = Property('Render Constant Alpha');
const _health = Property('Health - Current');

final class Walker extends Game {
  Agent? _who, _other;
  late Watched _hearts;
  Clip? _steps;
  JointTurn? _lean;
  JointPose? _arm;
  ScriptCallback? _tell;
  Chore? _chore;
  bool _throws = false;
  var _time = 0.0, _x = 0.0, _z = 0.0, _frames = 0;
  final _at = Float64List(7);
  var _bones = <Bone>[];

  @override
  String get functionTable => 'Walker';

  @override
  Map<String, ScriptFunction> get functions => {
    'Begin': (v) => [_begin(v.agent(0)!)],
    'End': (v) {
      _end();
      return const [];
    },
    'OnTurn': (v) {
      _tell = v.function(0);
      return const [];
    },
    'Doubles': (v) => [for (var i = 0; i < v.length; i++) v.number(i)! * 2],
    'Echo': (v) => [v[0]],
    'Frames': (v) => [_frames.toDouble(), _who],
    'Facts': (v) {
      final a = v.agent(0)!..read();
      return [a.name, a.x, a.y, a.z, a.exists, a.isHidden, a.parent];
    },
    'Children': (v) => [v.agent(0)!.children],
    'Play': (v) {
      _chore = play(
        v.text(0)!,
        priority: 300,
        roles: {'default': v.agent(1)!.name},
      )?..volume = 0;
      return [_chore, _chore?.length];
    },
    'Loops': (v) {
      _chore!.loops(true);
      return const [];
    },
    'OnUpper': (v) {
      _chore!.onPart(v.agent(0)!, BodyPart.upper);
      return const [];
    },
    'Bones': (v) {
      final a = v.agent(0)!;
      final b = [?a.bone('spine0'), ?a.bone('head'), ?a.bone('nobody')];
      readBones(b);
      return [
        b.length.toDouble(),
        for (final one in b) ...[one.x, one.y, one.z],
      ];
    },
    'Skeleton': (v) {
      final all = v.agent(0)!.skeleton;
      return [all.length.toDouble(), all.first.name, all.first.y];
    },
    'Path': (v) {
      final p = clipPath(v.agent(0)!, v.text(1)!, 48);
      p?.at(p.count - 1, _at);
      return [p?.length, p?.count.toDouble(), _at[2]];
    },
    // The turn of the head in the first frame of a clip, by its place in the
    // skeleton.
    'Pose': (v) {
      final a = v.agent(0)!, head = a.bone('head')!.index;
      final all = clipPose(a, v.text(1)!)!;
      return [
        head.toDouble(),
        all.length / 7,
        [for (var i = 3; i < 7; i++) all[7 * head + i]],
      ];
    },
    'Beside': (v) {
      final all = agentsBeside(v.agent(0)!);
      return [
        all.length.toDouble(),
        [
          for (final a in all)
            if (a.kind == 'character') a.agent.name,
        ],
      ];
    },
    'Space': (v) {
      final a = v.agent(0)!..read();
      final cut = cutOf([
        a.x - 6, a.y - 3, a.z - 6, //
        a.x + 6, a.y + 5, a.z + 6,
      ])!;
      final again = cutOfBytes(cut.bytes)..prepare();
      final space = again.take()!, blocks = SpaceBlocks(space);
      final hit = SpaceHit();
      final found = blocks.grid.ray(
        a.x,
        a.y + 1,
        a.z,
        a.x,
        a.y - 2,
        a.z,
        hit, //
        mask: SpaceKind.body,
      );
      return [found, hit.y, a.y, space.floors.count.toDouble()];
    },
    'Walk': (v) {
      final a = v.agent(0)!..read(), all = walkPlaces(a);
      return [
        all?.count.toDouble(),
        all?.nearestFlat(a.x + 1000, a.y, a.z, _at),
      ];
    },
    // The nearest place on the walk boxes under an agent, before and after a
    // function of the scripts.
    'Blocks': (v) {
      final a = v.agent(0)!..read(), all = walkPlaces(a)!;
      final before = all.nearestFlat(a.x, a.y, a.z, _at);
      v.function(1)!.call();
      final after = all.nearestFlat(a.x, a.y, a.z, _at);
      return [before, after, _at[0], _at[1], _at[2]];
    },
    'Values': (v) {
      final a = v.agent(0)!;
      a
        ..setNumber(_alpha, 0.5)
        ..setColour(const Property('Render Diffuse Color'), 1, 0.5, 0.25)
        ..setFlag(const Property('Walker Test'), true)
        ..setText(const Property('Walker Name'), 'a name')
        ..setVector(const Property('Render Axis Scale'), 1, 2, 3)
        ..give(_health, 7);
      return [
        a.value(_alpha),
        a.value(const Property('Walker Name')),
        a.value(_health),
      ];
    },
    'Mesh': (v) => [meshBox(v.text(0)!)],
    'Line': (v) => [lineClip(v.number(0)!.toInt())],
    'Camera': (v) {
      movesCamera(v.isTrue(0));
      return const [];
    },
    'Sound': (v) {
      sound('event:/walker', 0.5);
      loudness = 0.25;
      return const [];
    },
    'Hide': (v) {
      v.agent(0)!
        ..show(false)
        ..vanish(true)
        ..fade(0.5);
      return const [];
    },
    'About': (v) => [folders.own, episode, v.agent(0)!.scene],
    'Seed': (v) => [seed.toDouble()],
    'Throw': (v) => throw StateError('the walker throws'),
    'ThrowInFrames': (v) {
      _throws = true;
      return const [];
    },
  };

  bool _begin(Agent who) {
    if (_who != null) return false;
    _who = who
      ..watch()
      ..keepPlace(true);
    _hearts = who.watchValue(_health);
    _x = who.x;
    _z = who.z;
    _other = agent('Petra')?..watch();
    _steps = clip(
      who,
      'skM1_minecraftGM_walk',
      priority: -560,
      groups: const [BoneGroup.root, BoneGroup.legs],
    );
    _lean = turn(
      who,
      const ['spine0', 'spine1'],
      const [0.5, 0.5],
      priority: -500,
    );
    _arm = pose(who, const ['shoulder_L', 'arm_L'], priority: 9900);
    _bones = [?who.bone('head')];
    log('the walker begins');
    return true;
  }

  void _end() {
    final who = _who;
    if (who == null) return;
    _who = null;
    who
      ..clear(_alpha)
      ..keepPlace(false);
    _steps!.letGo(0.2);
    _lean!.letGo(0);
    _arm!.letGo(0.2);
    holdPointer(false);
  }

  @override
  void frame() {
    if (_throws) throw StateError('the walker throws in a frame');
    final who = _who;
    if (who == null) return;
    _frames++;
    final dt = seconds * who.sceneSpeed;
    if (dt <= 0) return;
    holdPointer(true);
    _time += dt * (controls.isDown(0x57) ? 2 : 1) + controls.right;
    final x = _x + 2 * math.sin(_time), z = _z + 2 * math.cos(_time);
    who.place(x, who.y, z, 0, math.sin(_time / 2), 0, math.cos(_time / 2));
    _steps!
      ..time = _time % 1
      ..weight = 0.75;
    _lean!
      ..axis(1, 0, 0)
      ..angle = 0.2 * math.sin(_time);
    _arm!
      ..weight = 0.5
      ..setTurn(1, 0, 0, math.sin(_time / 8), math.cos(_time / 8));
    if (_frames % 30 == 0) {
      // The script calls the mod in the middle of this frame.
      _tell?.call([who, _frames.toDouble(), 'turn', true, null]);
      refresh();
      readBones(_bones);
      _other?.fade(_bones.isEmpty ? 1 : _bones.first.y.clamp(0.1, 1));
    }
    if (_hearts.or(0) < 5) who.give(_health, _hearts.or(0) + 1);
    if (_frames % 50 == 0) sound('event:/walker/step', 0.75);
  }

  @override
  void shown() => screen(Uint8List.fromList([1, _frames & 0xff]));

  @override
  void save(SnapWriter to) {
    to
      ..ref(_who)
      ..ref(_other)
      ..ref(_who == null ? null : _hearts)
      ..ref(_steps)
      ..ref(_lean)
      ..ref(_arm)
      ..ref(_tell)
      ..ref(_chore)
      ..doubles([_time, _x, _z])
      ..int_(_frames);
  }

  @override
  void restore(SnapReader from) {
    _who = from.ref<Agent?>();
    _other = from.ref<Agent?>();
    if (from.ref<Watched?>() case final w?) _hearts = w;
    _steps = from.ref<Clip?>();
    _lean = from.ref<JointTurn?>();
    _arm = from.ref<JointPose?>();
    _tell = from.ref<ScriptCallback?>();
    _chore = from.ref<Chore?>();
    final d = from.doubles();
    _time = d[0];
    _x = d[1];
    _z = d[2];
    _frames = from.int_();
    _bones = [?_who?.bone('head')];
  }
}
