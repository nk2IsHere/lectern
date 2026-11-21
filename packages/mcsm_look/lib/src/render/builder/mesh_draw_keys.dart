part of 'mesh_draws.dart';

/// What a draw reads of its agent's keys, kept while they hold
/// (agentMemo).
class _AgentKeys {
  /// The frame [_frameState] was read in (mesh_draw_kept.dart _agentFrame).
  Object? _frameOf;
  _AgentFrame? _frameState;

  /// The world and view matrices the agent's draws were last placed by,
  /// and a count of its moves: a kept draw places its spheres again only
  /// when its count is behind (meshDrawsOf).
  Float32List? _placedWorld, _placedView;
  int _placed = 0;

  /// The mesh list [_union] (SliceAssets.unionBox) was made for.
  List<String>? _unionOf;
  List<double>? _union;

  _AgentKeys(this._a);

  /// The agent as of the frame that last found these keys holding.
  SceneAgent _a;

  /// Every key read through [_read], with its value as read
  /// ([_agentKeysIn] keeps these keys while all of them read the same).
  final _reads = <String, Object?>{};

  /// The agent's key [k], recorded: everything here, and every draw value
  /// kept with these keys, reads the agent's keys through this.
  Object? _read(String k) {
    final v = _a.keys(k);
    if (!_reads.containsKey(k)) _reads[k] = _snap(v);
    if (_values == 0) _structReads.add(k);
    return v;
  }

  /// The keys read outside a value scope ([_values] zero): what the agent's
  /// draws, programs and states were made from. A change in any other read
  /// (a material's value, the object's) refreshes these keys in place
  /// ([_refresh]) instead of making them anew.
  final _structReads = <String>{};
  int _values = 0;

  /// Whether agent [a]'s keys read now as every recorded read did.
  bool _holds(SceneAgent a) => _readsHold(_reads, a);

  late final Object? rig = _read('Render CinLight Rig');

  /// `Render Scene Enlighten Data` (MeshSceneEnlightenData): the system its
  /// meshes sample (16 hex digits; null without the key, or for Symbol 0)
  /// and whether it is probe-lit (mFlags bit 0), which takes its light from
  /// the scene's probes instead of a map (formats/s2/enlighten.md "Settings
  /// and mesh data").
  late final (String?, bool) enlighten = _enlightenData(
    _read('Render Scene Enlighten Data'),
  );
  late final Map<String, LightmapEntry> lightmaps = _lightmaps(_read);

  /// Keys the draws read only a class of (the constant alpha: unset, below
  /// 1, or not; the scale's sign: mirrored or not): a change in one that
  /// keeps every class read refreshes these keys in place ([_refresh],
  /// [_classesHold]; perf: a fading or pulsing mesh's draws were all made
  /// anew each frame).
  final _classKeys = <String>{};
  bool _alphaRead = false, _mirroredRead = false;

  late final int _alphaClass = () {
    _alphaRead = true;
    _classKeys.add('Render Constant Alpha');
    _values++;
    final c = _alphaClassOf(_read('Render Constant Alpha'));
    _values--;
    return c;
  }();

  /// Whether every class read holds on [a]'s keys.
  bool _classesHold(SceneAgent a) =>
      (!_alphaRead ||
          _alphaClassOf(a.keys('Render Constant Alpha')) == _alphaClass) &&
      (!_mirroredRead || _mirrored(a.keys) == mirrored);

  late final bool constantAlpha = _alphaClass != 0;
  late final bool forceAlpha = keyBool(_read, 'Render Force As Alpha', false);

  /// `Render 3D Alpha`: a translucent batch draws its depth first
  /// ([MeshDraw.predrawsDepth]).
  late final bool alpha3D = _read('Render 3D Alpha') == true;

