// Poses as they cross the sim/UI isolate boundary (perf: GC). The chore
// engine's pose is a map over its skeleton (names, rest values, ops) and a
// list of joint values, five objects a joint; sending it copied all of that
// every frame, and the UI kept the copy for a frame, so most of it lived
// through a young collection. A packed pose is one Float32List (the values
// are float32 already: vector_math's storage) and a skeleton id; the
// replica binds it to that skeleton's joint names, sent once.
import 'dart:collection';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show PoseReader;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import 'pose_store.dart';

/// A skeleton's joint names in order and their index.
final class PoseKeys {
  PoseKeys(this.names) : _index = {for (final (i, n) in names.indexed) n: i};
  final List<String> names;
  final Map<String, int> _index;

  /// The index of joint [name], or null when the skeleton lacks it.
  int? indexOf(String name) => _index[name];
}

/// A pose of a skeleton with unique joint names, flat: per joint (in the
/// skeleton's order) rotation x, y, z, w and translation x, y, z. Read-only;
/// each read makes a new [JointValue] (equal to the engine's, bit for bit).
/// It crosses the boundary unbound ([skeleton] is the sim's id) and is bound
/// on the replica ([bind]) before anything reads it.
final class PackedPose extends MapBase<String, JointValue>
    implements PoseReader {
  /// A pose over its own list.
  PackedPose(this.skeleton, Float32List data)
    : _address = 0,
      _floats = data.length,
      _view = data;

  /// A pose in a [PoseStore] block: [address] and [floats] cross the
  /// boundary as ints; [data] is a view of the block, valid until the UI
  /// releases the frame that replaced this pose.
  PackedPose.at(this.skeleton, this._address, this._floats);

  /// Packs [joints] (an engine pose's values) for skeleton [skeleton].
  factory PackedPose.of(int skeleton, List<JointValue> joints) {
    final d = Float32List(joints.length * 7);
    for (var i = 0, o = 0; i < joints.length; i++, o += 7) {
      final q = joints[i].rotation.storage, t = joints[i].translation.storage;
      d
        ..[o] = q[0]
        ..[o + 1] = q[1]
        ..[o + 2] = q[2]
        ..[o + 3] = q[3]
        ..[o + 4] = t[0]
        ..[o + 5] = t[1]
        ..[o + 6] = t[2];
    }
    return PackedPose(skeleton, d);
  }

  final int skeleton;

  /// The [PoseStore] block's address (0: the pose owns its list).
  int get address => _address;
  int _address;

  /// Floats in the pose (7 a joint).
  int get floats => _floats;
  int _floats;

  /// Moves a reader's kept pose to this frame's block ([PoseRecordReader]):
  /// its view made again, [version] moved.
  void moveTo(int address, int floats) {
    _address = address;
    _floats = floats;
    _view = null;
    version++;
  }

  /// Moves whenever [moveTo] does: a reader that keeps something per pose
  /// object checks it.
  int version = 0;

  /// The floats: the owned list, or a view of the block (made where it is
  /// read; a view isn't made on the sim before the pose is sent). A block's
  /// view is over its whole capacity and kept per address in the isolate
  /// that reads it, so a pose that moves blocks makes none (perf: a pointer
  /// and a view per moved pose a frame); [floats] says how much is the pose.
  Float32List get data => _view ??= _blockView(address, floats);
  Float32List? _view;

  /// Whether the floats live in a [PoseStore] block.
  bool get native => address != 0;

  PoseKeys? _keys;

  void bind(PoseKeys keys) => _keys = keys;
  bool get bound => _keys != null;

  /// The skeleton's joint names this pose is bound to (null: unbound). One
  /// object per skeleton, so a reader can key per-joint tables by it.
  PoseKeys? get poseKeys => _keys;

  PoseKeys get _k => _keys ?? (throw StateError('an unbound packed pose'));

  JointValue _at(int i) {
    final o = i * 7, d = data;
    return JointValue(
      Quaternion(d[o], d[o + 1], d[o + 2], d[o + 3]),
      Vector3(d[o + 4], d[o + 5], d[o + 6]),
    );
  }

  @override
  bool readJoint(String name, Quaternion q, Vector3 t) {
    final i = _k._index[name];
    if (i == null) return false;
    final o = i * 7, d = data;
    q.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
    t.setValues(d[o + 4], d[o + 5], d[o + 6]);
    return true;
  }

  @override
  Object? get layout => _keys;

  @override
  int? slotOf(String name) => _k._index[name];

  @override
  void readSlot(int slot, Quaternion q, Vector3 t) {
    final o = slot * 7, d = data;
    q.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
    t.setValues(d[o + 4], d[o + 5], d[o + 6]);
  }

  @override
  JointValue? operator [](Object? key) {
    if (key is! String) return null;
    final i = _k._index[key];
    return i == null ? null : _at(i);
  }

  @override
  bool containsKey(Object? key) => key is String && _k._index[key] != null;

  @override
  Iterable<String> get keys => _k.names;

  @override
  Iterable<JointValue> get values => [for (var i = 0; i < length; i++) _at(i)];

  @override
  int get length => floats ~/ 7;

  @override
  bool get isEmpty => floats == 0;

  @override
  bool get isNotEmpty => floats != 0;

  @override
  Iterable<MapEntry<String, JointValue>> get entries => [
    for (var i = 0; i < length; i++) MapEntry(_k.names[i], _at(i)),
  ];

  @override
  void forEach(void Function(String key, JointValue value) action) {
    final names = _k.names;
    for (var i = 0; i < length; i++) {
      action(names[i], _at(i));
    }
  }

  @override
  void operator []=(String key, JointValue value) =>
      throw UnsupportedError('a packed pose is read-only');

  @override
  JointValue? remove(Object? key) =>
      throw UnsupportedError('a packed pose is read-only');

  @override
  void clear() => throw UnsupportedError('a packed pose is read-only');
}

