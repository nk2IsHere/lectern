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

  /// The gather's draws of the agent as last made, of its default and its
  /// shadow batches, and the count of refreshes they were made after.
  // alloc: with the agent's keys
  late final _gathers = [_Gathered(this), _Gathered(this)];
  int _refreshes = 0;

  // alloc: with the agent's keys
  _AgentKeys(this._a) : _reads = KeyReads(_a);

  /// The agent as of the frame that last found these keys holding.
  SceneAgent _a;

  /// Every key read through [_read], with its value as read
  /// ([_agentKeysIn] keeps these keys while all of them read the same).
  final KeyReads _reads;

  /// The agent's key [k], recorded: everything here, and every draw value
  /// kept with these keys, reads the agent's keys through this.
  Object? _read(String k) {
    final v = _a.keys(k);
    if (!_reads.has(k)) _reads.put(k, snapRead(v));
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
  bool _holds(SceneAgent a) => _reads.holds(a);

  late final Object? rig = _read('Render CinLight Rig');

  /// The agent that [rig] gives in the agent list [_rigList]
  /// (_RigFinder.rigOfKeys).
  Object? _rigList;
  SceneAgent? _rigAgent;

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
  bool _classesHold(SceneAgent a) {
    if (_alphaRead &&
            _alphaClassOf(a.keys('Render Constant Alpha')) != _alphaClass ||
        _mirroredRead && _mirrored(a.keys) != mirrored) {
      return false;
    }
    for (var i = 0; i < _rests.length; i++) {
      final (forms, rest) = _rests[i];
      if (forms.restAt(a.keys) != rest) return false;
    }
    return true;
  }

  /// The rest of each material whose standard form follows its values, a
  /// class read as those above.
  // alloc: with the agent's keys
  final _rests = <(StandardForms, int)>[];

  /// The rest of the standard forms [forms] of a material of the agent
  /// ([StandardForms.restAt]).
  int restOf(StandardForms forms) {
    for (var i = 0; i < _rests.length; i++) {
      if (identical(_rests[i].$1, forms)) return _rests[i].$2;
    }
    return _readRest(forms);
  }

  // alloc-cold: once per agent and material that changes its texture.
  int _readRest(StandardForms forms) {
    _classKeys.addAll(forms.keys);
    _values++;
    final rest = forms.restAt(_read);
    _values--;
    _rests.add((forms, rest));
    return rest;
  }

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
    final v = _read(meshVisibleKey(stem)) == false;
    _values--;
    return v;
  }

  late final int layer =
      keyFloat(_read, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) +
      0x8000;
  late final bool isStatic = _read('Render Static') == true;

  /// `Force Write Linear Depth` (addAlphaMeshDepth), read as a value.
  bool get forceLinearDepth => _forceLinearDepth ??= _readForceLinearDepth();
  bool? _forceLinearDepth;

  bool _readForceLinearDepth() {
    _values++;
    final v = _read('Force Write Linear Depth') == true;
    _values--;
    return v;
  }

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

  /// Per material, the standard block that an effect's draw binds
  /// ([drawStandard]), made from the same reads as its buffers.
  // alloc: with the agent's keys, as its buffers
  final standards = Map<T3Material, Uint8List>.identity();

  /// Per material, the rows of its library entry that a library form's
  /// draw binds ([drawLibraryBlock]), made from the same reads.
  // alloc: with the agent's keys, as its buffers
  final libraries = Map<T3Material, Uint8List>.identity();

  /// Each material's own key reads ([_newMaterial]): a material whose
  /// reads hold carries over to the agent's next keys ([_inherit]).
  final materialReads = Map<T3Material, Map<String, Object?>>.identity();

  /// The materials whose values changed in place ([_refresh]): their kept
  /// draws bind their blocks by role (mesh_draw_kept.dart).
  final animatedMaterials = KeptSet<T3Material>.identity();

  /// Each material's values as [_refresh] dropped them when one key changed
  /// from a double, by that double. A flipbook's key, such as the frame of
  /// a fire block's flames, returns to each of its values.
  // alloc: with the agent's keys, once per material that animates
  final _dropped = Map<T3Material, _Dropped>.identity();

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

  /// The BufferObject and BufferLightCin blocks the agent's draws gave
  /// their roles in the frame caches of generation [_objectRoleGen] and
  /// [_cinRoleGen].
  int _objectRoleGen = 0, _cinRoleGen = 0;
  Uint8List? _objectRole, _cinRole;

  /// The agent's BufferObject and BufferLightCin roles, found by its name
  /// once.
  FrameRole? _objectFrameRole, _cinFrameRole;

  /// The agent's rows by pass slot number (agentRows).
  final _rows = <_AgentRows?>[];

  _AgentRows? _rowsIn(KeepSlot s) => s.id < _rows.length ? _rows[s.id] : null;

  void _keepRows(KeepSlot s, _AgentRows? rows) {
    while (_rows.length <= s.id) {
      // alloc: a pass slot's first rows of the agent
      _rows.add(null);
    }
    _rows[s.id] = rows;
  }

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
_AgentKeys _agentKeysIn(AgentMemo memo, SceneAgent a) {
  final v = a.keysVersion;
  if (v == null) return _AgentKeys(a);
  final had = memo[a];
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
  memo.set(a, v, k);
  return k;
}

