import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

/// A scene the game has not opened yet, as the slice gives it: every agent
/// of its manifest entries with the keys its scene file and class props
/// give it, unplaced, and a camera of its own. The renderer lists what the
/// scene will draw from it before the game opens the scene, so the switch
/// to it finds its meshes, textures and pipelines ready (formats/s2/exe.md
/// "Background loads": the exe reads an added scene's resources while the
/// shown scene plays). The keys live in a property store of their own: the
/// game's replica store names its sets by number, so no set is made there.
/// What the game's setup adds later (the material runtime sets, Lua
/// writes) is not here: the scene's own warm-up after its open lists it.
class SliceFrameSource implements FrameSource, SceneFileSource {
  SliceFrameSource(this.slice, this.scene, {GamePrefs? Function()? prefs})
    : _store = PropertyStore(loadRecord: slice.propRecord),
      _prefs = prefs;

  final SliceIndex slice;

  /// The game's prefs as the drawn frames read them (the quality settings
  /// choose programs).
  final GamePrefs? Function()? _prefs;

  /// The scene's file (`adv_….scene`).
  @override
  final String scene;

  @override
  bool get placed => false;

  final PropertyStore _store;

  @override
  CameraState? get camera => camera0;

  /// A camera at the origin: a listing of every agent draws the same
  /// batches wherever it looks (BuildFrame.everyAgent).
  static final camera0 = CameraState(
    agent: '',
    keys: _noKeys,
    position: const [0, 0, 0],
    rotation: const [0, 0, 0, 1],
    fovDegrees: 60,
    near: 0.1,
    far: 1000,
  );

  static Object? _noKeys(String _) => null;

  @override
  late final KeyValue sceneKeys = switch (slice.agent(scene, scene: scene)) {
    final a? => _keysOf(a),
    null => _noKeys,
  };

  @override
  late final List<SceneAgent> agents = [
    for (final a in slice.sceneAgents(scene)) _agentOf(a),
  ];

  // alloc-cold: a scene's listing ahead of its open, not a steady frame
  SceneAgent _agentOf(SliceAgent a) {
    // Its keys made at their first read (most agents of a scene draw
    // nothing, and the listing reads an agent's keys only as it lists
    // it); its meshes its entry's (the slicer resolves its `D3D Mesh`).
    KeyValue? made;
    Object? keys(String k) => (made ??= _keysOf(a))(k);
    final listed = [
      for (final m in (a.json['meshes'] as List?) ?? const [])
        if (m case {'mesh': final String f})
          f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
    ];
    return SceneAgent(
      name: a.name,
      keys: keys,
      position: const [0, 0, 0],
      rotation: const [0, 0, 0, 1],
      world: _identity,
      meshes: listed,
    );
  }

  static final _identity = Float32List.fromList([
    1, 0, 0, 0, //
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);

  // alloc-cold: a scene's listing ahead of its open, not a steady frame
  /// [a]'s keys as the runtime fills its scene set (Runtime.fillAgentSet),
  /// in this source's own store.
  KeyValue _keysOf(SliceAgent a) {
    final set = _store.agent('${a.name}:${a.scene ?? ''}');
    for (final (k, v) in manifestAgentKeys(a.json)) {
      set.put(k, v);
    }
    final parents = (a.json['parents'] ?? a.json['props']) as List? ?? const [];
    for (final f in parents.cast<String>()) {
      final p = _store.resource(f);
      if (p != null) set.addParent(p);
    }
    return (k) => set.get(keyOf(k))?.value;
  }

  @override
  double get step => 0;

  // alloc-cold: a scene's listing ahead of its open, not a steady frame
  @override
  KeyValue? propKeys(String file) {
    final m = slice.prop(file);
    if (m == null) return null;
    return (k) => m[symbolOf(k)];
  }

  @override
  GamePrefs? get prefs => _prefs?.call();
}
