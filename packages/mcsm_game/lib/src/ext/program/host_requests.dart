// The requests of a mod in the middle of its call.
import 'dart:typed_data';

import 'package:lectern_mod/host.dart';
import 'package:mcsm_chore/mcsm_chore.dart' as chore;
import 'package:mcsm_paths/mcsm_paths.dart'
    show SliceOverlays, gameDeclarations;
import 'package:mcsm_space/mcsm_space.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import '../../look/mesh_box.dart';
import '../../lua/objects.dart' show symbolOfLua;
import '../../scenes/scenes.dart';
import '../../session/session.dart';
import '../../space/session_space.dart';
import 'host_orders.dart';
import 'host_rows.dart';
import 'script_values.dart';

/// The names of [BoneGroup] in a skeleton.
const _groups = ['AG_Root', 'AG_BodyLower', 'AG_BodyUpper'];

final class HostRequests {
  HostRequests(this.session, this.rows, this.orders, this.folders);
  final ModFolders folders;
  final GameSession session;
  final HostRows rows;
  final HostOrders orders;

  final _cuts = <SpaceSet>[];
  static final _spaces = Expando<SceneSpaces>('spaces of a session');

  final _joint = Matrix4.zero();

  /// Serves the request [number] and returns its answer. Longer answers are in
  /// the block for the mod.
  int serve(int number) {
    final which = GameRequest.values[number & 0xff];
    if (which == GameRequest.grow) return _grow(number >> 8);
    final take = rows.memory.take..begin(), give = rows.memory.give..begin();
    final answer = switch (which) {
      GameRequest.refresh => _refresh(),
      GameRequest.readBones => _readBones(),
      GameRequest.readShown => _readShown(),
      GameRequest.readAgents => _readAgents(),
      GameRequest.about => _about(),
      GameRequest.seed => session.time(),
      GameRequest.agent => _agent(take.text()),
      GameRequest.agentsOf => _agentsOf(take.integer()),
      GameRequest.children => _children(take.integer()),
      GameRequest.watch => _watch(take.integer(), atEnd: take.flag()),
      GameRequest.readAgent => _readAgent(take.integer()),
      GameRequest.watchValue => rows.watchValue(take.integer(), take.text()),
      GameRequest.readValue => _readValue(take.integer(), take.text()),
      GameRequest.play => _play(),
      GameRequest.playing => _playing(take.text()),
      GameRequest.clip => _clip(),
      GameRequest.turn => _turn(),
      GameRequest.pose => _pose(),
      GameRequest.clipPath => _clipPath(),
      GameRequest.skeleton => _skeleton(take.integer()),
      GameRequest.bone => _bone(take.integer(), take.text()),
      GameRequest.readAhead => _readAhead(),
      GameRequest.walkPlaces => _walkPlaces(take.integer()),
      GameRequest.space => _space(),
      GameRequest.spaceOfBytes => _spaceOfBytes(),
      GameRequest.spaceParts => _spaceParts(),
      GameRequest.prepareSpace => _prepareSpace(take.integer()),
      GameRequest.takeSpace => _takeSpace(take.integer()),
      GameRequest.callFunction => _callFunction(take.integer()),
      GameRequest.picture => _picture(take.integer()),
      GameRequest.sceneOf => _sceneOf(take.integer()),
      GameRequest.meshBox => _meshBox(take.text()),
      GameRequest.lineClip => _lineClip(take.integer()),
      GameRequest.clipPose => _clipPose(),
      GameRequest.grow => 0,
    };
    give.end();
    return answer;
  }

  // alloc-cold: once per part
  int _about() {
    rows.memory.give
      ..text(folders.own)
      ..text(folders.data)
      ..text(folders.cache)
      ..texts(SliceOverlays.of(session.slice.root).stackNames);
    return 0;
  }

  // alloc-cold: a block that is too small
  int _grow(int at) {
    final block = rows.memory.blocks[at];
    rows.memory.grow(block, block.used);
    return 0;
  }

  int _refresh() {
    orders.apply();
    rows.readAll();
    return 0;
  }