/// [d]'s material buffers made with its reads recorded per material, as
/// well as for the agent (drawMaterial's miss path; the closure only here).
MaterialBuffers _newMaterial(_AgentKeys k, MeshDraw d) {
  final reads = k.materialReads[d.material] = <String, Object?>{};
  Object? read(String key) {
    final v = k._read(key);
    if (!reads.containsKey(key)) reads[key] = snapRead(v);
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
  k._reads.changedOn(a, changed);
  for (var i = 0; i < changed.length; i++) {
    if (k._structReads.contains(changed[i])) return false;
  }
  for (var i = 0; i < changed.length; i++) {
    if (k._classKeys.contains(changed[i])) {
      if (!k._classesHold(a)) return false;
      break;
    }
  }
  // With one key that changed from a double to a double, each dropped
  // material is kept by the old value. One kept by the new value comes back
  // while all of its reads hold.
  final one = changed.length == 1 ? changed[0] : null;
  final from = one == null ? null : k._reads[one];
  final to = one == null ? null : a.keys(one);
  final byValue = from is double && to is double;
  for (var i = 0; i < changed.length; i++) {
    k._reads.put(changed[i], snapRead(a.keys(changed[i])));
  }
  k._reads.held(a);
  // The materials that read a changed key, in kept scratch (perf: a
  // removeWhere closure and its context per refresh).
  final dropped = _droppedMaterials..clear();
  k.materialReads.forEach(_dropIfRead);
  for (var i = 0; i < dropped.length; i++) {
    final m = dropped[i];
    final reads = k.materialReads.remove(m);
    final buffers = k.materials.remove(m);
    final standard = k.standards.remove(m);
    final library = k.libraries.remove(m);
    final textures = k.materialTextures.remove(m);
    k.animatedMaterials.add(m);
    if (!byValue || reads == null || buffers == null) continue;
    // alloc: once per material that animates
    final kept = k._dropped[m] ??= _Dropped();
    if (kept.off) continue;
    _keepDropped(kept, from, reads, buffers, standard, library, textures);
    final back = kept.values[to];
    if (back != null && agentReadsHold(back.$1, a)) {
      kept.hits++;
      _takeBack(k, m, back);
    }
  }
  dropped.clear();
  k
    .._objectInputs = null
    .._swapsOf = null
    .._frameState = null
    .._forceLinearDepth = null
    .._hidden.clear()
    .._refreshes += 1;
  return true;
}

/// A material's reads, buffers, standard block, library rows and textures.
typedef _MaterialValues = (
  Map<String, Object?>,
  MaterialBuffers,
  Uint8List?,
  Uint8List?,
  Map<String, (TextureRef, SamplerState?)>?,
);

/// A material's values kept by the value of its key ([_AgentKeys._dropped]),
/// with the count of those taken back since the last 64 were kept. A
/// material none of whose 64 values came back keeps no more.
final class _Dropped {
  // alloc: once per material that animates
  final values = <double, _MaterialValues>{};
  int hits = 0;
  bool off = false;
}

void _keepDropped(
  _Dropped kept,
  double at,
  Map<String, Object?> reads,
  MaterialBuffers buffers,
  Uint8List? standard,
  Uint8List? library,
  Map<String, (TextureRef, SamplerState?)>? textures,
) {
  final values = kept.values;
  final had = values[at];
  // The values taken back at this key's value and dropped again.
  if (had != null &&
      identical(had.$1, reads) &&
      identical(had.$2, buffers) &&
      identical(had.$3, standard) &&
      identical(had.$4, library) &&
      identical(had.$5, textures)) {
    return;
  }
  if (had == null && values.length >= 64) {
    values.clear();
    if (kept.hits == 0) {
      kept.off = true;
      return;
    }
    kept.hits = 0;
  }
  // alloc: once per material and value of its key
  values[at] = (reads, buffers, standard, library, textures);
}

void _takeBack(_AgentKeys k, T3Material m, _MaterialValues v) {
  k.materialReads[m] = v.$1;
  k.materials[m] = v.$2;
  if (v.$3 case final b?) k.standards[m] = b;
  if (v.$4 case final b?) k.libraries[m] = b;
  if (v.$5 case final t?) k.materialTextures[m] = t;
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
    if (!agentReadsHold(reads, a)) return;
    final buffers = old.materials[m];
    if (buffers == null) return;
    k.materials[m] = buffers;
    if (old.standards[m] case final b?) k.standards[m] = b;
    if (old.libraries[m] case final b?) k.libraries[m] = b;
    k.materialReads[m] = reads;
    if (old.materialTextures[m] case final t?) k.materialTextures[m] = t;
    reads.forEach((key, value) {
      if (!k._reads.has(key)) k._reads.put(key, value);
    });
  });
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
