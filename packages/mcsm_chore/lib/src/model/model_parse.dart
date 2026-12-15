// The parse of a chore's typed JSON mirror into its model.
part of 'model.dart';

// alloc-cold: a chore's load.
/// [ChoreData.fromJson] of the file in [scan], whose resources and agents
/// are decoded one at a time: the parse holds one resource's JSON, not the
/// file's.
ChoreData _choreOfScan(JsonScan scan) {
  final top = scan.skipWs(0);
  var root = top;
  scan.members(top, (key, s, e) {
    if (key == 'root') root = scan.isNull(s) ? top : s;
  });
  Object? type, name, flags, length;
  var extra = -1;
  scan.members(root, (key, s, e) {
    switch (key) {
      case r'$type':
        type = scan.decode(s, e);
      case 'mName':
        name = scan.decode(s, e);
      case 'mFlags':
        flags = scan.decode(s, e);
      case 'mLength':
        length = scan.decode(s, e);
      case r'$extra':
        extra = scan.isNull(s) ? -1 : s;
    }
  });
  if (type != 'Chore') throw const FormatException('not a Chore');
  var resources = -1, agents = -1;
  if (extra >= 0) {
    scan.members(extra, (key, s, e) {
      if (key == 'resources') resources = scan.isNull(s) ? -1 : s;
      if (key == 'agents') agents = scan.isNull(s) ? -1 : s;
    });
  }
  final rs = <ResourceData>[];
  if (resources >= 0) {
    scan.elements(resources, (s, e) {
      rs.add(_resource(scan.decode(s, e)! as Map<String, Object?>));
    });
  }
  final ags = <AgentData>[];
  if (agents >= 0) {
    scan.elements(agents, (s, e) {
      ags.add(_agent(scan.decode(s, e)! as Map<String, Object?>));
    });
  }
  return ChoreData._(
    name! as String,
    flags! as int,
    (length! as num).toDouble(),
    rs,
    ags,
  );
}

AgentData _agent(Map<String, Object?> a) => AgentData(
  a['mAgentName'] as String,
  (a['mResources'] as List).cast<int>(),
  Attachment.fromJson(a['mAttachment']),
  flags: a['mFlags'] as int? ?? 0,
  enabledRule: nonEmptyRule(a['mAgentEnabledRule']),
);

/// [rule] (a `Rule`'s typed mirror) unless it is empty as the exe tests it:
/// its conditions and actions both deep-empty (no items in the group or
/// any nested group). Null for an empty rule or a non-Rule value.
Map<String, Object?>? nonEmptyRule(Object? rule) {
  if (rule is! Map<String, Object?> || rule[r'$type'] != 'Rule') return null;
  bool deepEmpty(Object? g) {
    if (g is! Map) return true;
    final items = (g['mItems'] as Map?)?[r'$map'] as List? ?? const [];
    if (items.isNotEmpty) return false;
    return (g['mLogicGroups'] as List? ?? const []).every(deepEmpty);
  }

  return deepEmpty(rule['mConditions']) && deepEmpty(rule['mActions'])
      ? null
      : rule;
}

String _symName(Object? s) {
  if (s is! Map) return '$s';
  return (s['name'] as String?) ?? s[r'$sym'] as String;
}

Object? _value(String type, Object? v) {
  if (type == 'float') return (v as num).toDouble();
  if (type == 'Color' && v is List && v.length >= 4) {
    return [for (final c in v.take(4)) (c as num).toDouble()];
  }
  if ((type == 'Vector2' || type == 'Vector3' || type == 'Vector4') &&
      v is List &&
      v.every((c) => c is num)) {
    return [for (final c in v) (c as num).toDouble()];
  }
  if (type == 'Transform' && v is Map) {
    return Trs(_doubles(v['mRot']), _doubles(v['mTrans']));
  }
  if (type.startsWith('Handle<') && v is Map) {
    if (v[r'$handle'] == '0000000000000000') return null;
    return (v['file'] as String?) ?? v[r'$handle'];
  }
  if (type == 'Symbol') return _symName(v);
  if (type == 'unsigned__int64' && v is Map) return v[r'$u64'];
  if (type.startsWith('SoundEventName<') && v is Map) {
    final base = v['Baseclass_SoundEventNameBase'] as Map;
    return (base['mEventGuid'] as Map)[r'$sym'];
  }
  return v;
}

ResourceKind _kind(String? typeCrc, bool agentResource, int flags) {
  if (agentResource) {
    return flags & 0x10 != 0
        ? ResourceKind.blocking
        : flags & 0x800 != 0
        ? ResourceKind.pathBlocking
        : ResourceKind.agentProperties;
  }
  return switch (typeCrc) {
    TypeCrc.animation => ResourceKind.animation,
    TypeCrc.chore => ResourceKind.chore,
    TypeCrc.languageRes => ResourceKind.languageRes,
    TypeCrc.soundEvent => ResourceKind.soundEvent,
    TypeCrc.soundSnapshot => ResourceKind.soundSnapshot,
    TypeCrc.lookAt => ResourceKind.lookAt,
    _ => ResourceKind.other,
  };
}

