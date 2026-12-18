// The records of an agent's values in the pose store's ValueMix.ops pool.
// Each record has eight float64 words. Word 0 holds the op in its low four
// bits and the flags above them. The doc of each op lists the other words.
import 'dart:typed_data';

import 'package:prismarine_kept/prismarine_kept.dart';

/// The words of one value record and of one output record.
const valueWords = 8;

/// Adds one value to a key slot of a layer. 1 layer, 2 slot, 3 the first
/// curve's row or the object's index, 4 time, 5 priority, 6 weight,
/// 7 additive mix. The weight is also the mask weight.
const valueOpValue = 1;

/// Mixes each key slot and each Mover mixer of a child layer into its
/// parent. 1 parent, 2 child, 3 priority, 4 outer additive mix, 5 mask scale
/// of the key slots, 6 the flags [mergeDropLocation], [mergeDropProps],
/// [mergeDropMover], [valueMergePath].
const valueOpMerge = 2;

/// Mixes each key slot and the Mover mixers of a layer into the agent's
/// `ValueOut`. 1 layer.
const valueOpFinish = 3;

/// Adds a literal joint value to a Mover mixer of a layer. 1 layer, 2 the
/// mixer, 3 the value's record in `ValueMix.vals`, 5 priority, 6 weight,
/// 7 additive mix. The weight is also the mask weight.
const valueOpJoint = 4;

/// The merge flags. The slots of `Scene: Location Info`, the key slots or
/// the Mover mixers stay out, or the child's path mixer enters the parent's
/// absolute one.
const mergeDropLocation = 1, mergeDropProps = 2, mergeDropMover = 4;
const valueMergePath = 8;

/// The flag of a finish or merge whose transient Mover mixer takes the
/// persistent entries above its own, `EngineRules.transientUnderPersistent`.
const mergeTransientUnder = 16;

/// The Mover's mixers, absolute for `absoluteNode` and clip movers, path for
/// walk paths, relative for `relativeNode` and transient for flag 0x100000.
const moverAbsolute = 0, moverPath = 1, moverRelative = 2, moverTransient = 3;

/// The output records of the Mover's mixers after the key slots. Per
/// absolute, relative and transient mixer a head holds the mixer, the flags
/// [outMain] and [outAdditive] and the coverage. The main and the additive
/// value follow it, the rotation x, y, z, w and the translation in words 1
/// to 7.
const moverRecords = 9;
const outMain = 1, outAdditive = 2;

/// The flag of an additive value.
const valueAdditive = 16;

/// The flag of a value of `Scene: Location Info`.
const valueLocationKey = 32;

/// The kinds of value, in bits 8 to 11 of word 0. A vector has its channel
/// count in bits 12 to 14.
const kindFloat = 1, kindVector = 2, kindStepped = 3, kindHandle = 4;
const kindLocation = 5;

/// The word 0 of a value record.
@pragma('vm:prefer-inline')
int valueHead(int kind, int channels, bool additive, bool location) =>
    valueOpValue |
    (additive ? valueAdditive : 0) |
    (location ? valueLocationKey : 0) |
    kind << 8 |
    channels << 12;

/// [x] as a record word. AOT compiles int.toDouble() as a call that boxes
/// its result. A sum with 0.0 converts in registers.
@pragma('vm:prefer-inline')
double _word(int x) => x + 0.0;

/// One agent's value records of a frame as the chore engine's control
/// writes them, kept from frame to frame. The pose store copies them into
/// the agent's `ValueMix` before a run.
final class ValueOps {
  // alloc-cold: once per agent slot, at its first value
  ValueOps();

  /// The records and their count.
  var ops = Float64List(valueWords * 64);
  int count = 0;

  /// The value records among them.
  int values = 0;

  /// The literal joint values of eight floats each and their count.
  var vals = Float32List(8 * 16);
  int joints = 0;

  /// The flag of [writeFinish] and [writeMerge] for the rules of the
  /// transient Mover mixer.
  int transientUnder = 0;

  /// The layers given out.
  int layers = 0;

  /// The objects of the stepped and location values, by their index.
  final objects = KeptList<Object?>();

  /// The evaluation that these records are of.
  int frame = -1;

  /// Whether the store has these records.
  bool committed = false;

  /// Empties the records for [frame].
  void reset(int frame) {
    this.frame = frame;
    count = values = layers = joints = 0;
    committed = false;
    if (objects.isNotEmpty) objects.clear();
  }

  /// A new layer.
  int newLayer() => layers++;

  @pragma('vm:prefer-inline')
  int _record() {
    final at = count * valueWords;
    if (at + valueWords > ops.length) _grow();
    count++;
    return at;
  }

  // alloc: an agent with more records than any before
  void _grow() => ops = Float64List(ops.length * 2)..setAll(0, ops);

  /// The index of [o] among the objects.
  int object(Object? o) {
    objects.add(o);
    return objects.length - 1;
  }

  /// Adds a value of key slot [slot] to [layer]. [head] is [valueHead]'s,
  /// [source] the first curve's row or the object's index.
  void writeValue(
    int head,
    int layer,
    int slot,
    int source,
    double time,
    int priority,
    double weight,
    double additiveMix,
  ) {
    final o = _record(), d = ops;
    d[o] = _word(head);
    d[o + 1] = _word(layer);
    d[o + 2] = _word(slot);
    d[o + 3] = _word(source);
    d[o + 4] = time;
    d[o + 5] = _word(priority);
    d[o + 6] = weight;
    d[o + 7] = additiveMix;
    values++;
  }

  /// Adds [v] to Mover mixer [mixer] of [layer].
  void writeJoint(
    int layer,
    int mixer,
    Float32List q,
    Float32List t,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
  ) {
    final at = joints * 8;
    if (at + 8 > vals.length) _growVals();
    final w = vals;
    w[at] = q[0];
    w[at + 1] = q[1];
    w[at + 2] = q[2];
    w[at + 3] = q[3];
    w[at + 4] = t[0];
    w[at + 5] = t[1];
    w[at + 6] = t[2];
    w[at + 7] = 0;
    final o = _record(), d = ops;
    d[o] = _word(valueOpJoint | (additive ? valueAdditive : 0));
    d[o + 1] = _word(layer);
    d[o + 2] = _word(mixer);
    d[o + 3] = _word(joints);
    d[o + 4] = 0;
    d[o + 5] = _word(priority);
    d[o + 6] = weight;
    d[o + 7] = additiveMix;
    joints++;
  }

  // alloc: an agent with more joint values than any before
  void _growVals() => vals = Float32List(vals.length * 2)..setAll(0, vals);

  /// Mixes [child] into [parent] at [priority] with the merge [flags].
  void writeMerge(
    int parent,
    int child,
    int priority,
    double additiveMix,
    double maskScale,
    int flags,
  ) {
    final o = _record(), d = ops;
    d[o] = _word(valueOpMerge);
    d[o + 1] = _word(parent);
    d[o + 2] = _word(child);
    d[o + 3] = _word(priority);
    d[o + 4] = additiveMix;
    d[o + 5] = maskScale;
    d[o + 6] = _word(flags | transientUnder);
    d[o + 7] = 0;
  }

  /// Mixes [layer] into the agent's output.
  void writeFinish(int layer) {
    final o = _record(), d = ops;
    d[o] = _word(valueOpFinish);
    d[o + 1] = _word(layer);
    d[o + 2] = _word(transientUnder);
    for (var k = 3; k < valueWords; k++) {
      d[o + k] = 0;
    }
  }

  /// The output records that the agent's finish writes at most.
  int get outputs => values + (joints > 0 ? moverRecords : 0);
}
