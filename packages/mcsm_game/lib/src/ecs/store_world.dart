import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

import '../sim/packed_pose.dart';
import '../sim/snapshot_changes.dart';
import 'sim.g.dart';
import 'sim_store_reader.dart';
import 'store_tables.dart';

/// A replica world's anchors and world poses read from the sim's store, in
/// place of the records that a replica applies. The anchor of a name is its
/// entity's `Anchor` in the bound slot, and its pose is a [StorePose] over
/// its entity's joints.
final class StoreWorld {
  StoreWorld(this.store, this.slice);

  final SimStoreReader store;

  /// The replica's slice, whose agent keys find the entities.
  final SliceIndex slice;

  /// The replica world's nodes.
  late final nodes = StoreNodes(store, slice);

  /// The poses that are not over a skeleton by lower-cased name, as the
  /// snapshots send them.
  final _other = <String, Map<String, JointValue>>{};

  /// Each entity's pose object, made again for each store.
  final _poses = <StorePose?>[];
  int _posesOf = -1;

  /// Applies the table changes of a snapshot, then binds the slot of its
  /// frame. Returns false when the snapshot has no slot, and the slot bound
  /// before stays bound.
  bool bind(StoreTables? tables, int frame) {
    store.apply(tables);
    final r = store.reader;
    final had = r == null || r.slot < 0 ? -1 : r.frame;
    _fresh = store.bind(frame) && store.reader!.frame != had;
    _attachFresh = _fresh;
    return _fresh;
  }

  /// Set while the attachments of the slot bound last were not read yet.
  bool _attachFresh = false;

  /// Applies to [world] the runtime attachment records that the slot bound
  /// last changed, as the sim's world holds them, and adds their names to
  /// [changes] as located. A slot that was not copied from the slot bound
  /// before it gives the entities whose `Attachment` changed after that
  /// slot's frame. Without a slot bound before every live entity counts.
  void applyAttachments(AgentWorld world, SnapshotChanges changes) {
    final t = store.tables, r = store.reader;
    if (t == null || r == null || !_attachFresh) return;
    _attachFresh = false;
    final a = t.attachment;
    final locs = _locs..clear();
    final removed = _removed..clear();
    if (store.continuous) {
      final log = a.track.log;
      for (var i = 0; i < a.track.length; i++) {
        _attachmentOf(world, a, log[i]);
      }
    } else {
      final since = store.boundBefore;
      for (var id = 1; id < r.highWater; id++) {
        if (!r.isAlive(id) || since >= 0 && a.version(id) <= since) continue;
        _attachmentOf(world, a, id);
      }
    }
    if (locs.isEmpty && removed.isEmpty) return;
    world.applyDelta(_attachmentsDelta());
    for (final k in locs.keys) {
      changes.addLocated(k);
    }
    for (final k in removed) {
      changes.addLocated(k);
    }
    changes.locationsAt = world.locationVersion;
  }

  final _locs = <String, LocationInfo?>{};
  final _removed = <String>[];

  /// Notes the record of entity [id] where it differs from [world]'s.
  void _attachmentOf(AgentWorld world, AttachmentTable a, int id) {
    final name = id < store.names.length ? store.names[id] : null;
    if (name == null) return;
    if (!a.located(id)) {
      if (world.recorded(name)) _removed.add(name);
      return;
    }
    final li = a.placed(id) ? _locationAt(a, id) : null;
    if (world.recorded(name) && world.recordedLocation(name) == li) return;
    _locs[name] = li;
  }

  // alloc-cold: a frame whose attachments changed
  WorldDelta _attachmentsDelta() =>
      WorldDelta(locations: Map.of(_locs), removedLocations: List.of(_removed));

  // alloc-cold: a changed attachment's location
  LocationInfo _locationAt(AttachmentTable a, int id) => LocationInfo(
    store.strings[a.agent(id)],
    store.strings[a.node(id)],
    [for (var k = 0; k < 4; k++) a.rotation(id, k)],
    [for (var k = 0; k < 3; k++) a.translation(id, k)],
  );

  /// Set while the slot bound last was not marked yet.
  bool _fresh = false;

  /// Keeps the poses that are not over a skeleton from a snapshot's maps.
  void notePoses(Map<String, Map<String, JointValue>?> poses) {
    if (poses.isEmpty) return;
    poses.forEach(_noteOne_);
  }

  void _noteOne(String key, Map<String, JointValue>? pose) {
    final name = lowerName(key);
    if (pose == null) {
      _other.remove(name);
    } else {
      _other[name] = pose;
    }
  }