ResourceData _resource(Map<String, Object?> r) {
  final name = r['mResName'] as Map;
  final handle = (r['mhObject'] as Map?) ?? const {};
  final flags = r['mFlags'] as int;
  final agentResource = r['mbIsAgentResource'] as bool;
  final typeCrc = switch (handle['typeCrc']) {
    final String t => Control._intern(t),
    _ => null,
  };
  final controls = <String, Control>{};
  final anim = r['mControlAnimation'] as Map?;
  final values = ((anim?[r'$extra'] as Map?)?['values'] as List?) ?? const [];
  Control? targeted;
  final poses = <SkeletonPoseControl>[];
  final paths = <PathBlockingControl>[];
  for (final v in values.cast<Map<String, Object?>>()) {
    if (v[r'$type'] == 'SkeletonPoseValue') {
      poses.add(SkeletonPoseControl.fromJson(v));
      continue;
    }
    if (v[r'$type'] == 'CompressedPathBlockingValue') {
      paths.add(PathBlockingControl.fromJson(v));
      continue;
    }
    // A class over a keyframed base that no descriptor names (telltale
    // unnamed_types.dart: Ep107 portalNetwork_16's kind-7 absoluteNode over
    // a KeyframedValue<Transform>, with two extra u64 tracks): its base is
    // the control; the extra tracks hold no samples.
    final keyed = '${v[r'$type']}'.startsWith('KeyframedValue<')
        ? v
        : v.entries
                      .where(
                        (e) => e.key.startsWith('Baseclass_KeyframedValue<'),
                      )
                      .map((e) => e.value)
                      .firstOrNull
                  as Map<String, Object?>? ??
              v;
    final c = Control.fromKeyframed(keyed);
    if (c.kind == 7 && c.name == 'absoluteNode') {
      targeted = c;
      continue;
    }
    // A T3Texture resource's values all carry the texture's name, one per
    // kind (0x10–0x1f: Move U/V, Scale, Texture, Visible, …).
    final k = c.kind;
    controls[k >= 0x10 && k <= 0x1f ? '${c.name}#$k' : c.name] = c;
  }
  final props = <String, Object?>{};
  final ps = r['mResourceProperties'] as Map?;
  for (final p
      in ((ps?['props'] as List?) ?? const []).cast<Map<String, Object?>>()) {
    final v = p['value'];
    props[_symName(p['key'])] = v is Map && v.containsKey(r'$map')
        ? {for (final e in (v[r'$map'] as List).cast<List>()) '${e[0]}': e[1]}
        : v;
  }
  final groups =
      (r['mResourceGroupInclude'] as Map?)?[r'$map'] as List? ?? const [];
  final extra = r[r'$extra'] as Map<String, Object?>?;
  final embeddedRoot = extra?['embedded'];
  final blocks = (r['mBlocks'] as List? ?? const []).cast<Map>();
  final parents = [
    for (final p in ((ps?['parents'] as List?) ?? const []).cast<Map>())
      if (p['file'] case final String f when f.isNotEmpty) f,
  ];
  // The empty ones are shared: most resources have no blocks, groups,
  // properties, parents, poses or paths.
  return ResourceData(
    blocks: blocks.isEmpty
        ? const []
        : [
            for (final b in blocks)
              (
                (b['mStartTime'] as num).toDouble(),
                (b['mEndTime'] as num).toDouble(),
              ),
          ],
    nameCrc: name[r'$sym'] as String,
    name: name['name'] as String?,
    file: handle['file'] as String?,
    handleCrc: (handle[r'$handle'] as String?) ?? '0000000000000000',
    typeCrc: typeCrc,
    kind: _kind(typeCrc, agentResource, flags),
    resLength: (r['mResLength'] as num).toDouble(),
    priority: r['mPriority'] as int,
    flags: flags,
    enabled: r['mbEnabled'] as bool,
    embedded: r['mbEmbedded'] as bool,
    embeddedChore:
        embeddedRoot is Map<String, Object?> &&
            embeddedRoot[r'$type'] == 'Chore'
        ? ChoreData.fromJson(embeddedRoot)
        : null,
    groupInclude: groups.isEmpty
        ? const {}
        : {
            for (final g in groups.cast<List>())
              '${g[0]}': (g[1] as num).toDouble(),
          },
    controls: controls,
    poses: poses.isEmpty ? const [] : poses,
    paths: paths.isEmpty ? const [] : paths,
    properties: props.isEmpty ? const {} : props,
    targetedBlocking: targeted,
    propertyParents: parents.isEmpty ? const [] : parents,
    targetingNames:
        switch (props['Chore Resource- Targeted Blocking Agent Names'] ??
        props['a0cdef2c704c1f56']) {
          final Map<String, Object?> v when v.containsKey('mSamples') =>
            Control.fromKeyframed(v),
          _ => null,
        },
  );
}