  /// Whether a translucent draw writes depth itself: with the constant
  /// alpha set, 3D Alpha, `Render Depth Write` and the alpha (Constant
  /// Alpha × Multiply, in float) exactly 0 or 1, yes; else Force As Alpha
  /// takes Depth Write, otherwise `Render Depth Write Alpha`, as S1's
  /// effDWA (formats/s2/frame.md "Render 3D Alpha's depth pre-draw").
  late final bool blendDepthWrite = () {
    final depthWrite = _read('Render Depth Write') != false;
    // The exact alpha is read only here, so the keys of a fading mesh
    // without 3D Alpha keep holding while it fades.
    if (constantAlpha && alpha3D && depthWrite) {
      final a = ucrt.r32(
        _num(_read('Render Constant Alpha'), -1) *
            _num(_read('Render Constant Alpha Multiply'), 1),
      );
      if (a == 0 || a == 1) return true;
    }
    return forceAlpha ? depthWrite : _read('Render Depth Write Alpha') == true;
  }();

  static double _num(Object? v, double fallback) =>
      v is num ? ucrt.r32(v.toDouble()) : fallback;
  late final bool castsEnvShadow =
      _read('Render EnvLight Shadow Cast Enable') != false;
  late final bool depthTest = _read('Render Depth Test') != false;
  late final bool mirrored = () {
    _mirroredRead = true;
    _classKeys
      ..add('Render Global Scale')
      ..add('Render Axis Scale');
    _values++;
    final m = _mirrored(_read);
    _values--;
    return m;
  }();

  /// `Render Cull`: off, a camera's view keeps every batch (the title
  /// shot's logo turns it off with its 1.8 scale).
  late final bool cull = _read('Render Cull') != false;