  late final _noteOne_ = _noteOne;

  /// Writes the world matrix of [agent] (any spelling) into [out], as the sim
  /// made it into its entity's `Placement` of the bound slot. Returns false
  /// when the name has no live entity there.
  bool worldInto(String agent, Matrix4 out) {
    final id = store.liveIdOfKey(slice.agentKey(agent));
    if (id < 0) return false;
    final p = store.tables!.placement, m = out.storage;
    for (var k = 0; k < 16; k++) {
      m[k] = p.world(id, k);
    }
    return true;
  }

  /// The session's camera in the bound slot, null without one or without a
  /// bound slot. The view is made again only when the component changed.
  CameraView? camera() {
    final t = store.tables, r = store.reader;
    if (t == null || r == null || r.slot < 0) return null;
    final c = t.camera, at = c.version(0);
    if (_cameraOf == store.attaches && _cameraAt == at) return _camera;
    _cameraOf = store.attaches;
    _cameraAt = at;
    final agent = c.agent(0);
    return _camera = agent == 0
        ? null
        : _newCamera(store.strings[agent], c.fov(0), c.near(0), c.far(0));
  }

  CameraView? _camera;
  int _cameraOf = -1, _cameraAt = -1;

  // alloc-cold: a frame whose camera changed
  static CameraView _newCamera(
    String agent,
    double fov,
    double near,
    double far,
  ) => CameraView(agent, fov, near: near, far: far);

  /// Adds the agents whose anchor, world or pose the slot bound last changed
  /// to [changes], once. A slot that was not copied from the slot bound
  /// before it, as after a slot that did not arrive, gives the agents whose
  /// components changed after that slot's frame by their versions. Without
  /// a slot bound before in the same store every agent changed.
  void mark(SnapshotChanges changes) {
    final t = store.tables;
    if (t == null || !_fresh) return;
    _fresh = false;
    if (!store.continuous) {
      final since = store.boundBefore;
      if (since < 0) {
        changes.every();
        return;
      }
      _markSince(t, since, changes);
      return;
    }
    _markLog(t.anchor.track.log, t.anchor.track.length, changes);
    _markLog(t.placement.track.log, t.placement.track.length, changes);
    _markLog(t.pose.track.log, t.pose.track.length, changes);
  }

  void _markSince(SimTables t, int since, SnapshotChanges changes) {
    final r = store.reader!;
    final anchor = t.anchor, placement = t.placement, pose = t.pose;
    for (var id = 1; id < r.highWater; id++) {
      if (!r.isAlive(id)) continue;
      if (anchor.version(id) > since ||
          placement.version(id) > since ||
          pose.version(id) > since) {
        changes.addEntity(id);
      }
    }
  }

  void _markLog(Uint32List log, int n, SnapshotChanges changes) {
    for (var i = 0; i < n; i++) {
      changes.addEntity(log[i]);
    }
  }

  /// The world pose of [agent] in the bound slot. It is a [StorePose] over a
  /// skeleton or the snapshot's map of a pose that is not over one, and null
  /// without a pose.
  Map<String, JointValue>? poseOf(String agent) {
    final id = store.liveIdOfKey(slice.agentKey(agent));
    if (id < 0) return null;
    final t = store.tables!.pose;
    final skeleton = t.skeleton(id);
    if (skeleton >= 0) return _poseAt(t, id, skeleton);
    if (skeleton == -2) return _other[store.names[id]];
    return null;
  }

  late final poseOf_ = poseOf;

  StorePose _poseAt(PoseTable t, int id, int skeleton) {
    if (_posesOf != store.attaches) {
      _posesOf = store.attaches;
      _poses.clear();
    }
    if (_poses.length <= id) _grow(id);
    final p = _poses[id] ??= _newPose(t, id);
    if (p.skeleton != skeleton) {
      p
        ..skeleton = skeleton
        ..poseKeys =
            store.skeletons.keysOf(skeleton) ??
            (throw StateError(
              'The sim store holds a pose of skeleton $skeleton, whose joint '
              'names its tables did not send.',
            ));
    }
    return p;
  }

  // alloc-cold: an entity's first pose in a store
  StorePose _newPose(PoseTable t, int id) => StorePose(t, id);

  // alloc-cold: a higher entity than any before
  void _grow(int id) {
    while (_poses.length <= id) {
      _poses.add(null);
    }
  }
}

/// The anchors of a replica world from the sim's store. The anchor of a live
/// name is its entity's `Anchor` in the bound slot, read in place or into a
/// value kept per entity. A replica sets no anchors.
final class StoreNodes implements AgentNodesInPlace {
  StoreNodes(this.store, this.slice);

