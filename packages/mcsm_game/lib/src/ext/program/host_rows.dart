// The game's objects behind the numbers that a mod has for them.
import 'package:lectern_mod/host.dart';
import 'package:mcsm_chore/mcsm_chore.dart' as chore;
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../../lua/objects.dart' show symbolOfLua;
import '../../scenes/scenes.dart';
import '../../session/session.dart';
import '../../walk/walk_boxes.dart';
import 'agent_looks.dart';
import 'host_memory.dart';

/// A value of an agent that the mod watches.
typedef WatchedValue = ({GameAgent agent, String name, int key});

/// The rows of one mod. An agent, a watched value, a bone and a function keep
/// their number for as long as the game runs. The row of something that plays
/// goes to another one after its end.
final class HostRows {
  HostRows(this.session, this.memory);
  final GameSession session;
  final HostMemory memory;

  final agents = <GameAgent>[];
  final _ids = <GameAgent, int>{};

  /// The numbers of the agents whose facts each call fills.
  final watched = <int>[];

  /// Those of them whose facts are filled for the end of a frame too.
  final atEnd = <int>[];
  final values = <WatchedValue>[];

  /// The rows of [values] whose agent the game still has.
  final _open = <int>[];
  final bones = <({GameAgent agent, String joint})>[];
  final functions = <LuaFunction>[];

  /// What plays by its row, or null for a free row, and the turn and the pose
  /// of a row that has one.
  final playing = <chore.Controller?>[];
  final turns = <int, chore.JointTurn>{};
  final poses = <int, chore.JointPose>{};
  int _posesEnd = 0;

  /// The walk boxes that the mod asked for, and the first byte of each.
  final _walks = <WalkBoxes>[];
  final _walksAt = <int>[];
  int _walksEnd = 0;

  /// Rows whose controller was over at the last look, and those of the clips,
  /// turns and poses that the mod put on a body.
  final _over = <bool>[], _isLayer = <bool>[];

  // The numbers.

  int idOf(GameAgent a) => _ids[a] ?? _add(a);

  // alloc-cold: the first use of an agent
  int _add(GameAgent a) {
    final id = _ids[a] = agents.length;
    agents.add(a);
    memory.agents.reserve(agents.length * agentWords * 8);
    readAgent(id);
    return id;
  }

  // alloc-cold: a request
  /// Gives the mod the agent [a].
  void giveAgent(GameAgent a) => memory.give
    ..integer(idOf(a))
    ..text(a.name);

  // alloc-cold: a function of the scripts
  int functionOf(LuaFunction f) {
    final at = functions.indexOf(f);
    if (at >= 0) return at;
    functions.add(f);
    return functions.length - 1;
  }

  // alloc-cold: a request
  int watchValue(int id, String name) {
    values.add((agent: agents[id], name: name, key: symbolOfLua(name)));
    memory.values.reserve(values.length * valueWords * 8);
    final row = values.length - 1;
    _open.add(row);
    readValue(row);
    return row;
  }

  // alloc-cold: a request
  int bone(GameAgent agent, String joint) {
    bones.add((agent: agent, joint: joint));
    memory.bones.reserve(bones.length * boneWords * 8);
    return bones.length - 1;
  }

  // alloc-cold: something begins to play
  /// Gives [c] a row. The mod alone moves a [layer].
  int play(chore.Controller c, {bool layer = false}) {
    var row = playing.indexOf(null);
    if (row < 0) {
      row = playing.length;
      playing.add(null);
      _over.add(false);
      _isLayer.add(false);
      memory.playing.reserve(playing.length * playWords * 8);
    }
    playing[row] = c;
    _over[row] = false;
    _isLayer[row] = layer;
    final at = row * playWords;
    memory.playing.ints[at + playChanged] = 0;
    memory.playing.ints[at + playUse]++;
    readPlaying(row);
    return row;
  }

  int useOf(int row) => memory.playing.ints[row * playWords + playUse];

  /// What plays in [row] for the mod's [use] of it, or null when it is over.
  chore.Controller? at(int row, int use) =>
      row < playing.length && useOf(row) == use ? playing[row] : null;

  // alloc-cold: once per turn and fight
  int addTurn(chore.JointTurn t) {
    var id = 0;
    while (turns.containsKey(id)) {
      id++;
    }
    turns[id] = t;
    memory.turns.reserve((id + 1) * turnWords * 8);
    _writeTurn(id, t);
    return id;
  }

  void _writeTurn(int id, chore.JointTurn t) {
    final at = id * turnWords;
    memory.turns.floats
      ..[at + turnAngle] = t.angle
      ..[at + turnX] = t.axisX
      ..[at + turnY] = t.axisY
      ..[at + turnZ] = t.axisZ;
    memory.turns.ints[at + turnChanged] = 0;
  }

