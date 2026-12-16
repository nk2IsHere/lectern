import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart' show JointValue;
import 'pose_assets.dart';
import 'pose_ops.dart';

/// [x] as a record word. AOT compiles int.toDouble() as a call that boxes
/// its result in Dart 3.13. A sum with 0.0 converts in registers.
@pragma('vm:prefer-inline')
double _word(int x) => x + 0.0;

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

  /// The records of each finish, in their order.
  final _finishes = Int32List(8);
  int _finishCount = 0;

  /// Empties the records for [frame].
  void reset(int frame) {
    this.frame = frame;
    count = valueCount = layers = hints = _finishCount = 0;
    _lookFirst = _lookCount = 0;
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
  void writeSample(
    int layer,
    int plan,
    int joints,
    double time,
    double weight,
    int priority,
    double additiveMix,
    bool maskIdentity,
  ) {
    final o = _record(), d = ops;
    d[o] = opSample;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(plan);
    d[o + 3] = time;
    d[o + 4] = weight;
    d[o + 5] = _word(priority);
    d[o + 6] = additiveMix;
    d[o + 7] = _word(hints * 2 + (maskIdentity ? 0 : 1));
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
  void writeMerge(
    int parent,
    int child,
    int mask,
    double additiveMix,
    int priority,
    double maskScale,
  ) {
    final o = _record(), d = ops;
    d[o] = opMerge;
    d[o + 1] = _word(parent);
    d[o + 2] = _word(child);
    d[o + 3] = _word(mask);
    d[o + 4] = additiveMix;
    d[o + 5] = _word(priority);
    d[o + 6] = maskScale;
    d[o + 7] = 0;
  }

  void writeCovered(int child) {
    final o = _record(), d = ops;
    d[o] = opCovered;
    d[o + 1] = _word(child);
    d.fillRange(o + 2, o + opWords, 0);
  }

  void writeCover(
    int layer,
    int mask,
    double additiveMix,
    double weight,
    int priority,
  ) {
    final o = _record(), d = ops;
    d[o] = opCover;
    d[o + 1] = _word(layer);
    d[o + 2] = _word(mask);
    d[o + 3] = additiveMix;
    d[o + 4] = weight;
    d[o + 5] = _word(priority);
    d[o + 6] = 0;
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
    d[o + 7] = _word(hints * 2);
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