/// The sim side: packs each frame's poses, numbering skeletons as it meets
/// them (their names go to the replica once, [takeNewSkeletons]).
final class PosePacker {
  /// [store]: poses go into its blocks (zero-copy); null: each into a list
  /// of its own.
  PosePacker({this.store});

  final PoseStore? store;
  final _ids = Map<SkeletonData, int>.identity();
  final _new = <(int, List<String>)>[];

  /// This frame's packed form of each pose map (a state's pose and the
  /// world's are one map: one packed pose).
  /// Kept: a map's `clear()` drops its tables (perf: grown again from
  /// empty each frame).
  final _frame =
      KeptMap<Map<String, JointValue>, Map<String, JointValue>>.identity();

  /// [pose] for the wire: packed when the engine made it over a skeleton,
  /// a shared empty map when empty, else itself.
  Map<String, JointValue> pack(Map<String, JointValue> pose) =>
      _frame[pose] ??= _packOf(pose);

  // Without poseJoints' record (perf: one per pose a frame).
  Map<String, JointValue> _packOf(Map<String, JointValue> pose) {
    final sk = poseSkeleton(pose);
    if (sk != null) {
      return _packed(_ids[sk] ??= _register(sk), poseValues(pose)!);
    }
    return pose.isEmpty ? const <String, JointValue>{} : pose;
  }

  PackedPose _packed(int skeleton, List<JointValue> joints) {
    final st = store;
    if (st == null) return PackedPose.of(skeleton, joints);
    final (address, floats) = st.write(joints);
    return PackedPose.at(skeleton, address, floats);
  }

  /// [pose] into [store]'s blocks for a record ([PoseRecords]): its
  /// skeleton's id, its block's address and floats in [lastAddress] and
  /// [lastFloats]; −1 when it is not over a skeleton (perf: a pose object
  /// and a record per pose a frame).
  int packToStore(Map<String, JointValue> pose) {
    final sk = poseSkeleton(pose);
    if (sk == null) return -1;
    final values = poseValues(pose)!;
    lastAddress = store!.writeAddress(values);
    lastFloats = values.length * poseFloatsPerJoint;
    return _ids[sk] ??= _register(sk);
  }

  int lastAddress = 0, lastFloats = 0;

  /// The id of [sk], numbered now when it is new. Its joint names go with
  /// the next [takeNewSkeletons].
  int skeletonId(SkeletonData sk) => _ids[sk] ??= _register(sk);

  int _register(SkeletonData sk) {
    final id = _ids.length;
    _new.add((id, sk.names));
    return id;
  }

  /// Skeletons met since the last call: id and joint names.
  List<(int, List<String>)> takeNewSkeletons() {
    final out = [..._new];
    _new.clear();
    return out;
  }

  /// The frame is sent: its packed forms are dropped.
  void endFrame() => _frame.clear();
}