  int _readBones() {
    final take = rows.memory.take, to = rows.memory.bones.floats;
    final world = session.runtime.world, m = _joint.storage;
    orders.apply();
    for (var n = take.integer(); n > 0; n--) {
      final id = take.integer(), at = id * boneWords, b = rows.bones[id];
      final known =
          b.agent.alive &&
          world.jointLocal(b.agent.name, b.joint, into: _joint) != null;
      if (!known) {
        to[at + 15] = 0;
        continue;
      }
      for (var i = 0; i < 16; i++) {
        to[at + i] = m[i];
      }
    }
    return 0;
  }

  int _readAgents() {
    final take = rows.memory.take;
    orders.apply();
    for (var n = take.integer(); n > 0; n--) {
      rows.readAgent(take.integer());
    }
    return 0;
  }

  int _readShown() {
    final take = rows.memory.take;
    orders.apply();
    for (var n = take.integer(); n > 0; n--) {
      rows.readShown(take.integer());
    }
    return 0;
  }

  // Those below run once or some times in a fight.

  // alloc-cold: a request
  int _agent(String name) {
    final a = session.scenes.findAgent(name);
    if (a == null) return 0;
    rows.giveAgent(a);
    return 1;
  }

  // alloc-cold: a request
  int _agentsOf(int id) {
    final all = [
      for (final a in rows.agents[id].scene.agents)
        if (a.alive) a,
    ];
    for (final a in all) {
      rows.giveAgent(a);
      rows.memory.give
        ..text(a.data.kind)
        ..text(a.data.skeleton ?? '');
    }
    return all.length;
  }

  // alloc-cold: a request
  int _children(int id) {
    orders.apply();
    final all = rows.agents[id].children;
    all.forEach(rows.giveAgent);
    return all.length;
  }

  // alloc-cold: a request
  int _watch(int id, {required bool atEnd}) {
    orders.apply();
    if (!rows.watched.contains(id)) rows.watched.add(id);
    if (atEnd && !rows.atEnd.contains(id)) rows.atEnd.add(id);
    rows.readAgent(id);
    return 0;
  }

  // alloc-cold: a request
  int _readAgent(int id) {
    orders.apply();
    rows.readAgent(id);
    rows.giveAgent(rows.agents[id]);
    return 0;
  }

  // alloc-cold: a request
  int _readValue(int id, String name) {
    orders.apply();
    final value = session
        .propsOf(rows.agents[id])
        .get(symbolOfLua(name))
        ?.value;
    giveValue(rows, value);
    return 0;
  }

  // alloc-cold: a chore begins
  int _play() {
    final take = rows.memory.take;
    final file = take.text(), priority = take.integer();
    final roles = {
      for (var n = take.integer(); n > 0; n--) take.text(): take.text(),
    };
    orders.apply();
    return _row(session.playChore(file, priority: priority, remap: roles));
  }

  int _row(chore.Controller? c, {bool layer = false}) {
    if (c == null) return -1;
    final had = rows.playing.indexOf(c);
    final row = had >= 0 ? had : rows.play(c, layer: layer);
    rows.memory.give.integer(rows.useOf(row));
    return row;
  }

  // alloc-cold: some frames of a fight
  int _playing(String name) {
    for (final i in session.runtime.engine.playing) {
      final file = session.choreOf[i.controller]?.toLowerCase() ?? '';
      if (!file.startsWith(name) || i.controller.finished) continue;
      return _row(i.controller);
    }
    return -1;
  }

  // alloc-cold: once per clip and fight
  int _clip() {
    final take = rows.memory.take, engine = session.runtime.engine;
    final a = rows.agents[take.integer()], file = '${take.text()}.anm';
    final priority = take.integer();
    final groups = {
      for (var n = take.integer(); n > 0; n--) _groups[take.integer()]: 1.0,
    };
    final found = engine.clipFor(a.name, file);
    final c = chore.Controller(
      length: found?.length ?? 1,
      priority: priority,
      manualTime: true,
    );
    c
      ..ownContribution = 0
      ..play();
    engine.addLayer(
      chore.BodyClip(a.name, file, c, groups, scene: a.scene.name),
    );
    final row = _row(c, layer: true);
    rows.memory.give.flag(found != null);
    return row;
  }

