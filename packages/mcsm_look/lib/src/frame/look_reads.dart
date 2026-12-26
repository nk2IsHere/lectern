import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks, PropKeys, SliceIndex;

import '../materials/agent_look.dart' show AgentLook;
import '../render/builder/agent_reads.dart' show sameRead, snapRead;
import 'look_frame.dart' show LookReads, LookReadsChange;
import 'scene_look.dart' show ValueOf;

/// The keys that each agent's look read through [values], each with its
/// value as read. A look whose agent's keys moved is kept while every key
/// it read reads the same. A key that no write marked since the last check
/// reads as it did. A marked key is read again and compared.
final class LookKeyReads implements LookReads {
  // alloc-cold: once per scene's look.
  LookKeyReads(this._raw, this._marks, this._slice);

  final ValueOf _raw;

  /// The key marks of the store that [_raw] reads, as they are now.
  final KeyMarks? Function() _marks;
  final SliceIndex _slice;

  // alloc: once per scene's look
  final _records = <String, _LookRecord>{};

  /// The values of the look's frame, each read of an agent with a record
  /// noted in that record.
  late final ValueOf values = _read;

  Object? _read(String agent, String key) {
    final v = _raw(agent, key);
    _records[agent]?.note(key, v);
    return v;
  }

  @override
  void begin(String agent) {
    // alloc: an agent's first look
    (_records[agent] ??= _LookRecord()).reset(_marks(), _slice.agentEpoch);
  }

  /// Answers [LookReadsChange.none] when every key the look read reads the
  /// same. When only texture keys read otherwise, a texture's UV keys
  /// ([AgentLook.textureTransformStem]) or its instance keys
  /// ([AgentLook.textureInstanceStem]), it answers
  /// [LookReadsChange.textureKeys] with their stems in [movedStems] and
  /// [movedInstanceStems], and takes their values as read now: the look
  /// stays and reads those keys again. Any other key answers
  /// [LookReadsChange.other] and the look reads all its keys again (perf:
  /// the escape's scrolling clouds and water read their whole looks and
  /// made their sets again in every frame).
  @override
  LookReadsChange changed(String agent) {
    final r = _records[agent];
    if (r == null || r.epoch != _slice.agentEpoch) return LookReadsChange.other;
    final m = _marks();
    final since = identical(m, r.marks) ? m : null;
    final names = r.names, keys = r.keys, snaps = r.snaps, kinds = r.kinds;
    final moved = _moved..clear();
    final movedInstances = _movedInstances..clear();
    for (var i = 0; i < names.length; i++) {
      if (since != null && since.markOf(keys[i]) <= r.tick) continue;
      final now = _raw(agent, names[i]);
      if (sameRead(snaps[i], now)) continue;
      switch (kinds[i]) {
        case _LookRecord.uvKey:
          moved.add(AgentLook.textureTransformStem(names[i])!);
        case _LookRecord.instanceKey:
          movedInstances.add(AgentLook.textureInstanceStem(names[i])!);
        default:
          // The look is read again, its record begun anew.
          return LookReadsChange.other;
      }
      // The next check compares with the value as read now, which the look
      // reads again.
      // alloc: a moved texture key's list or map value
      snaps[i] = snapRead(now);
    }
    r
      ..marks = m
      ..tick = m?.tick ?? 0;
    return moved.isEmpty && movedInstances.isEmpty
        ? LookReadsChange.none
        : LookReadsChange.textureKeys;
  }

  // alloc: once per scene's look
  final _moved = <String>{};
  // alloc: once per scene's look
  final _movedInstances = <String>{};

  @override
  Iterable<String> get movedStems => _moved;

  @override
  Iterable<String> get movedInstanceStems => _movedInstances;
}

/// One look's reads since its [reset], in the order of the first reads.
final class _LookRecord {
  // alloc: once per agent's look
  final _at = <String, int>{};
  // alloc: once per agent's look
  final names = <String>[];
  // alloc: once per agent's look
  final keys = <int>[];
  // alloc: once per agent's look
  final snaps = <Object?>[];

  /// The kind of each key: [otherKey], [uvKey] or [instanceKey].
  // alloc: once per agent's look
  final kinds = <int>[];
  static const otherKey = 0, uvKey = 1, instanceKey = 2;
  KeyMarks? marks;
  int tick = 0, epoch = -1;

  void reset(KeyMarks? m, int agentEpoch) {
    _at.clear();
    names.clear();
    keys.clear();
    snaps.clear();
    kinds.clear();
    marks = m;
    tick = m?.tick ?? 0;
    epoch = agentEpoch;
  }

  /// Keeps [key]'s value as first read since the reset.
  void note(String key, Object? v) {
    if (_at.containsKey(key)) return;
    _at[key] = names.length;
    names.add(key);
    keys.add(PropKeys.named(key));
    // alloc: a look's read of a list or map key
    snaps.add(snapRead(v));
    kinds.add(
      AgentLook.textureTransformStem(key) != null
          ? uvKey
          : AgentLook.textureInstanceStem(key) != null
          ? instanceKey
          : otherKey,
    );
  }
}