/// The replica side: binds packed poses to their skeletons' names.
final class PoseBinder {
  final _keys = <PoseKeys?>[];

  void addSkeletons(List<(int, List<String>)> skeletons) {
    for (final (id, names) in skeletons) {
      while (_keys.length <= id) {
        _keys.add(null);
      }
      _keys[id] = PoseKeys(names);
    }
  }

  void bind(Map<String, JointValue>? pose) {
    if (pose is PackedPose && !pose.bound) pose.bind(_keys[pose.skeleton]!);
  }

  /// The joint names of skeleton [id], or null before they arrived.
  PoseKeys? keysOf(int id) => id >= 0 && id < _keys.length ? _keys[id] : null;
}

/// A frame's packed poses as they cross ([WorldDelta.poseRecords]): per
/// pose its agent (lower-cased) in [agents] and four ints in [ints]:
/// skeleton (−1: the pose dropped), block address, floats, and whether it
/// is the agent's absolute pose.
final class PoseRecords {
  PoseRecords(this.agents, this.address);
  final List<String> agents;

  /// The ints' [PoseStore] block ([PoseStore.writeRecords]).
  final int address;

  /// The ints, read where the records arrive (valid until the UI releases
  /// the frame that replaced them).
  Int64List get ints => poseRecordInts(address, agents.length * 4);
}

/// The sim side: a frame's records gathered in scratch, copied once.
final class PoseRecordWriter {
  final _agents = KeptList<String>();
  var _ints = Int64List(64);

  void begin() => _agents.clear();

  void add(String agent, int skeleton, int address, int floats, bool absolute) {
    final n = _agents.length * 4;
    if (n + 4 > _ints.length) _ints = Int64List(n * 2 + 4)..setAll(0, _ints);
    _ints
      ..[n] = skeleton
      ..[n + 1] = address
      ..[n + 2] = floats
      ..[n + 3] = absolute ? 1 : 0;
    _agents.add(agent);
  }

  /// This frame's records ([frame]'s), their ints into [store], or null
  /// when none.
  PoseRecords? take(PoseStore store, int frame) => _agents.isEmpty
      ? null
      : PoseRecords(
          List.of(_agents, growable: false),
          store.writeRecords(_ints, _agents.length * 4, frame),
        );
}

/// The replica side: one packed pose per agent and kind, moved in place by
/// each frame's records, bound to its skeleton's names once.
final class PoseRecordReader {
  final _kept = <String, PackedPose>{}, _keptAbsolute = <String, PackedPose>{};

  /// The last read's poses and absolute poses (null: dropped), for
  /// [AgentWorld.applyPoses].
  final poses = KeptMap<String, Map<String, JointValue>?>();
  final absolutePoses = KeptMap<String, Map<String, JointValue>?>();

  void read(PoseRecords r, PoseBinder binder) {
    poses.clear();
    absolutePoses.clear();
    final ints = r.ints, agents = r.agents;
    for (var i = 0; i < agents.length; i++) {
      final agent = agents[i];
      final skeleton = ints[i * 4];
      final absolute = ints[i * 4 + 3] != 0;
      final kept = absolute ? _keptAbsolute : _kept;
      final out = absolute ? absolutePoses : poses;
      if (skeleton < 0) {
        kept.remove(agent);
        out[agent] = null;
        continue;
      }
      final address = ints[i * 4 + 1], floats = ints[i * 4 + 2];
      var p = kept[agent];
      if (p == null || p.skeleton != skeleton) {
        p = kept[agent] = PackedPose.at(skeleton, address, floats);
        binder.bind(p);
      } else {
        p.moveTo(address, floats);
      }
      out[agent] = p;
    }
  }
}

/// Each pose block's view by address, over the block's capacity
/// ([PoseStore]'s rounding): blocks are pooled, so the set stays small.
final _blockViews = <int, Float32List>{};

Float32List _blockView(int address, int floats) {
  final cap = poseBlockCapacity(floats);
  final had = _blockViews[address];
  if (had != null && had.length == cap) return had;
  // Idle blocks are freed and their addresses reused (PoseStore._freeIdle):
  // the views start over now and then.
  if (_blockViews.length > 16384) _blockViews.clear();
  return _blockViews[address] = Pointer<Float>.fromAddress(
    address,
  ).asTypedList(cap);
}