  // alloc-cold: once per turn and fight
  int _turn() {
    final take = rows.memory.take, a = rows.agents[take.integer()];
    final priority = take.integer();
    final t = chore.JointTurn(
      a.name,
      chore.Controller(length: 1, priority: priority, manualTime: true)..play(),
      joints: take.texts(),
      shares: take.numbers(),
      scene: a.scene.name,
    );
    session.runtime.engine.addLayer(t);
    final row = _row(t.controller, layer: true);
    rows.memory.give.integer(rows.addTurn(t));
    return row;
  }

  // alloc-cold: once per pose and fight
  int _pose() {
    final take = rows.memory.take, a = rows.agents[take.integer()];
    final priority = take.integer();
    final c = chore.Controller(length: 1, priority: priority, manualTime: true)
      ..play()
      ..ownContribution = 0;
    final p = chore.JointPose(
      a.name,
      c,
      joints: take.texts(),
      scene: a.scene.name,
    );
    session.runtime.engine.addLayer(p);
    final row = _row(c, layer: true);
    rows.memory.give.integer(rows.addPose(p));
    return row;
  }

  // alloc-cold: once per clip
  int _clipPath() {
    final take = rows.memory.take, a = rows.agents[take.integer()];
    final name = take.text(), parts = take.integer();
    final c = session.runtime.engine.clipFor(a.name, '$name.anm');
    if (c == null || c.joints.isEmpty) return 0;
    final all = Float64List(7 * (parts + 1)), root = c.joints.first;
    var n = 0;
    for (var i = 0; i <= parts; i++) {
      final now = c.sample(root, c.length * i / parts);
      if (now == null) break;
      _trsInto(all, n++, now);
    }
    rows.memory.give
      ..number(c.length)
      ..numbers(Float64List.sublistView(all, 0, 7 * n));
    return 1;
  }

  // alloc-cold: once per clip
  int _clipPose() {
    final take = rows.memory.take, a = rows.agents[take.integer()];
    final name = take.text(), time = take.number();
    final c = session.runtime.engine.clipFor(a.name, '$name.anm');
    final joints = _skeletonOf(a)?.joints;
    if (c == null || joints == null) return 0;
    final all = Float64List(7 * joints.length);
    for (final (i, j) in joints.indexed) {
      _trsInto(all, i, c.sample(j.name, time) ?? j.rest);
    }
    rows.memory.give.numbers(all);
    return 1;
  }

  /// Writes the place and the turn of [v] as the numbers [i] of [all].
  static void _trsInto(Float64List all, int i, chore.JointValue v) {
    final p = v.translation, q = v.rotation;
    all
      ..[7 * i] = p.x
      ..[7 * i + 1] = p.y
      ..[7 * i + 2] = p.z
      ..[7 * i + 3] = q.x
      ..[7 * i + 4] = q.y
      ..[7 * i + 5] = q.z
      ..[7 * i + 6] = q.w;
  }

  chore.SkeletonData? _skeletonOf(GameAgent a) => switch (a.data.skeleton) {
    final file? => session.slice.skeleton(file),
    null => null,
  };

  // alloc-cold: once per agent
  int _skeleton(int id) {
    final joints = _skeletonOf(rows.agents[id])?.joints ?? const [];
    final rest = Float64List(7);
    for (final j in joints) {
      _trsInto(rest, 0, j.rest);
      rows.memory.give
        ..text(j.name)
        ..integer(j.parent)
        ..numbers(rest);
    }
    return joints.length;
  }

  // alloc-cold: once per bone
  int _bone(int id, String name) {
    final a = rows.agents[id], symbol = chore.symbolOf(name);
    final all = _skeletonOf(a)?.joints ?? const <chore.SkeletonJoint>[];
    final at = all.indexWhere((j) => j.name == name || j.name == symbol);
    if (at < 0) return -1;
    rows.memory.give.integer(at);
    return rows.bone(a, all[at].name);
  }

