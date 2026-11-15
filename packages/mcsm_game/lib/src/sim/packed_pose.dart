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
import 'package:vector_math/vector_math.dart';

import 'pose_store.dart';

/// A skeleton's joint names in order and their index.
final class PoseKeys {
  PoseKeys(this.names) : _index = {for (final (i, n) in names.indexed) n: i};
  final List<String> names;
  final Map<String, int> _index;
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
    : address = 0,
      floats = data.length,
      _view = data;

  /// A pose in a [PoseStore] block: [address] and [floats] cross the
  /// boundary as ints; [data] is a view of the block, valid until the UI
  /// releases the frame that replaced this pose.
  PackedPose.at(this.skeleton, this.address, this.floats);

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
  final int address;

  /// Floats in the pose (7 a joint).
  final int floats;

  /// The floats: the owned list, or a view of the block (made where it is
  /// read; a view isn't made on the sim before the pose is sent).
  Float32List get data =>
      _view ??= Pointer<Float>.fromAddress(address).asTypedList(floats);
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
  final _frame =
      Map<Map<String, JointValue>, Map<String, JointValue>>.identity();

  /// [pose] for the wire: packed when the engine made it over a skeleton,
  /// a shared empty map when empty, else itself.
  Map<String, JointValue> pack(Map<String, JointValue> pose) =>
      _frame[pose] ??= switch (poseJoints(pose)) {
        (final sk, final joints) => _packed(_ids[sk] ??= _register(sk), joints),
        _ when pose.isEmpty => const <String, JointValue>{},
        _ => pose,
      };

  PackedPose _packed(int skeleton, List<JointValue> joints) {
    final st = store;
    if (st == null) return PackedPose.of(skeleton, joints);
    final (address, floats) = st.write(joints);
    return PackedPose.at(skeleton, address, floats);
  }

  int _register(SkeletonData sk) {
    final id = _ids.length;
    _new.add((id, sk.names));
    return id;
  }

  /// [s] for the player: its poses packed, its mover's parts, nothing else
  /// (the player's binding reads the poses and whether a chore moves the
  /// agent; the properties reach it through the property delta, so a send
  /// copied every agent's property maps for no reader; perf).
  AgentState state(AgentState s) {
    final pose = pack(s.pose);
    final absolute = pack(s.absolutePose);
    return AgentState.of(
      pose,
      const {},
      s.mover,
      s.moverWeight,
      s.moverAdditive,
      absolute,
      const {},
      null,
      0,
      null,
      0,
      null,
    );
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
}
