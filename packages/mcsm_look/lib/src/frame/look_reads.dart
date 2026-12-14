import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks, PropKeys, SliceIndex;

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
  /// same, else [LookReadsChange.other]. The look then reads again all its
  /// keys, its texture keys too.
  @override
  LookReadsChange changed(String agent) {
    final r = _records[agent];
    if (r == null || r.epoch != _slice.agentEpoch) return LookReadsChange.other;
    final m = _marks();
    final since = m != null && identical(m, r.marks);
    final names = r.names, keys = r.keys, snaps = r.snaps;
    for (var i = 0; i < names.length; i++) {
      if (since && m.markOf(keys[i]) <= r.tick) continue;
      if (!sameRead(snaps[i], _raw(agent, names[i]))) {
        return LookReadsChange.other;
      }
    }
    r
      ..marks = m
      ..tick = m?.tick ?? 0;
    return LookReadsChange.none;
  }

  @override
  Iterable<String> get movedStems => const [];

  @override
  Iterable<String> get movedInstanceStems => const [];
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
  KeyMarks? marks;
  int tick = 0, epoch = -1;

  void reset(KeyMarks? m, int agentEpoch) {
    _at.clear();
    names.clear();
    keys.clear();
    snaps.clear();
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
  }
}
