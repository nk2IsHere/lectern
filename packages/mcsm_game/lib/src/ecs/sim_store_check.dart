import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import '../sim/game_view.dart';
import '../sim/packed_pose.dart';
import 'sim.g.dart';
import 'sim_store_reader.dart';

/// The checked build's comparison of the sim store with a replica that the
/// same frames fed. It counts the frames it compared and those whose slot
/// had not arrived.
final class SimStoreCheck {
  SimStoreCheck(this.store, {this.states = true});

  final SimStoreReader store;

  /// True when the replica gets the chore states, which give the moved
  /// flag. The build isolate's replica gets none.
  final bool states;

  /// Frames compared, frames that the sim wrote no slot for, frames whose
  /// slot had not arrived, and over all frames the entities compared and
  /// those of them whose property keys were compared.
  int compared = 0, unwritten = 0, late = 0, entities = 0, looks = 0;

  /// The counts as a log line.
  String get census =>
      'ecs check: $compared frames compared, $unwritten without a slot, '
      '$late before their slot, $entities entities, $looks with their keys, '
      '${store.attaches} stores';

  /// Compares the slot of store frame [storeFrame] with [view], which has
  /// applied the snapshot of that frame. Returns the first difference as a
  /// line with the frame, the agent, the component and the field, or null.
  /// A view that reads the anchors and the poses from [store] leaves them
  /// out of the comparison.
  String? check(GameView view, int storeFrame) {
    if (storeFrame == 0) {
      unwritten++;
      return null;
    }
    final fromStore = identical(view.store, store);
    if (!fromStore) store.bind(storeFrame);
    final r = store.reader, t = store.tables;
    if (r == null || t == null || r.slot < 0 || r.frame != storeFrame) {
      late++;
      return null;
    }
    compared++;
    final c = _Compare(store, t, view, storeFrame, states, fromStore);
    final d = c.names() ?? c.camera();
    entities += c.entities;
    looks += c.looks;
    return d;
  }
}

/// One frame's comparison.
final class _Compare {
  _Compare(this.s, this.t, this.view, this.frame, this.states, this.fromStore);

  final SimStoreReader s;
  final SimTables t;
  final GameView view;
  final int frame;
  final bool states;

  /// The view reads the anchors and the poses from the store.
  final bool fromStore;
  String agent = '';
  int entities = 0, looks = 0;

  String _diff(String field, Object? store, Object? replica) =>
      'ecs check: frame ${view.frame} (store $frame), agent "$agent", '
      '$field: store $store, replica $replica';

  /// The live names in order, then each name's components.
  String? names() {
    final world = view.runtime.world;
    final moved = <String>{
      for (final e in view.runtime.states.entries)
        if (e.value.mover != null || e.value.moverAdditive != null)
          e.key.toLowerCase(),
    };
    final r = s.reader!;
    var rank = 0;
    for (final name in view.liveNames) {
      agent = name;
      final id = s.idOf(name);
      if (id < 0 || !r.isAlive(id)) return _diff('entity', 'none', 'live');
      if (t.order.rank(id) != rank) {
        return _diff('Order.rank', t.order.rank(id), rank);
      }
      rank++;
      entities++;
      final d =
          _visibility(id, name) ??
          (fromStore ? null : _anchor(id, world.anchor(name))) ??
          _placement(id, name, world, moved.contains(name)) ??
          (fromStore ? null : _pose(id, world.pose(name), false)) ??
          (fromStore
              ? null
              : _pose(id, world.pose(name, absolute: true), true)) ??
          _look(id, view.runtime.madeAgentSet(name));
      if (d != null) return d;
    }
    if (r.live - 1 != rank) {
      agent = '';
      return _diff('live entities', r.live - 1, rank);
    }
    return null;
  }

  String? _visibility(int id, String name) {
    final entry = view.findAgent(name)?.data.index ?? -1;
    final e = t.visibility.entry(id);
    return e == entry ? null : _diff('Visibility.entry', e, entry);
  }

  String? _anchor(int id, JointValue? v) {
    if (v == null) return _diff('Anchor', 'local', 'none');
    final tr = v.translation, q = v.rotation;
    final want = [tr.x, tr.y, tr.z, q.x, q.y, q.z, q.w];
    for (var k = 0; k < 7; k++) {
      if (!_sameF32(t.anchor.local(id, k), want[k])) {
        return _diff('Anchor.local[$k]', t.anchor.local(id, k), want[k]);
      }
    }
    return null;
  }

  String? _placement(int id, String name, AgentWorld world, bool moved) {
    final p = t.placement;
    final li = world.parentOf(name);
    final attached = li != null && li.attached;
    if (p.attached(id) != attached) {
      return _diff('Placement.attached', p.attached(id), attached);
    }
    final parent = attached ? s.idOf(li.agent.toLowerCase()) : -1;
    if (p.parent(id) != parent) {
      return _diff('Placement.parent', p.parent(id), parent);
    }
    final node = attached ? li.node.toLowerCase() : '';
    final hex = attached
        ? '${p.nodeHi(id).toRadixString(16).padLeft(8, '0')}'
              '${p.nodeLo(id).toRadixString(16).padLeft(8, '0')}'
        : '';
    if (node.length == 16 ? hex != node : p.nodeHi(id) != 0) {
      return _diff('Placement.node', hex, node);
    }
    if (states && p.moved(id) != moved) {
      return _diff('Placement.moved', p.moved(id), moved);
    }
    final m = world.worldInto(name, _scratch).storage;
    for (var k = 0; k < 16; k++) {
      if (!_sameF32(p.world(id, k), m[k])) {
        return _diff('Placement.world[$k]', p.world(id, k), m[k]);
      }
    }
    return null;
  }

