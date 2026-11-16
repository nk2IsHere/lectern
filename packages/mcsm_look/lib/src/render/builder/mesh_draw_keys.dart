part of 'mesh_draws.dart';

/// [a]'s [_AgentKeys] in [memo] (an agent memo slot): the kept one while its
/// keys' version holds, and also when the version moved but every key it
/// read reads the same ([_AgentKeys._holds]): a chore keying a property no
/// draw reads (most of a beam's or a character's keys each frame) leaves
/// the agent's draws, materials and kept plans as they were.
_AgentKeys _agentKeysIn(
  Map<String, (int, Object?, Object?)> memo,
  SceneAgent a,
) {
  final v = a.keysVersion;
  if (v == null) return _AgentKeys(a);
  final had = memo[a.name];
  if (had != null && identical(had.$3, a.keysSet)) {
    final k = had.$2 as _AgentKeys;
    if (had.$1 == v) return k;
    if (k._holds(a) || _refresh(k, a)) {
      k._a = a;
      memo[a.name] = (v, k, a.keysSet);
      return k;
    }
  }
  final k = _AgentKeys(a);
  if (had != null && identical(had.$3, a.keysSet)) {
    _inherit(k, had.$2 as _AgentKeys, a);
  }
  memo[a.name] = (v, k, a.keysSet);
  return k;
}

/// [d]'s material buffers made with its reads recorded per material, as
/// well as for the agent (drawMaterial's miss path; the closure only here).
MaterialBuffers _newMaterial(_AgentKeys k, MeshDraw d) {
  final reads = k.materialReads[d.material] = <String, Object?>{};
  Object? read(String key) {
    final v = k._read(key);
    if (!reads.containsKey(key)) reads[key] = _snap(v);
    return v;
  }

  k._values++;
  try {
    return materialBuffers(
      d.material,
      materialKeys: d.chain,
      agentKeys: read,
      draw: MaterialDrawInputs(time: keyFloat(read, 'Render Material Time', 0)),
    );
  } finally {
    k._values--;
  }
}

/// [k] refreshed in place for agent [a] when only value reads changed (a
/// material's or the object's, none its draws, programs or states were
/// made from): those reads taken again, the materials and object inputs
/// that read them dropped, the agent's frame state dropped so its kept
/// draws check their inputs (perf: an agent whose one material value or
/// scale animated made its keys, draws and plans anew each frame). False,
/// [k] unchanged, when a structural read changed.
bool _refresh(_AgentKeys k, SceneAgent a) {
  final changed = _changed..clear();
  for (final key in k._reads.keys) {
    if (!_same(k._reads[key], a.keys(key))) {
      if (k._structReads.contains(key)) return false;
      changed.add(key);
    }
  }
  for (var i = 0; i < changed.length; i++) {
    if (k._classKeys.contains(changed[i])) {
      if (!k._classesHold(a)) return false;
      break;
    }
  }
  for (var i = 0; i < changed.length; i++) {
    k._reads[changed[i]] = _snap(a.keys(changed[i]));
  }
  k.materialReads.removeWhere((m, reads) {
    for (var i = 0; i < changed.length; i++) {
      if (reads.containsKey(changed[i])) {
        k.materials.remove(m);
        k.materialTextures.remove(m);
        k.animatedMaterials.add(m);
        return true;
      }
    }
    return false;
  });
  k
    .._objectInputs = null
    .._swapsOf = null
    .._frameState = null
    .._hidden.clear();
  return true;
}

final _changed = KeptList<String>();

/// Into [k] (an agent's keys made anew, a read having changed) the
/// materials of [old] whose own reads still read the same on [a], their
/// reads recorded for [k] too (perf: an agent whose alpha, scale or one
/// material's value animates made every material of its meshes again each
/// frame).
void _inherit(_AgentKeys k, _AgentKeys old, SceneAgent a) {
  old.materialReads.forEach((m, reads) {
    if (!_readsHold(reads, a)) return;
    final buffers = old.materials[m];
    if (buffers == null) return;
    k.materials[m] = buffers;
    k.materialReads[m] = reads;
    if (old.materialTextures[m] case final t?) k.materialTextures[m] = t;
    reads.forEach((key, value) {
      if (!k._reads.containsKey(key)) k._reads[key] = value;
    });
  });
}

/// Whether every key in [reads] reads on [a] as it did: walked by forEach
/// through a top-level function (perf: an iterator and an entry per key
/// each time an agent's keys' version moved).
bool _readsHold(Map<String, Object?> reads, SceneAgent a) {
  final outer = _holdAgent;
  _holdAgent = a;
  _holdOk = true;
  reads.forEach(_holdOne);
  final ok = _holdOk;
  _holdAgent = outer;
  _holdOk = true;
  return ok;
}

SceneAgent? _holdAgent;
var _holdOk = true;

void _holdOne(String key, Object? value) {
  if (_holdOk && !_same(value, _holdAgent!.keys(key))) _holdOk = false;
}

/// A value a key read gave, as [_same] compares it later: numbers, bools
/// and strings as they are, lists and maps copied; anything else can't be
/// compared and counts as changed ([_opaque]).
Object? _snap(Object? v) => switch (v) {
  null || num() || bool() || String() => v,
  final List<Object?> l => _snapList(l),
  final Map<Object?, Object?> m => _snapMap(m),
  _ => _opaque,
};

Object _snapList(List<Object?> l) {
  final out = <Object?>[];
  for (final e in l) {
    final s = _snap(e);
    if (identical(s, _opaque)) return _opaque;
    out.add(s);
  }
  return out;
}

Object _snapMap(Map<Object?, Object?> m) {
  final out = <Object?, Object?>{};
  for (final MapEntry(:key, :value) in m.entries) {
    final s = _snap(value);
    if (identical(s, _opaque)) return _opaque;
    out[key] = s;
  }
  return out;
}

final _opaque = Object();

/// Whether [now] reads as [snap] did: the same type of number with the same
/// bits (a sign of zero shows in the blocks), the same bool or string, lists
/// and maps the same throughout.
bool _same(Object? snap, Object? now) {
  if (identical(snap, _opaque)) return false;
  if (snap == null || snap is bool || snap is String) return snap == now;
  if (snap is double) {
    return now is double && now == snap && now.isNegative == snap.isNegative;
  }
  if (snap is int) return now is int && now == snap;
  if (snap is List<Object?>) {
    if (now is! List<Object?> || now.length != snap.length) return false;
    for (var i = 0; i < snap.length; i++) {
      if (!_same(snap[i], now[i])) return false;
    }
    return true;
  }
  if (snap is Map<Object?, Object?>) {
    if (now is! Map<Object?, Object?> || now.length != snap.length) {
      return false;
    }
    // By forEach through a top-level function (perf: an iterator and an
    // entry per key otherwise); the walk's map is saved across nesting.
    final outer = _mapNow;
    _mapNow = now;
    _mapOk = true;
    snap.forEach(_mapOne);
    final ok = _mapOk;
    _mapNow = outer;
    _mapOk = true;
    return ok;
  }
  return false;
}

Map<Object?, Object?>? _mapNow;
var _mapOk = true;

void _mapOne(Object? key, Object? value) {
  if (!_mapOk) return;
  final now = _mapNow!;
  if (!now.containsKey(key) || !_same(value, now[key])) _mapOk = false;
}
