part of 'slice_walk.dart';

/// Whether [chore] has an agent named [name] (Symbol compare: any case).
bool _hasAgent(MetaObject chore, String name) =>
    (chore.extra['agents'] as List? ?? const []).cast<MetaObject>().any(
      (a) => (a['mAgentName'] as String).toLowerCase() == name.toLowerCase(),
    );

/// CRC64("Procedural_LookAt"): a chore resource's handle type.
final _lookAtType = crc64OfName('Procedural_LookAt');

int _crc(Object? h) => switch (h) {
  final MetaHandleBase b => b.crc,
  final MetaHandle b => b.crc,
  _ => 0,
};

/// Name CRCs of embedded chores (no file of their own), recursively.
void _embeddedCrcs(MetaObject chore, Set<int> out) {
  for (final res
      in (chore.extra['resources'] as List? ?? const []).cast<MetaObject>()) {
    final e = res.extra['embedded'];
    if (res['mbEmbedded'] != true || e is! MetaObject) continue;
    final h = res['mhObject'];
    if (h is MetaHandleBase) out.add(h.crc);
    if (e.type == 'Chore') _embeddedCrcs(e, out);
  }
}

/// The walk's per-agent and remap helpers.
extension _WalkHelpers on _Walk {
  Object? _tryRoot(String name) {
    try {
      return input.root(name);
    } on TelltaleFormatError {
      return null;
    }
  }

  /// The nested agent a parent chore agent named [parent] plays: [parent]
  /// through the resource's `Chore- Agent Name Remap` (parent → nested).
  String _nestedName(MetaObject res, String parent, PropChain chain) {
    final props = res['mResourceProperties'];
    final m = props is MetaPropertySet
        ? chain.lookupCrc(props, _remapKey)?.value
        : null;
    if (m is MetaMap) {
      // A String-keyed map: an exact key (as mcsm_chore's lookup).
      for (final (p, nested) in m.entries) {
        if (p == parent && nested is String) return nested;
      }
    }
    return parent;
  }

  /// The nested chore's agent names mapped back to this level's (then through [remap]).
  Map<String, String> _childRemap(
    MetaObject res,
    Map<String, String> remap,
    PropChain chain,
  ) {
    final props = res['mResourceProperties'];
    final m = props is MetaPropertySet
        ? chain.lookupCrc(props, _remapKey)?.value
        : null;
    if (m is! MetaMap || m.entries.isEmpty) return remap;
    return {
      ...remap,
      for (final (parent, nested) in m.entries)
        if (parent is String && nested is String)
          nested: remap[parent] ?? parent,
    };
  }

  SliceAgent _agent(
    MetaObject a,
    PropChain chain,
    String sceneName,
    List<Unresolved> unresolved, {
    String? overlay,
  }) => sceneAgent(
    a,
    chain,
    sceneName,
    input.nameOf,
    unresolved,
    overlay: overlay,
  );
}

/// The scene agent [a] of [sceneName] with its prop chain resolved through
/// [chain], file names by [nameOf] (the slicer's walk, and the cook reading
/// an episode's agents from its records).
SliceAgent sceneAgent(
  MetaObject a,
  PropChain chain,
  String sceneName,
  String? Function(int crc) nameOf,
  List<Unresolved> unresolved, {
  String? overlay,
}) {
  final name = a['mAgentName'] as String;
  final ps = a['mAgentSceneProps'] as MetaPropertySet;
  String? fileOf(Object? v) {
    final crc = switch (v) {
      final MetaHandle h => h.crc,
      final MetaHandleBase h => h.crc,
      _ => 0,
    };
    return crc == 0 ? null : nameOf(crc);
  }

  double finite(Object? v, String what) {
    if (v is num && v.isFinite) return v.toDouble();
    unresolved.add(
      Unresolved(name, 'transform', sceneName, 'non-finite $what'),
    );
    return 0;
  }

  final loc = chain.lookup(ps, 'Scene: Location Info')?.value;
  final attach = loc is MetaObject ? loc['mAttachmentAgent'] as String? : null;
  final node = loc is MetaObject ? loc['mAttachmentNode'] : null;
  final tr = loc is MetaObject ? loc['mInitialLocalTransform'] : null;
  final rot = tr is MetaObject
      ? tr['mRot'] as List
      : const [0.0, 0.0, 0.0, 1.0];
  final trans = tr is MetaObject ? tr['mTrans'] as List : const [0.0, 0.0, 0.0];

  final meshNames = <String>[
    ?fileOf(chain.lookup(ps, 'D3D Mesh')?.value),
    for (final h
        in (chain.lookup(ps, 'D3D Mesh List')?.value as List? ?? const []))
      ?fileOf(h),
  ];
  final meshes = [
    for (final m in meshNames)
      (
        m,
        chain.lookup(ps, 'Mesh ${_stem(m)} - Visible')?.value as bool? ?? true,
      ),
  ];
  final skeleton = fileOf(chain.lookup(ps, 'Skeleton File')?.value);
  // The rig is named after the prop that sets the meshes: the list, else the single mesh.
  final listDef = chain.lookup(ps, 'D3D Mesh List');
  final oneDef = chain.lookup(ps, 'D3D Mesh');
  final meshDef = (listDef?.value as List? ?? const []).isNotEmpty
      ? listDef
      : fileOf(oneDef?.value) != null
      ? oneDef
      : null;
  final meshProp = meshDef?.definedIn == null
      ? null
      : nameOf(meshDef!.definedIn!);
  final props = [
    for (final p in chain.parentsInOrder(ps)) nameOf(p) ?? hex64(p),
  ];
  final lower = props.map((p) => p.toLowerCase()).toSet();
  final kind = name.toLowerCase() == sceneName.toLowerCase()
      ? AgentKind.scene
      : skeleton != null && meshes.isNotEmpty
      ? AgentKind.character
      : meshes.isNotEmpty
      ? AgentKind.mesh
      : lower.contains('module_light.prop')
      ? AgentKind.light
      : lower.contains('module_camera.prop')
      ? AgentKind.camera
      : AgentKind.other;
  return SliceAgent(
    name: name,
    kind: kind,
    attachAgent: attach == null || attach.isEmpty ? null : attach,
    attachNode: node is MetaSymbol ? node.crc : 0,
    rotation: [for (final (i, v) in rot.indexed) finite(v, 'rotation $i')],
    translation: [
      for (final (i, v) in trans.indexed) finite(v, 'translation $i'),
    ],
    startVisible:
        chain.lookup(ps, 'Scene: Start Visibility')?.value as bool? ?? true,
    meshes: meshes,
    skeleton: skeleton,
    meshProp: meshProp,
    props: props,
    localProps: ps,
    scene: overlay,
  );
}