  /// The render object's materials are forced to alpha: its constant alpha
  /// is set and below 1 (times a second factor the port takes as 1).
  /// [formats/s2/materials.md "Blend classes"] [INF the second factor]
  late final bool alphaForced = _alphaClass == 1;
  late final int? group = lightGroup(
    keyEnum(_read, 'Render EnvLight Group', 0),
  );
  late final int groupMask = lightGroupMask(group, switch (_read(
    'Render EnvLight Shadow Cast Groups',
  )) {
    {'mFlags': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => 0,
  });
  final _hidden = KeptMap<String, bool>();

  /// Whether a material of the agent's meshes casts ([_materialCasts]),
  /// set by the first frame that reads it.
  bool? materialCasts;

  /// `Mesh <stem> - Visible` is off.
  /// Read as a value: it only picks which meshes' draws the agent gives,
  /// so a change refreshes the keys in place, dropping these answers
  /// ([_refresh]; perf: a lip-synced mouth toggling made every draw of
  /// the character anew).
  bool hidden(String stem) => _hidden[stem] ??= _readHidden(stem);

  bool _readHidden(String stem) {
    _values++;
    final v = _read(_visibleKey[stem] ??= 'Mesh $stem - Visible') == false;
    _values--;
    return v;
  }

  late final int layer =
      keyFloat(_read, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) +
      0x8000;
  late final bool isStatic = _read('Render Static') == true;

  /// BufferObject's key inputs (the world matrices are the frame's).
  /// Its object block's inputs, read in a value scope.
  ObjectInputs get objectInputs {
    var o = _objectInputs;
    if (o == null) {
      _values++;
      try {
        o = _objectInputs = ObjectInputs.fromKeys(_read);
      } finally {
        _values--;
      }
    }
    return o;
  }

  ObjectInputs? _objectInputs;

  /// Each mesh's batches of a kind (default, shadow) as [_collect] keeps
  /// them: what they read of the slice and of these keys only.
  final _batches = [<String, _MeshBatches?>{}, <String, _MeshBatches?>{}];

  /// Per material of the agent's meshes (by identity: the slice assets
  /// keep one per mesh and material index): its buffers and its texture
  /// inputs, which read only the material's chain and these keys.
  final materials = Map<T3Material, MaterialBuffers>.identity();
  final materialTextures =
      Map<T3Material, Map<String, (TextureRef, SamplerState?)>>.identity();

  /// Each material's own key reads ([_newMaterial]): a material whose
  /// reads hold carries over to the agent's next keys ([_inherit]).
  final materialReads = Map<T3Material, Map<String, Object?>>.identity();

  /// The materials whose values changed in place ([_refresh]): their kept
  /// draws bind their blocks by role (mesh_draw_kept.dart).
  final animatedMaterials = KeptSet<T3Material>.identity();

  /// [materialTextures] under texture swaps, while the swaps are the same
  /// object at the same version.
  Map<T3Material, Map<String, (TextureRef, SamplerState?)>> swappedTextures(
    TextureSwaps s,
  ) {
    if (!identical(s, _swapsOf) || s.version != _swapsVersion) {
      _swapsOf = s;
      _swapsVersion = s.version;
      _swapped.clear();
    }
    return _swapped;
  }

  final _swapped =
      Map<T3Material, Map<String, (TextureRef, SamplerState?)>>.identity();
  TextureSwaps? _swapsOf;
  int _swapsVersion = -1;

  /// BufferInstance per mesh stem.
  final instances = <String, Uint8List>{};

  /// The agent's rows by pass slot (agentRows).
  final _rows = <String, _AgentRows?>{};

  /// Each material's blend mode, the mode it takes its passes by and
  /// `Material - Double Sided`.
  final blendModes = Map<T3Material, int>.identity();
  final passBlendModes = Map<T3Material, int>.identity();
  final doubleSided = Map<T3Material, bool>.identity();
}

/// [a]'s [_AgentKeys] in [memo] (an agent memo slot): the kept one while its
/// keys' version holds, and also when the version moved but every key it
/// read reads the same ([_AgentKeys._holds]): a chore keying a property no
/// draw reads (most of a beam's or a character's keys each frame) leaves
/// the agent's draws, materials and kept plans as they were.
_AgentKeys _agentKeysIn(Map<String, AgentMemoEntry> memo, SceneAgent a) {
  final v = a.keysVersion;
  if (v == null) return _AgentKeys(a);
  final had = memo[a.name];
  if (had != null && identical(had.keysSet, a.keysSet)) {
    final k = had.value as _AgentKeys;
    if (had.version == v) return k;
    if (k._holds(a) || _refresh(k, a)) {
      k._a = a;
      had.version = v;
      return k;
    }
  }
  final k = _AgentKeys(a);
  if (had != null && identical(had.keysSet, a.keysSet)) {
    _inherit(k, had.value as _AgentKeys, a);
  }
  agentMemoSet(memo, a, v, k);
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
  // By forEach through a top-level function (perf: an iterator per refresh).
  _refreshKeys = k;
  _refreshAgent = a;
  _refreshOk = true;
  k._reads.forEach(_refreshOne);
  _refreshKeys = null;
  _refreshAgent = null;
  if (!_refreshOk) return false;
  for (var i = 0; i < changed.length; i++) {
    if (k._classKeys.contains(changed[i])) {
      if (!k._classesHold(a)) return false;
      break;
    }
  }
  for (var i = 0; i < changed.length; i++) {
    k._reads[changed[i]] = _snap(a.keys(changed[i]));
  }
  // The materials that read a changed key, in kept scratch (perf: a
  // removeWhere closure and its context per refresh).
  final dropped = _droppedMaterials..clear();
  k.materialReads.forEach(_dropIfRead);
  for (var i = 0; i < dropped.length; i++) {
    final m = dropped[i];
    k.materialReads.remove(m);
    k.materials.remove(m);
    k.materialTextures.remove(m);
    k.animatedMaterials.add(m);
  }
  dropped.clear();
  k
    .._objectInputs = null
    .._swapsOf = null
    .._frameState = null
    .._hidden.clear();
  return true;
}

_AgentKeys? _refreshKeys;
SceneAgent? _refreshAgent;
var _refreshOk = true;

void _refreshOne(String key, Object? snap) {
  if (!_refreshOk) return;
  if (_same(snap, _refreshAgent!.keys(key))) return;
  if (_refreshKeys!._structReads.contains(key)) {
    _refreshOk = false;
  } else {
    _changed.add(key);
  }
}

void _dropIfRead(T3Material m, Map<String, Object?> reads) {
  for (var i = 0; i < _changed.length; i++) {
    if (reads.containsKey(_changed[i])) {
      _droppedMaterials.add(m);
      return;
    }
  }
}

final _droppedMaterials = KeptList<T3Material>();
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

(String?, bool) _enlightenData(Object? v) {
  if (v is! Map) return (null, false);
  final sym = switch (v['mSystemName']) {
    {r'$sym': final String s} => s,
    _ => null,
  };
  final probeLit = (v['mFlags'] as num? ?? 0).toInt() & 1 != 0;
  return (sym == null || sym == _zero16 ? null : sym, probeLit);
}
