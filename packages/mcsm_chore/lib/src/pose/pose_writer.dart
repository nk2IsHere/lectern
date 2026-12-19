import 'dart:typed_data';

import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart' show JointValue;
import 'pose_assets.dart';
import 'pose_ops.dart';

/// [x] as a record word. AOT compiles int.toDouble() as a call that boxes
/// its result in Dart 3.13. A sum with 0.0 converts in registers.
@pragma('vm:prefer-inline')
double _word(int x) => x + 0.0;

/// The reasons that [PoseOps.routed] gives for records that the next frame
/// writes again: none noted yet, a walk marked dynamic, a change of a
/// binding's routing bits and a change of the chores that drive the agent.
const unroutedNone = -1, unroutedDynamic = -2;
const unroutedByBinding = -3, unroutedByTree = -4;

/// One agent's records of a frame as the chore engine's control writes them,
/// kept from frame to frame. The pose store copies them into the agent's
/// `Binding` before a run.
final class PoseOps {
  PoseOps(this.assets);

  /// The asset tables that the records' rows are of.
  final PoseAssets assets;

  /// The records of [opWords] words each and their count.
  var ops = Float64List(opWords * 64);
  int count = 0;

  /// The literal values of eight floats each and their count.
  var values = Float32List(8 * 16);
  int valueCount = 0;

  /// The layers and hints given out.
  int layers = 0, hints = 0;

  /// The frame of the pose store that these records are of.
  int frame = -1;

  /// The routing version that the records before the finish were written
  /// for, or below 0 when the next frame writes them again, by the reason
  /// that [unroutedDynamic] and the others give. The walk of a frame
  /// that keeps them leaves the agent out and [reused] is set.
  int routed = unroutedNone;
  bool reused = false;

  /// Set when the walk wrote values of this frame that no clock holds and no
  /// patch writes again. No kind of record has such values now.
  bool dynamic = false;

  /// Set when the walk posted a look-at's private node. A frame that keeps
  /// the records walks the agent's look-ats again for their values.
  bool privateLooks = false;

  /// The patches of the records, each a word that the engine writes again
  /// from [patchFrom] in a frame that keeps them, or a condition under which
  /// they hold, of [patchKind] with [patchFactor]. [patchWith] is a second
  /// source where a kind reads one. The records of a clip layer and of a
  /// held `SkeletonPoseValue` keep their order and change only in these
  /// words while the conditions hold.
  // alloc: once per agent's records
  final patchFrom = KeptList<Object>();
  // alloc: once per agent's records
  final patchWith = KeptList<Object?>();
  // alloc: once per agent's records
  var patchWord = Int32List(16);
  // alloc: once per agent's records
  var patchKind = Int32List(16);
  // alloc: once per agent's records
  var patchFactor = Float64List(16);
  int routedPatches = 0;

  /// The first word of the last record written.
  int get lastRecord => (count - 1) * opWords;

  /// Adds a patch of [kind] at [word] of the records, -1 for a condition.
  void addPatch(Object from, Object? other, int word, int kind, double f) {
    final n = patchFrom.length;
    if (n == patchWord.length) _growPatches();
    patchFrom.add(from);
    patchWith.add(other);
    patchWord[n] = word;
    patchKind[n] = kind;
    patchFactor[n] = f;
  }

  void _growPatches() {
    final n = patchWord.length * 2;
    // alloc: an agent with more patches than any before
    patchWord = Int32List(n)..setAll(0, patchWord);
    // alloc: an agent with more patches than any before
    patchKind = Int32List(n)..setAll(0, patchKind);
    // alloc: an agent with more patches than any before
    patchFactor = Float64List(n)..setAll(0, patchFactor);
  }

  /// With the routing check, the records and values that the frame would
  /// have kept, which its walk's must equal, and their counts. -1 for none.
  Float64List? checkOps;
  Float32List? checkValues;
  int checkCount = -1, checkValueCount = 0;

  /// Copies the records and values that [keep] would keep into [checkOps]
  /// and [checkValues] and returns the records.
  // alloc-cold: the routing check
  Float64List holdForCheck() {
    final n = routedCount * opWords;
    final c = checkOps;
    final held = c != null && c.length >= n ? c : Float64List(n);
    checkOps = held..setRange(0, n, ops);
    checkCount = routedCount;
    final m = routedValues * 8;
    final v = checkValues;
    // alloc: the routing check's copy, grown to the most values held
    checkValues = (v != null && v.length >= m ? v : Float32List(m))
      ..setRange(0, m, values);
    checkValueCount = routedValues;
    return held;
  }

