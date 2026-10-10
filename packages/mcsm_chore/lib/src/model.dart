import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'curve.dart';

/// Handle type CRCs of chore resources (docs/formats/narrative.md "Chore").
abstract final class TypeCrc {
  static const animation = '774cfa08ca715d06';
  static const chore = '72b05ee52ab65857';
  static const languageRes = '3be17704e64cebda';
  static const soundEvent = '809da55341ab9e70';
  static const soundSnapshot = 'f9f4a9c47b852d14';
  static const lookAt = 'bc6b9f28cc33a947';
}

enum ResourceKind {
  animation,
  chore,
  languageRes,
  soundEvent,
  soundSnapshot,
  lookAt,

  /// `mbIsAgentResource` with flags 0x8: keyframed agent properties.
  agentProperties,

  /// `mbIsAgentResource` with flags 0x10: the `absoluteNode` mover track.
  blocking,
  other,
}

/// A Transform value: rotation (x, y, z, w) and translation.
class Trs {
  const Trs(this.rotation, this.translation);
  final List<double> rotation, translation;
}

/// One value of a resource's control animation, e.g. `Time`, `contribution`,
/// `Active Camera`.
class Control {
  Control(this.name, this.type, this.values, {String? crc, this.flags = 0})
    : crc = crc ?? name,
      floats = type == 'float'
          ? Curve([
              for (final k in values.keys)
                Key(k.time, (k.value as num).toDouble(), k.tangent),
            ])
          : null;

  /// From a mirrored `KeyframedValue<T>` object.
  factory Control.fromKeyframed(Map<String, Object?> v) {
    final t = v[r'$type'] as String;
    final m = RegExp(r'^KeyframedValue<(.*)>$').firstMatch(t);
    if (m == null) throw FormatException('control value type $t');
    final type = m.group(1)!;
    final base =
        (v['Baseclass_AnimatedValueInterface<T>']
                as Map)['Baseclass_AnimationValueInterfaceBase']
            as Map;
    final name = _symName(base['mName']);
    return Control(
      crc: (base['mName'] as Map?)?[r'$sym'] as String?,
      flags: base['mFlags'] as int? ?? 0,
      name,
      type,
      Curve([
        for (final s
            in (v['mSamples'] as List? ?? const [])
                .cast<Map<String, Object?>>())
          Key(
            (s['mTime'] as num).toDouble(),
            _value(type, s['mValue']),
            s['mTangentMode'] as int,
          ),
      ]),
    );
  }

  final String name, type;

  /// The value name's Symbol (16 hex), whether or not [name] is resolved.
  final String crc;

  /// The value's `mFlags`: the top byte is its kind, 0x10000 additive
  /// (research/2026-10-10/sp3/REPORT-mouth-mixing.md §6).
  final int flags;

  bool get additive => flags & 0x10000 != 0;

  /// The value kind (top byte): 1 Time, 2 contribution, 6 additive, 4 mover,
  /// 5 property, 7 targeted `absoluteNode` (never reaches agents), 33+ audio.
  int get kind => (flags >>> 24) & 0xFF;

  /// Flag 0x1: parked by the mixer (0x6b3710).
  bool get disabled => flags & 0x1 != 0;

  late final List<Curve<double>>? _translation = type != 'Transform'
      ? null
      : [
          for (var c = 0; c < 3; c++)
            Curve([
              for (final k in values.keys)
                if (k.value case final Trs v)
                  Key(k.time, v.translation[c], k.tangent),
            ]),
        ];

  /// A Transform control at [t]: translation per component by the float
  /// curve rules, rotation by nlerp across the segment (stepped holds); null
  /// when empty. INFERRED until `KeyframedValue<Transform>` is traced.
  Trs? transformAt(double t) {
    final tc = _translation;
    if (tc == null || values.isEmpty) return null;
    final keys = values.keys;
    final i = values.indexAt(t);
    List<double> rot(int k) => (keys[k].value as Trs).rotation;
    final List<double> r;
    if (i < 0) {
      r = rot(0);
    } else if (i >= keys.length - 1 || keys[i].tangent == 1) {
      r = rot(i);
    } else {
      final span = keys[i + 1].time - keys[i].time;
      final s = span <= 0 ? 1.0 : (t - keys[i].time) / span;
      final a = rot(i), b = rot(i + 1);
      final dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];
      final g = dot < 0 ? -s : s;
      final q = [for (var c = 0; c < 4; c++) a[c] * (1 - s) + b[c] * g];
      final n = math.sqrt(q.fold(0.0, (x, y) => x + y * y));
      r = [for (final x in q) x / n];
    }
    return Trs(r, [for (final c in tc) c.evalFloat(t)]);
  }

  final Curve<Object?> values;

  /// The same curve as doubles, for `float` controls.
  final Curve<double>? floats;
}

class ResourceData {
  ResourceData({
    required this.nameCrc,
    required this.name,
    required this.file,
    required this.handleCrc,
    required this.typeCrc,
    required this.kind,
    required this.resLength,
    required this.priority,
    required this.flags,
    required this.enabled,
    required this.embedded,
    required this.embeddedChore,
    required this.groupInclude,
    required this.controls,
    required this.properties,
  });

  final String nameCrc;
  final String? name, file, typeCrc;