  // alloc-cold: some times in a fight
  int _readAhead() {
    final take = rows.memory.take, file = take.text(), id = take.integer();
    final clip = take.text();
    if (file.isNotEmpty) session.slice.chore(file);
    if (id >= 0 && clip.isNotEmpty) {
      session.runtime.engine.clipFor(rows.agents[id].name, '$clip.anm');
    }
    return 0;
  }

  // alloc-cold: once per fight
  int _walkPlaces(int id) {
    final boxes = session.walkBoxesOf(rows.agents[id]);
    if (boxes == null) return 0;
    final at = rows.walksAt(boxes), all = boxes.triangles;
    rows.memory.give
      ..integer(at)
      ..numbers(all.corners)
      ..numbers(all.normals);
    return 1;
  }

  // The space of the scene.

  // alloc-cold: once per fight
  SceneSpaces get _ofSession => _spaces[session] ??= SceneSpaces();

  int _cut(SpaceSet set) {
    _cuts.add(set);
    return _cuts.length - 1;
  }

  // alloc-cold: once per fight
  int _space() {
    final from = rows.memory.take, box = from.numbers();
    final takes = from.texts(), leaves = from.texts();
    orders.apply();
    final set = spaceSetOf(
      session,
      box: box,
      counts: (agent) {
        final name = agent.toLowerCase();
        if (leaves.any(name.startsWith)) return false;
        return takes.any(name.startsWith) ? true : null;
      },
    );
    if (set == null) return -1;
    rows.memory.give.bytes(spaceSetToBytes(set));
    return _cut(set);
  }

  // alloc-cold: once per restore
  int _spaceOfBytes() => _cut(
    spaceSetFromBytes(
      rows.memory.take.bytes(),
      folder: session.runtime.slice.root,
      rules: declaredSpaceRules(gameDeclarations()),
    ),
  );

  // alloc-cold: once per fight
  int _spaceParts() {
    final set = _cuts[rows.memory.take.integer()];
    final names = rows.memory.take.texts();
    SpaceSet only({required bool these}) => (
      folder: set.folder,
      meshes: [
        for (final m in set.meshes)
          if (names.any(m.stem.toLowerCase().startsWith) == these) m,
      ],
      rules: set.rules,
      box: set.box,
      cell: set.cell,
      walkers: set.walkers,
    );
    final own = only(these: true);
    if (own.meshes.isEmpty) return 0;
    for (final part in [only(these: false), own]) {
      rows.memory.give
        ..integer(_cut(part))
        ..bytes(spaceSetToBytes(part));
    }
    return 1;
  }

  // alloc-cold: once per fight
  int _prepareSpace(int id) {
    _ofSession.prepare(_cuts[id]);
    return 0;
  }

  // alloc-cold: once per fight
  int _takeSpace(int id) {
    final space = _ofSession.take(_cuts[id]);
    if (space == null) {
      rows.memory.give.bytes(const []);
    } else {
      rows.memory.give.bytes(space.bytes());
    }
    return 0;
  }

  // alloc-cold: a call of a script
  int _callFunction(int id) {
    final values = takeValue(session.lua, rows)! as List<Object?>;
    orders.apply();
    session.lua.sm.start(rows.functions[id], [
      for (final v in values) luaOf(session.lua, v, rows),
    ]);
    // The script can have changed anything.
    rows.readAll();
    return 0;
  }

  // alloc-cold: once per mesh
  int _meshBox(String mesh) {
    final box = meshBox(session.slice.root, mesh);
    if (box == null) return 0;
    rows.memory.give.numbers(box);
    return 1;
  }

  // alloc-cold: once per line
  int _lineClip(int id) {
    final line = session.slice.lineById(id);
    if (line == null) return 0;
    rows.memory.give.text(line.clip);
    return 1;
  }

  // alloc-cold: some times in a fight
  int _sceneOf(int id) {
    rows.memory.give.text(rows.agents[id].scene.name);
    return 0;
  }

  // alloc-cold: some times in a fight
  int _picture(int id) {
    final a = rows.agents[id];
    rows.memory.give.text(
      session.textureOverridesOf(a)?.textureFor(a.name) ?? a.name,
    );
    return 0;
  }
}