  /// Whether the records and values before the finish equal those of
  /// [holdForCheck].
  // alloc-cold: the routing check
  bool matchesCheck() {
    final c = checkOps!, cv = checkValues!;
    if (checkCount != count || checkValueCount != valueCount) return false;
    for (var i = 0; i < count * opWords; i++) {
      final a = c[i], b = ops[i];
      if (a != b && !(a.isNaN && b.isNaN)) return false;
    }
    for (var i = 0; i < valueCount * 8; i++) {
      final a = cv[i], b = values[i];
      if (a != b && !(a.isNaN && b.isNaN)) return false;
    }
    return true;
  }

  /// The count of the records, values, layers and hints before the frame's
  /// first finish, the agent's layer and the frame that they were noted in.
  int routedCount = 0, routedValues = 0, routedLayers = 0, routedHints = 0;
  int agentLayer = -1, routedFrame = -1;

  /// The records of each finish, in their order.
  final _finishes = Int32List(8);
  int _finishCount = 0;

  /// Empties the records for [frame].
  void reset(int frame) {
    this.frame = frame;
    count = valueCount = layers = hints = _finishCount = 0;
    _lookFirst = _lookCount = 0;
    reused = false;
    dynamic = false;
    privateLooks = false;
    routed = unroutedNone;
    patchFrom.length = 0;
    patchWith.length = 0;
  }

  /// Keeps the records before the last frame's first finish for [frame].
  void keep(int frame) {
    this.frame = frame;
    count = routedCount;
    valueCount = routedValues;
    layers = routedLayers;
    hints = routedHints;
    _finishCount = 0;
    _lookFirst = _lookCount = 0;
    reused = true;
    patchFrom.length = routedPatches;
    patchWith.length = routedPatches;
  }

  /// Notes the records written so far as this frame's routing for version
  /// [version] over [layer], the agent's layer, once a frame. A dynamic
  /// agent's records are not kept.
  void noteRouted(int version, int layer) {
    if (routedFrame == frame) return;
    routedFrame = frame;
    if (reused) return;
    routedCount = count;
    routedValues = valueCount;
    routedLayers = layers;
    routedHints = hints;
    routedPatches = patchFrom.length;
    agentLayer = layer;
    routed = dynamic ? unroutedDynamic : version;
  }

  /// A new layer.
  int newLayer() => layers++;

  @pragma('vm:prefer-inline')
  int _record() {
    final at = count * opWords;
    if (at + opWords > ops.length) _growOps();
    count++;
    return at;
  }

  // alloc: an agent with more records than any before
  void _growOps() => ops = Float64List(ops.length * 2)..setAll(0, ops);

  @pragma('vm:prefer-inline')
  int _value() {
    final at = valueCount * 8;
    if (at + 8 > values.length) _growValues();
    valueCount++;
    return at ~/ 8;
  }

  // alloc: an agent with more literal values than any before
  void _growValues() =>
      values = Float32List(values.length * 2)..setAll(0, values);

  /// Samples plan [plan] of [joints] joints at [time] into [layer], with the
  /// identity entries of an additive mask when [maskIdentity] holds.
  // The methods' names are their own and their parameters positional. AOT
  // passes the doubles of a method boxed when the method has named
  // parameters or a selector that a dynamic call shares.
  /// With [clock], a binding's clock entity, the sample takes the
  /// binding's time, weight and additive mix from the store when it runs.
  void writeSample(
    int layer,
    int plan,
    int joints,
    double time,
    double weight,
    int priority,
    double additiveMix,
    bool maskIdentity,
    int clock,
  ) {
    final o = _record(), d = ops;
    d[o] = opSample;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(plan);
    d[o + 3] = clock < 0 ? time : _word(clock);
    d[o + 4] = clock < 0 ? weight : 0;
    d[o + 5] = _word(priority);
    d[o + 6] = clock < 0 ? additiveMix : 0;
    d[o + 7] = _word(hints * 4 + (maskIdentity ? 0 : 1) + (clock < 0 ? 0 : 2));
    hints += 2 * joints;
  }

  /// Adds rotation [q] and translation [t] to joint [joint] of [layer].
  void writeEntry(
    int layer,
    int joint,
    Quaternion q,
    Vector3 t,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
    double maskWeight,
  ) {
    final v = _put(q.storage, t.storage, 0);
    final o = _record(), d = ops;
    d[o] = opEntry;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(joint);
    d[o + 3] = _word(v * 2 + (additive ? 1 : 0));
    d[o + 4] = weight;
    d[o + 5] = _word(priority);
    d[o + 6] = additiveMix;
    d[o + 7] = maskWeight;
  }