  // alloc-cold: once per pose and fight
  /// Returns the word at which the pose begins.
  int addPose(chore.JointPose p) {
    final at = _posesEnd;
    _posesEnd += p.rotations.length + poseWords;
    poses[at] = p;
    memory.poses.reserve(_posesEnd * 8);
    memory.poses.ints[at] = 0;
    memory.poses.floats.setAll(at + poseWords, p.rotations);
    return at;
  }

  // alloc-cold: once per fight
  /// Returns the byte at which the triangles of [boxes] begin.
  int walksAt(WalkBoxes boxes) {
    var i = _walks.indexWhere((b) => identical(b, boxes));
    if (i < 0) {
      i = _walks.length;
      _walks.add(boxes);
      _walksAt.add(_walksEnd);
      _walksEnd += boxes.triCount;
      memory.walks.reserve(_walksEnd);
    }
    _readWalks(i);
    return _walksAt[i];
  }

  void _readWalks(int i) =>
      memory.walks.bytes.setAll(_walksAt[i], _walks[i].triangles.usable);

  // The facts.

  /// Fills the rows of the watched agents and values, of what plays and of the
  /// walk boxes.
  void readAll() {
    // One that is gone is read once more. The last row takes its place.
    for (var i = watched.length - 1; i >= 0; i--) {
      final id = watched[i];
      readAgent(id);
      if (agents[id].alive) continue;
      watched[i] = watched.last;
      watched.length--;
    }
    for (var i = _open.length - 1; i >= 0; i--) {
      final row = _open[i];
      readValue(row);
      if (values[row].agent.alive) continue;
      _open[i] = _open.last;
      _open.length--;
    }
    for (var i = 0; i < playing.length; i++) {
      // The values of a layer are the mod's own.
      if (playing[i] != null && !_isLayer[i]) readPlaying(i);
    }
    for (var i = 0; i < _walks.length; i++) {
      _readWalks(i);
    }
  }

  /// Fills the rows for the end of a frame.
  void readAtEnd() {
    for (var i = 0; i < atEnd.length; i++) {
      readAgent(atEnd[i]);
    }
  }

  void readAgent(int id) {
    final a = agents[id], at = id * agentWords, block = memory.agents;
    // The first use of the holder can move the block.
    final holder = a.alive ? a.parent : null;
    final parent = holder == null || !holder.alive ? -1 : idOf(holder);
    final f = block.floats;
    if (!a.alive) {
      block.ints[at + agentFlags] = 0;
      return;
    }
    a.worldInto(f, at + agentWorld);
    final own = a.localTransform;
    for (var i = 0; i < 7; i++) {
      f[at + agentLocal + i] = own[i];
    }
    f[at + agentSceneSpeed] = a.scene.timeScale;
    final shown = block.ints[at + agentFlags] & agentShown;
    block.ints
      ..[at + agentParent] = parent
      ..[at + agentFlags] = agentExists | (a.hidden ? agentHidden : 0) | shown;
  }

  void readShown(int id) {
    final at = id * agentWords + agentFlags, ints = memory.agents.ints;
    ints[at] = agentIsShown(session, agents[id])
        ? ints[at] | agentShown
        : ints[at] & ~agentShown;
  }

  void readValue(int i) {
    final v = values[i], at = i * valueWords, block = memory.values;
    final now = v.agent.alive
        ? session.propsOf(v.agent).get(v.key)?.value
        : null;
    block.ints[at + valueKind] = switch (now) {
      null => valueNone,
      num() => valueIsNumber,
      bool() => valueIsFlag,
      _ => valueIsOther,
    };
    block.floats[at + valueNumber] = switch (now) {
      final num n => n.toDouble(),
      true => 1,
      _ => 0,
    };
  }

  void readPlaying(int row) {
    final c = playing[row]!, at = row * playWords, block = memory.playing;
    block.floats
      ..[at + playTime] = c.time
      ..[at + playLength] = c.length
      ..[at + playSpeed] = c.timeScale
      ..[at + playWeight] = c.ownContribution
      ..[at + playVolume] = c.ownSoundVolume;
    block.ints[at + playFlags] =
        (c.active ? playActive : 0) | (c.finished ? playFinished : 0);
  }

  /// Frees the rows of what the mod saw as over in the last frame.
  void letGoOfOver() {
    for (var i = 0; i < playing.length; i++) {
      final c = playing[i];
      if (c == null) continue;
      if (_over[i]) {
        _free(i);
      } else if (c.finished) {
        _over[i] = true;
        readPlaying(i);
      }
    }
  }

  // alloc-cold: something ended
  void _free(int row) {
    final c = playing[row]!;
    playing[row] = null;
    turns.removeWhere((_, t) => identical(t.controller, c));
    poses.removeWhere((_, p) => identical(p.controller, c));
    memory.playing.ints[row * playWords + playUse]++;
  }

  // The changes of the mod.