  static final _scratch = Matrix4.zero();

  String? _pose(int id, Map<String, JointValue>? pose, bool absolute) {
    final p = t.pose;
    final c = absolute ? 'Pose.absJoints' : 'Pose.joints';
    final skeleton = absolute ? p.absSkeleton(id) : p.skeleton(id);
    final n = absolute ? p.absJointsLength(id) : p.jointsLength(id);
    double at(int i, int k) =>
        absolute ? p.absJoints(id, i, k) : p.joints(id, i, k);
    if (pose == null) {
      if (skeleton != -1 || n != 0) return _diff(c, '$skeleton/$n', 'none');
      return null;
    }
    if (pose is PackedPose) {
      // The store numbers its skeletons apart from the snapshot's packer.
      final had = s.skeletons.keysOf(skeleton)?.names;
      final want = pose.poseKeys?.names;
      if (had == null || want == null || had.join(',') != want.join(',')) {
        return _diff('$c skeleton', had, want);
      }
      final d = pose.data, joints = pose.floats ~/ 7;
      if (n != joints) return _diff('$c length', n, joints);
      for (var i = 0; i < joints; i++) {
        for (var k = 0; k < 7; k++) {
          if (!_sameF32(at(i, k), d[i * 7 + k])) {
            return _diff('$c[$i][$k]', at(i, k), d[i * 7 + k]);
          }
        }
      }
      return null;
    }
    if (skeleton != -2) return _diff('$c skeleton', skeleton, 'a map');
    final values = pose.values.toList();
    if (n != values.length) return _diff('$c length', n, values.length);
    for (var i = 0; i < n; i++) {
      final q = values[i].rotation.storage, v = values[i].translation.storage;
      final want = [q[0], q[1], q[2], q[3], v[0], v[1], v[2]];
      for (var k = 0; k < 7; k++) {
        if (!_sameF32(at(i, k), want[k])) {
          return _diff('$c[$i][$k]', at(i, k), want[k]);
        }
      }
    }
    return null;
  }

  /// The keys of a property set that the replica has made. A set that no
  /// read made is left out, as the build has not read it.
  String? _look(int id, PropSet? x) {
    if (x == null) return null;
    looks++;
    Object? get(String key) => x.get(keyOf(key))?.value;
    final visible = get('Runtime: Visible') != false;
    if (t.visibility.visible(id) != visible) {
      return _diff('Visibility.visible', t.visibility.visible(id), visible);
    }
    final l = t.lookState;
    final facing = get('Camera Facing') == true;
    if (l.facing(id) != facing) {
      return _diff('LookState.facing', l.facing(id), facing);
    }
    final one = get('D3D Mesh'), list = get('D3D Mesh List');
    if (l.meshSet(id) != (one != null)) {
      return _diff('LookState.meshSet', l.meshSet(id), one != null);
    }
    if (!_sameMesh(l.mesh(id), one)) {
      return _diff('LookState.mesh', _meshText(l.mesh(id)), one);
    }
    if (l.listSet(id) != (list != null)) {
      return _diff('LookState.listSet', l.listSet(id), list != null);
    }
    final items = list is List ? list : const <Object?>[];
    if (l.meshListLength(id) != items.length) {
      return _diff(
        'LookState.meshList length',
        l.meshListLength(id),
        items.length,
      );
    }
    for (var i = 0; i < items.length; i++) {
      if (!_sameMesh(l.meshList(id, i), items[i])) {
        return _diff(
          'LookState.meshList[$i]',
          _meshText(l.meshList(id, i)),
          items[i],
        );
      }
    }
    final share = get('Render Share Skeleton With Agent');
    final want = share is String && share.isNotEmpty ? share : '';
    final had = s.strings[l.share(id)];
    if (had != want) return _diff('LookState.share', had, want);
    return null;
  }

  bool _sameMesh(int m, Object? v) {
    if (m == 0) {
      return v is! String && !(v is Map && v['file'] is String);
    }
    final text = s.strings[m >> 1];
    if (m & 1 != 0) return v is Map && v['file'] == text;
    return v == text;
  }

  String _meshText(int m) =>
      m == 0 ? 'none' : '${m & 1 != 0 ? 'file ' : ''}${s.strings[m >> 1]}';

  /// The session's camera on entity 0.
  String? camera() {
    agent = '';
    final c = view.runtime.camera.current;
    final cam = t.camera;
    final had = s.strings[cam.agent(0)];
    if (had != (c?.agent ?? '')) return _diff('Camera.agent', had, c?.agent);
    final pairs = [
      ('fov', cam.fov(0), c?.fovDegrees ?? 0.0),
      ('near', cam.near(0), c?.near ?? 0.0),
      ('far', cam.far(0), c?.far ?? 0.0),
    ];
    for (final (f, a, b) in pairs) {
      if (!_sameF64(a, b)) return _diff('Camera.$f', a, b);
    }
    return null;
  }
}

final _f32 = Float32List(2);
final _u32 = Uint32List.view(_f32.buffer);
final _f64 = Float64List(2);
final _i64 = Int64List.view(_f64.buffer);

/// True when [a] and [b] have the same bits as float32 values.
bool _sameF32(double a, double b) {
  _f32
    ..[0] = a
    ..[1] = b;
  return _u32[0] == _u32[1];
}

bool _sameF64(double a, double b) {
  _f64
    ..[0] = a
    ..[1] = b;
  return _i64[0] == _i64[1];
}