  int _put(Float32List q, Float32List t, double last) {
    final v = _value(), w = values, o = v * 8;
    w[o] = q[0];
    w[o + 1] = q[1];
    w[o + 2] = q[2];
    w[o + 3] = q[3];
    w[o + 4] = t[0];
    w[o + 5] = t[1];
    w[o + 6] = t[2];
    w[o + 7] = last;
    return v;
  }

  /// Mixes [child] into [parent] at [priority] under the mask of row [mask],
  /// -1 for none.
  /// With [clock], a binding's clock entity, the merge takes the binding's
  /// additive mix and weight as [additiveMix] and [maskScale] when it runs.
  void writeMerge(
    int parent,
    int child,
    int mask,
    double additiveMix,
    int priority,
    double maskScale,
    int clock,
  ) {
    final o = _record(), d = ops;
    d[o] = opMerge;
    d[o + 1] = _word(parent);
    d[o + 2] = _word(child);
    d[o + 3] = _word(mask);
    d[o + 4] = clock < 0 ? additiveMix : 0;
    d[o + 5] = _word(priority);
    d[o + 6] = clock < 0 ? maskScale : 0;
    d[o + 7] = _word(clock + 1);
  }

  void writeCovered(int child) {
    final o = _record(), d = ops;
    d[o] = opCovered;
    d[o + 1] = _word(child);
    d.fillRange(o + 2, o + opWords, 0);
  }

  /// With [clock], a binding's clock entity, the cover takes the binding's
  /// additive mix and weight when it runs.
  void writeCover(
    int layer,
    int mask,
    double additiveMix,
    double weight,
    int priority,
    int clock,
  ) {
    final o = _record(), d = ops;
    d[o] = opCover;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(mask);
    d[o + 3] = clock < 0 ? additiveMix : 0;
    d[o + 4] = clock < 0 ? weight : 0;
    d[o + 5] = _word(priority);
    d[o + 6] = _word(clock + 1);
    d[o + 7] = 0;
  }

  void writeBlend(int layer, double weight, int priority) {
    final o = _record(), d = ops;
    d[o] = opBlend;
    d[o + 1] = _word(layer);
    d[o + 2] = 0;
    d[o + 3] = 0;
    d[o + 4] = weight;
    d[o + 5] = _word(priority);
    d[o + 6] = 0;
    d[o + 7] = 0;
  }

  void writeBlendEntry(int plan, int joints, double time, double weight) {
    final o = _record(), d = ops;
    d[o] = opBlendEntry;
    d[o + 1] = 0;
    d[o + 2] = _word(plan);
    d[o + 3] = time;
    d[o + 4] = weight;
    d[o + 5] = 0;
    d[o + 6] = 0;
    d[o + 7] = _word(hints * 4);
    hints += 2 * joints;
  }

  void writeBlendEnd(int layer) {
    final o = _record(), d = ops;
    d[o] = opBlendEnd;
    d[o + 1] = _word(layer);
    d.fillRange(o + 2, o + opWords, 0);
  }

  /// A private look node's value [p] for host joint [joint], applied by the
  /// next [finish].
  void writeLook(int joint, JointValue p) {
    _lookFirst = _lookCount == 0 ? valueCount : _lookFirst;
    _put(p.rotation.storage, p.translation.storage, _word(joint));
    _lookCount++;
  }

  int _lookFirst = 0, _lookCount = 0;

  /// Finishes [layer], -1 for none, into pose range [posed] and absolute
  /// range [absolute] with the looks since the last [writeFinish].
  void writeFinish(
    int layer,
    int posed,
    int absolute,
    int lastPosed,
    int lastAbsolute,
    int flags,
    int mesh,
  ) {
    final o = _record(), d = ops;
    d[o] = opFinish;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(posed);
    d[o + 3] = _word(absolute);
    d[o + 4] = _word(lastPosed);
    d[o + 5] = _word(lastAbsolute);
    d[o + 6] = _word(flags + 8 * (mesh + 1));
    d[o + 7] = _word(_lookFirst * 65536 + _lookCount);
    _lookFirst = _lookCount = 0;
    if (_finishCount < _finishes.length) _finishes[_finishCount++] = o;
  }

  /// Marks every finish written so far to be left out of the next run.
  void skipFinishes() {
    for (var i = 0; i < _finishCount; i++) {
      final o = _finishes[i];
      final f = ops[o + 6].toInt();
      if (f & finishSkip == 0) ops[o + 6] = _word(f + finishSkip);
    }
  }
}