  /// Takes over what the mod changed since the last call.
  void applyChanges() {
    final all = memory.changes, count = all.used >> 3;
    for (var i = 0; i < count; i++) {
      final change = all.ints[i], row = change >> changeShift;
      switch (change & (1 << changeShift) - 1) {
        case changedPlaying:
          applyPlaying(row);
        case changedTurn:
          _applyTurn(row);
        default:
          _applyPose(row);
      }
    }
    all.used = 0;
  }

  void applyPlaying(int row) {
    final at = row * playWords, block = memory.playing;
    final changed = block.ints[at + playChanged];
    if (changed == 0) return;
    block.ints[at + playChanged] = 0;
    final c = playing[row], f = block.floats;
    if (c == null) return;
    if (changed & 1 << playSpeed != 0) c.timeScale = f[at + playSpeed];
    if (changed & 1 << playTime != 0) c.time = f[at + playTime];
    if (changed & 1 << playWeight != 0) c.ownContribution = f[at + playWeight];
    if (changed & 1 << playVolume != 0) c.ownSoundVolume = f[at + playVolume];
  }

  void _applyTurn(int id) {
    final at = id * turnWords, f = memory.turns.floats;
    memory.turns.ints[at + turnChanged] = 0;
    turns[id]
      ?..angle = f[at + turnAngle]
      ..axisX = f[at + turnX]
      ..axisY = f[at + turnY]
      ..axisZ = f[at + turnZ];
  }

  void _applyPose(int at) {
    memory.poses.ints[at] = 0;
    final p = poses[at];
    if (p == null) return;
    final to = p.rotations, from = memory.poses.floats;
    for (var i = 0; i < to.length; i++) {
      to[i] = from[at + poseWords + i];
    }
  }

  // The snapshot.

  void snapWrite(SnapWriter w) {
    w
      ..list(agents, w.ref)
      ..list(watched, w.uint)
      ..list(atEnd, w.uint)
      ..list(values, (v) {
        w
          ..uint(idOf(v.agent))
          ..str(v.name);
      })
      ..list(bones, (b) {
        w
          ..uint(idOf(b.agent))
          ..str(b.joint);
      })
      ..list(functions, w.ref)
      ..list(playing, w.ref)
      ..list([for (var i = 0; i < playing.length; i++) useOf(i)], w.uint)
      ..list(_over, w.boolean)
      ..list(_isLayer, w.boolean)
      ..uint(turns.length);
    for (final MapEntry(:key, :value) in turns.entries) {
      w
        ..uint(key)
        ..ref(value);
    }
    w
      ..uint(_posesEnd)
      ..uint(poses.length);
    for (final MapEntry(:key, :value) in poses.entries) {
      w
        ..uint(key)
        ..ref(value);
    }
  }

  /// Reads into new rows.
  void snapRead(SnapReader r) {
    for (final a in r.list(r.ref<GameAgent>)) {
      _ids[a] = agents.length;
      agents.add(a);
    }
    memory.agents.reserve(agents.length * agentWords * 8);
    r
      ..listInto(watched, r.uint)
      ..listInto(atEnd, r.uint);
    r.listInto(values, () {
      final a = agents[r.uint()], name = r.str();
      return (agent: a, name: name, key: symbolOfLua(name));
    });
    memory.values.reserve(values.length * valueWords * 8);
    r.listInto(bones, () => (agent: agents[r.uint()], joint: r.str()));
    memory.bones.reserve(bones.length * boneWords * 8);
    r
      ..listInto(functions, r.ref<LuaFunction>)
      ..listInto(playing, r.ref<chore.Controller?>);
    memory.playing.reserve(playing.length * playWords * 8);
    final uses = r.list(r.uint);
    for (var i = 0; i < uses.length; i++) {
      memory.playing.ints[i * playWords + playUse] = uses[i];
    }
    r
      ..listInto(_over, r.boolean)
      ..listInto(_isLayer, r.boolean);
    for (var n = r.uint(); n > 0; n--) {
      final id = r.uint();
      turns[id] = r.ref<chore.JointTurn>();
      memory.turns.reserve((id + 1) * turnWords * 8);
    }
    _posesEnd = r.uint();
    memory.poses.reserve(_posesEnd * 8);
    for (var n = r.uint(); n > 0; n--) {
      poses[r.uint()] = r.ref<chore.JointPose>();
    }
  }

  /// Fills all rows once the snapshot is read.
  void restored() {
    _open
      ..clear()
      ..addAll([for (var i = 0; i < values.length; i++) i]);
    for (var i = 0; i < agents.length; i++) {
      readAgent(i);
    }
    turns.forEach(_writeTurn);
    for (final MapEntry(:key, :value) in poses.entries) {
      memory.poses.floats.setAll(key + poseWords, value.rotations);
    }
    for (var i = 0; i < playing.length; i++) {
      if (playing[i] != null) readPlaying(i);
    }
    readAll();
  }
}
