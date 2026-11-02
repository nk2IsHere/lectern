/// `Scene: Location Info`: the agent's attachment — agent
/// name (empty: unattached), node Symbol (16 hex; [rootNode] is the agent's
/// root) and local transform in the Telltale frame. Every attach (scene, chore
/// `ChoreAgent::Attachment`, clip key, Lua `AgentAttach`) writes this property
/// and its handler re-parents the node (see
/// formats/telltale/engine-api/properties.md, "Engine key callbacks from
/// agent setup").
class LocationInfo {
  const LocationInfo(this.agent, this.node, this.rotation, this.translation);

  static const rootNode = '0000000000000000';

  final String agent, node;

  /// x y z w; x y z.
  final List<double> rotation, translation;

  bool get attached => agent.isNotEmpty;

  /// The same transform with no attachment (the node at the scene root).
  LocationInfo get detached =>
      LocationInfo('', rootNode, rotation, translation);

  /// From the slice shape (`$type` LocationInfo with `mAttachmentAgent`,
  /// `mAttachmentNode` {`$sym`}, `mInitialLocalTransform` {`mRot`, `mTrans`}).
  static LocationInfo? parse(Object? json) {
    if (json is! Map) return null;
    // Property values are never changed in place (a new Location Info is a
    // new map), and the world reads every agent's each frame: one parse per
    // map.
    return _parsed[json] ??= _parse(json);
  }

  static final _parsed = Expando<LocationInfo>('LocationInfo.parse');

  static LocationInfo _parse(Map json) {
    final node = switch (json['mAttachmentNode']) {
      {r'$sym': final String s} => s,
      final String s => s,
      _ => rootNode,
    };
    final t = json['mInitialLocalTransform'];
    List<double> list(Object? v, List<double> fallback) =>
        v is List ? [for (final x in v) (x as num).toDouble()] : fallback;
    return LocationInfo(
      json['mAttachmentAgent'] as String? ?? '',
      node,
      list(t is Map ? t['mRot'] : null, const [0, 0, 0, 1]),
      list(t is Map ? t['mTrans'] : null, const [0, 0, 0]),
    );
  }

  Map<String, Object?> toJson() => {
    r'$type': 'LocationInfo',
    'mAttachmentAgent': agent,
    'mAttachmentNode': {r'$sym': node},
    'mInitialLocalTransform': {
      r'$type': 'Transform',
      'mRot': rotation,
      'mTrans': translation,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is LocationInfo &&
      other.agent == agent &&
      other.node == node &&
      _same(other.rotation, rotation) &&
      _same(other.translation, translation);

  @override
  int get hashCode => Object.hash(
    agent,
    node,
    Object.hashAll(rotation),
    Object.hashAll(translation),
  );

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'LocationInfo($agent/$node, r $rotation, t $translation)';
}