  final SimStoreReader store;

  /// The reader of the sim's property store that binds the same frames,
  /// whose sets the build reads in place.
  PropsReader? props;

  /// The replica's slice, whose agent keys find the entities.
  final SliceIndex slice;
  final _values = <JointValue?>[];

  @override
  JointValue? anchor(String agent) {
    final id = store.liveIdOfKey(slice.agentKey(agent));
    if (id < 0) return null;
    while (_values.length <= id) {
      // alloc: a higher entity than any before
      _values.add(null);
    }
    // alloc: an entity's first anchor read
    final v = _values[id] ??= JointValue(Quaternion.identity(), Vector3.zero());
    _read(id, v.rotation, v.translation);
    return v;
  }

  @override
  bool anchorInto(String agent, Quaternion q, Vector3 t) {
    final id = store.liveIdOfKey(slice.agentKey(agent));
    if (id < 0) return false;
    _read(id, q, t);
    return true;
  }

  void _read(int id, Quaternion q, Vector3 t) {
    final a = store.tables!.anchor;
    t.setValues(a.local(id, 0), a.local(id, 1), a.local(id, 2));
    q.setValues(a.local(id, 3), a.local(id, 4), a.local(id, 5), a.local(id, 6));
  }

  @override
  void setAnchor(String agent, JointValue value) => _readOnly(agent);

  @override
  void setAnchorParts(String agent, Quaternion q, Vector3 t) =>
      _readOnly(agent);
}

// alloc-cold: the error of a write into the store's anchors
Never _readOnly(String agent) => throw StateError(
  'The replica set the anchor of $agent, which it reads from the sim store. '
  'Only the sim moves agents.',
);

/// One entity's world pose in the bound slot of the sim's store, read where
/// it is asked for. Each joint in its skeleton's order holds the rotation x,
/// y, z, w and the translation x, y, z. Read-only. Each read of a joint as a
/// value makes a new [JointValue].
final class StorePose extends MapBase<String, JointValue>
    implements PoseReader {
  StorePose(this._t, this.id);

  final PoseTable _t;

  /// The entity.
  final int id;

  /// The sim's id of the skeleton and its joint names, one object per
  /// skeleton.
  int skeleton = -1;
  PoseKeys? poseKeys;

  PoseKeys get _k => poseKeys!;

  /// The pool of the bound slot that holds the floats from [offset] on.
  Float32List get data => _t.jointsData;
  int get offset => _t.jointsOffset(id);

  /// The floats of the pose, seven a joint.
  int get floats => _t.jointsLength(id) * 7;

  JointValue _at(int i) {
    final o = offset + i * 7, d = data;
    return JointValue(
      Quaternion(d[o], d[o + 1], d[o + 2], d[o + 3]),
      Vector3(d[o + 4], d[o + 5], d[o + 6]),
    );
  }

  @override
  bool readJoint(String name, Quaternion q, Vector3 t) {
    final i = _k.indexOf(name);
    if (i == null) return false;
    readSlot(i, q, t);
    return true;
  }

  @override
  Object? get layout => poseKeys;

  @override
  int? slotOf(String name) => _k.indexOf(name);

  @override
  void readSlot(int slot, Quaternion q, Vector3 t) {
    final o = offset + slot * 7, d = data;
    q.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
    t.setValues(d[o + 4], d[o + 5], d[o + 6]);
  }

  @override
  JointValue? operator [](Object? key) {
    if (key is! String) return null;
    final i = _k.indexOf(key);
    return i == null ? null : _at(i);
  }

  @override
  bool containsKey(Object? key) => key is String && _k.indexOf(key) != null;

  @override
  Iterable<String> get keys => _k.names;

  @override
  int get length => _t.jointsLength(id);

  @override
  bool get isEmpty => length == 0;

  @override
  bool get isNotEmpty => length != 0;

  @override
  Iterable<JointValue> get values => [for (var i = 0; i < length; i++) _at(i)];

  @override
  void forEach(void Function(String key, JointValue value) action) {
    final names = _k.names;
    for (var i = 0; i < length; i++) {
      action(names[i], _at(i));
    }
  }

  @override
  void operator []=(String key, JointValue value) =>
      throw UnsupportedError('a pose of the sim store is read-only');

  @override
  JointValue? remove(Object? key) =>
      throw UnsupportedError('a pose of the sim store is read-only');

  @override
  void clear() =>
      throw UnsupportedError('a pose of the sim store is read-only');
}