  /// The handle's own CRC (`0000000000000000` for agent resources).
  final String handleCrc;
  final ResourceKind kind;
  final double resLength;
  final int priority, flags;
  final bool enabled, embedded;
  final ChoreData? embeddedChore;
  final Map<String, double> groupInclude;
  final Map<String, Control> controls;

  /// The resource PropertySet's own keys (name, or 16-hex when unresolved).
  final Map<String, Object?> properties;

  /// `Chore- Agent Name Remap` (`d3f307f7bc0feea8`): parent agent → nested agent.
  Map<String, String> get remap {
    final v =
        properties['Chore- Agent Name Remap'] ?? properties['d3f307f7bc0feea8'];
    return v is Map ? v.cast<String, String>() : const {};
  }
}

class AgentData {
  AgentData(this.name, this.resources, this.attachment, {this.flags = 0});
  final String name;
  final List<int> resources;

  /// `mFlags`: 4 keeps the agent without a scene match (0x7de0fe); 2 exempts
  /// its non-skeletal values from resource-group includes (0x7e04fe).
  final int flags;

  /// The agent's `mAttachment`, when `mbDoAttach` is set.
  final Attachment? attachment;
}

/// `ChoreAgent::Attachment`: attach the agent to [to]'s [node] while the
/// chore plays.
class Attachment {
  Attachment({
    required this.to,
    required this.node,
    required this.position,
    required this.rotation,
    required this.preserveWorldPos,
    required this.leaveAttached,
  });
  final String to, node;
  final List<double> position, rotation;
  final bool preserveWorldPos, leaveAttached;

  static Attachment? fromJson(Object? json) {
    if (json is! Map || json['mbDoAttach'] != true) return null;
    return Attachment(
      to: json['mAttachTo'] as String,
      node: json['mAttachToNode'] as String,
      position: _doubles(json['mAttachPos']),
      rotation: _doubles(json['mAttachQuat']),
      preserveWorldPos: json['mbAttachPreserveWorldPos'] as bool,
      leaveAttached: json['mbLeaveAttachedWhenComplete'] as bool,
    );
  }
}

List<double> _doubles(Object? v) =>
    (v as List).cast<num>().map((x) => x.toDouble()).toList();

/// A chore from the slice's typed JSON (SP2a mirror).
class ChoreData {
  ChoreData._(this.name, this.flags, this.length, this.resources, this.agents);

  /// Chore `mFlags & 8`: hold the last frame at the end (REPORT-chores §1).
  bool get endPause => flags & 8 != 0;

  final String name;
  final int flags;
  final double length;
  final List<ResourceData> resources;
  final List<AgentData> agents;

  /// Loads a chore JSON; a missing or malformed file is a [FormatException]
  /// naming it.
  static ChoreData load(String path) {
    final f = File(path);
    if (!f.existsSync()) throw FormatException('$path: missing chore JSON');
    try {
      return ChoreData.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
      );
    } on FormatException catch (e) {
      throw FormatException('$path: ${e.message}');
    } on Object catch (e) {
      throw FormatException('$path: malformed chore ($e)');
    }
  }

  /// From a whole JSON file (`{$file, root}`) or a bare Chore object.
  factory ChoreData.fromJson(Map<String, Object?> json) {
    final root = (json['root'] ?? json) as Map<String, Object?>;
    if (root[r'$type'] != 'Chore') throw const FormatException('not a Chore');
    final extra = (root[r'$extra'] as Map<String, Object?>?) ?? const {};
    return ChoreData._(
      root['mName'] as String,
      root['mFlags'] as int,
      (root['mLength'] as num).toDouble(),
      [
        for (final r
            in (extra['resources'] as List? ?? const [])
                .cast<Map<String, Object?>>())
          _resource(r),
      ],
      [
        for (final a
            in (extra['agents'] as List? ?? const [])
                .cast<Map<String, Object?>>())
          AgentData(
            a['mAgentName'] as String,
            (a['mResources'] as List).cast<int>(),
            Attachment.fromJson(a['mAttachment']),
            flags: a['mFlags'] as int? ?? 0,
          ),
      ],
    );
  }
}

String _symName(Object? s) {
  if (s is! Map) return '$s';
  return (s['name'] as String?) ?? s[r'$sym'] as String;
}

Object? _value(String type, Object? v) {
  if (type == 'float') return (v as num).toDouble();
  if (type == 'Transform' && v is Map) {
    return Trs(_doubles(v['mRot']), _doubles(v['mTrans']));
  }
  if (type.startsWith('Handle<') && v is Map) {
    if (v[r'$handle'] == '0000000000000000') return null;
    return (v['file'] as String?) ?? v[r'$handle'];
  }
  if (type == 'Symbol') return _symName(v);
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
  final typeCrc = handle['typeCrc'] as String?;
  final controls = <String, Control>{};
  final anim = r['mControlAnimation'] as Map?;
  final values = ((anim?[r'$extra'] as Map?)?['values'] as List?) ?? const [];
  for (final v in values.cast<Map<String, Object?>>()) {
    final c = Control.fromKeyframed(v);
    controls[c.name] = c;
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
  return ResourceData(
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
    groupInclude: {
      for (final g in groups.cast<List>()) '${g[0]}': (g[1] as num).toDouble(),
    },
    controls: controls,
    properties: props,
  );
}
