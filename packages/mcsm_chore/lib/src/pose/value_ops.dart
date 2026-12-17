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

/// Mixes each key slot of a child layer into its parent. 1 parent, 2 child,
/// 3 priority, 4 outer additive mix, 5 mask scale, 6 1 to leave out the
/// slots of `Scene: Location Info`.
const valueOpMerge = 2;

/// Mixes each key slot of a layer into the agent's `ValueOut`. 1 layer.
const valueOpFinish = 3;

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
  /// The records and their count.
  var ops = Float64List(valueWords * 64);
  int count = 0;

  /// The value records among them.
  int values = 0;

  /// The layers given out.
  int layers = 0;

  /// The objects of the stepped and location values, by their index.
  final objects = KeptList<Object?>();

  /// The evaluation that these records are of.
  int frame = -1;

  /// Set while the agent's records wait for their run.
  bool pending = false;

  /// Empties the records for [frame].
  void reset(int frame) {
    this.frame = frame;
    count = values = layers = 0;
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

  /// Mixes [child] into [parent] at [priority].
  void writeMerge(
    int parent,
    int child,
    int priority,
    double additiveMix,
    double maskScale,
    bool dropLocation,
  ) {
    final o = _record(), d = ops;
    d[o] = _word(valueOpMerge);
    d[o + 1] = _word(parent);
    d[o + 2] = _word(child);
    d[o + 3] = _word(priority);
    d[o + 4] = additiveMix;
    d[o + 5] = maskScale;
    d[o + 6] = dropLocation ? 1.0 : 0.0;
    d[o + 7] = 0;
  }

  /// Mixes [layer] into the agent's output.
  void writeFinish(int layer) {
    final o = _record(), d = ops;
    d[o] = _word(valueOpFinish);
    d[o + 1] = _word(layer);
    d.fillRange(o + 2, o + valueWords, 0);
  }
}
