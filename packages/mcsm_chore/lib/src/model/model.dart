import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../clip/quat.dart';
import '../clip/skeleton_pose.dart';
import '../mix/path_blocking.dart';
import '../slice/json_scan.dart';
import 'chore_changes.dart';
import 'chore_fixes.dart';
import 'clip_seams.dart';
import 'curve.dart';
import 'line_fixes.dart' show lineOverlap;
import 'symbol.dart';

part 'model_parse.dart';

/// Handle type CRCs of chore resources (see formats/telltale/chore.md,
/// "Resource kinds").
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

  /// `mbIsAgentResource` with flags 0x800 (`<agent> path blocking`): a walk
  /// path ([ResourceData.paths]) at priority 90000.
  pathBlocking,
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
  // alloc-cold: a control's load.
  /// A `float` control whose values are all doubles keeps one curve as
  /// [values] and [floats].
  factory Control(
    String name,
    String type,
    Curve<Object?> values, {
    String? crc,
    int flags = 0,
  }) {
    final doubles = type == 'float' ? values.asDoubles() : null;
    final floats = type == 'float'
        ? doubles ??
              Curve([
                for (var i = 0; i < values.length; i++)
                  Key(
                    values.timeAt(i),
                    (values.valueAt(i) as num).toDouble(),
                    values.tangentAt(i),
                  ),
              ])
        : null;
    return Control._(
      _intern(name),
      _intern(type),
      doubles ?? values,
      floats,
      crc: crc == null ? null : _intern(crc),
      flags: flags,
    );
  }

  Control._(
    this.name,
    this.type,
    this.values,
    this.floats, {
    String? crc,
    this.flags = 0,
  }) : crc = crc ?? name;

  /// [s], or an equal string kept before: the names and types of controls
  /// repeat in every resource.
  static String _intern(String s) {
    final had = _strings[s];
    if (had != null) return had;
    if (_strings.length < 8192) _strings[s] = s;
    return s;
  }

  static final _strings = <String, String>{};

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

  // alloc-cold: a chore's load.
  /// This control with other [keys].
  Control withKeys(List<Key<Object?>> keys) =>
      Control(name, type, Curve(keys), crc: crc, flags: flags);

  final String name, type;

  /// The value name's Symbol (16 hex), whether or not [name] is resolved.
  final String crc;

  /// The value's `mFlags`: the top byte is its kind, 0x10000 additive (see
  /// formats/telltale/chore-values.md, "Value kinds").
  final int flags;

  bool get additive => flags & 0x10000 != 0;

  /// The value kind (top byte): 1 Time, 2 contribution, 6 additive, 4 mover,
  /// 5 property, 7 targeted `absoluteNode` (never reaches agents), 33+ audio.
  int get kind => (flags >>> 24) & 0xFF;

  /// Flag 0x1: parked by the mixer (see formats/telltale/chore-mixing.md,
  /// "The list order of a mixer").
  bool get disabled => flags & 0x1 != 0;

  late final List<Curve<double>>? _translation = type != 'Transform'
      ? null
      : [
          for (var c = 0; c < 3; c++)
            Curve([
              for (var i = 0; i < values.length; i++)
                if (values.valueAt(i) case final Trs v)
                  Key(values.timeAt(i), v.translation[c], values.tangentAt(i)),
            ]),
        ];

  /// The channel count of a vector-valued control (`KeyframedValue<Color>`,
  /// `<Vector2>`, `<Vector3>`, `<Vector4>`), else 0.
  static int _channels(String type) => switch (type) {
    'Color' || 'Vector4' => 4,
    'Vector3' => 3,
    'Vector2' => 2,
    _ => 0,
  };

  late final List<Curve<double>>? _colors = _channels(type) == 0
      ? null
      : [
          for (var c = 0; c < _channels(type); c++)
            Curve([
              for (var i = 0; i < values.length; i++)
                if (values.valueAt(i) case final List<double> v)
                  Key(
                    values.timeAt(i),
                    c < v.length ? v[c] : 0.0,
                    values.tangentAt(i),
                  ),
            ]),
        ];

  /// Whether this is a vector-valued control (Color, Vector2/3/4): float
  /// channels, each sampled and mixed by the float rules, as the exe
  /// interpolates `KeyframedValue<Vector3>` [ORACLE ep106
  /// obj_paintingRabbit Render Axis Scale].
  bool get isColor => _colors != null;

  /// The curves of a vector-valued control's channels, null for any other.
  List<Curve<double>>? get channelCurves => _colors;

  /// The chore engine's key slot and value kind of this value, -1 before
  /// its first mix.
  int valueSlot = -1, valueKind = -1;

  /// The first row of this value's curves in the curves' table of
  /// [curveOwner], -1 before its first mix there.
  int curveRow = -1;
  Object? curveOwner;

  /// A vector control at [t] (Color: [r, g, b, a]; Vector3: [x, y, z]), each
  /// channel by the float rules.
  List<double>? colorAt(double t) {
    final cs = _colors;
    if (cs == null || values.isEmpty) return null;
    return [for (final c in cs) c.evalFloat(t)];
  }

  /// A Transform control at [t] (`KeyframedValue<Transform>`): ends hold; a
  /// linear segment (lo linear, hi stepped or linear) lerps translation and
  /// slerps rotation (not renormalised); a stepped lo holds; anything else is
  /// uniform Catmull-Rom, translation by the float rules and rotation by the
  /// nlerp pyramid. Null when empty (see formats/telltale/chore-values.md,
  /// "`KeyframedValue<Transform>`").
  Trs? transformAt(double t) {
    final tc = _translation;
    final keys = values;
    if (tc == null || keys.isEmpty) return null;
    List<double> rot(int k) => (keys.valueAt(k) as Trs).rotation;
    final translation = [for (final c in tc) c.evalFloat(t)];
    final lo = values.indexAt(t);
    if (lo < 0) return Trs(rot(0), translation);
    if (lo >= keys.length - 1) return Trs(rot(lo), translation);
    final hi = lo + 1;
    final span = keys.timeAt(hi) - keys.timeAt(lo);
    // A gap of at most 1e-4 s holds the earlier key (its 1/(next − time) is
    // taken as 0, as for floats).
    final u = (span <= keyGapEpsilon ? 0.0 : (t - keys.timeAt(lo)) / span)
        .clamp(0.0, 1.0);
    final lm = keys.tangentAt(lo), hm = keys.tangentAt(hi);
    if (lm == 2 && (hm == 1 || hm == 2)) {
      return Trs(qslerp(rot(lo), rot(hi), u), translation);
    }
    if (lm == 1) return Trs(rot(lo), translation);
    final p0 = lm == 4
        ? rot(hi)
        : lm == 3
        ? rot(lo > 0 ? lo - 1 : lo)
        : qslerp(rot(hi), rot(lo), 2);
    final p3 = hm == 4
        ? rot(lo)
        : hm == 3
        ? rot(hi + 1 < keys.length ? hi + 1 : hi)
        : qslerp(rot(lo), rot(hi), 2);
    return Trs(qcatmullRom(p0, rot(lo), rot(hi), p3, u), translation);
  }

  /// [transformAt] into [out] (rotation x, y, z, w, then translation x, y,
  /// z) with the same arithmetic, on scratch storage; false where it gives
  /// null (perf: a Trs, its lists and boxed doubles per value a frame).
  bool transformInto(double t, Float64List out) {
    final tc = _translation;
    final keys = values;
    if (tc == null || keys.isEmpty) return false;
    for (var c = 0; c < 3; c++) {
      out[4 + c] = tc[c].evalFloat(t);
    }
    final lo = keys.indexAt(t);
    if (lo < 0) return _rotInto(keys.valueAt(0), out, 0);
    if (lo >= keys.length - 1) return _rotInto(keys.valueAt(lo), out, 0);
    final hi = lo + 1;
    final span = keys.timeAt(hi) - keys.timeAt(lo);
    final u = (span <= keyGapEpsilon ? 0.0 : (t - keys.timeAt(lo)) / span)
        .clamp(0.0, 1.0);
    final lm = keys.tangentAt(lo), hm = keys.tangentAt(hi);
    final a = (keys.valueAt(lo) as Trs).rotation;
    final b = (keys.valueAt(hi) as Trs).rotation;
    if (lm == 2 && (hm == 1 || hm == 2)) {
      qslerpInto(a, b, u, out, 0);
      return true;
    }
    if (lm == 1) return _rotInto(keys.valueAt(lo), out, 0);
    final q = _quatScratch;
    if (lm == 4) {
      _copy4(b, q, 0);
    } else if (lm == 3) {
      _copy4((keys.valueAt(lo > 0 ? lo - 1 : lo) as Trs).rotation, q, 0);
    } else {
      qslerpInto(b, a, 2, q, 0);
    }
    if (hm == 4) {
      _copy4(a, q, 4);
    } else if (hm == 3) {
      _copy4(
        (keys.valueAt(hi + 1 < keys.length ? hi + 1 : hi) as Trs).rotation,
        q,
        4,
      );
    } else {
      qslerpInto(a, b, 2, q, 4);
    }
    qcatmullRomInto(q, a, b, u, out);
    return true;
  }

  static bool _rotInto(Object? trs, Float64List out, int at) {
    _copy4((trs as Trs).rotation, out, at);
    return true;
  }

  static void _copy4(List<double> q, Float64List out, int at) {
    out[at] = q[0];
    out[at + 1] = q[1];
    out[at + 2] = q[2];
    out[at + 3] = q[3];
  }

  /// [transformInto]'s outer Catmull-Rom knots (p0, then p3).
  static final _quatScratch = Float64List(8);

  final Curve<Object?> values;

  /// The same curve as doubles, for `float` controls.
  final Curve<double>? floats;

  /// A `KeyframedValue<LocationInfo>`'s local transforms as a Transform
  /// control, for [locationAt].
  late final Control? _locationTransforms = type != 'LocationInfo'
      ? null
      : Control(
          name,
          'Transform',
          Curve([
            for (var i = 0; i < values.length; i++)
              Key(
                values.timeAt(i),
                _locationTrs(values.valueAt(i)),
                values.tangentAt(i),
              ),
          ]),
        );

  static Trs _locationTrs(Object? v) {
    final t = v is Map ? v['mInitialLocalTransform'] : null;
    return t is Map
        ? Trs(_doubles(t['mRot']), _doubles(t['mTrans']))
        : const Trs([0, 0, 0, 1], [0, 0, 0]);
  }

  /// A LocationInfo control at [t]: between two keys on the same agent and
  /// node the local transform is interpolated by the Transform rules
  /// ([transformAt]); across an attachment change, and outside the keys, it
  /// steps [ORACLE ep102 ForestTile env_forestTile_cs_Enter_60].
  Object? locationAt(double t) {
    final lc = _locationTransforms;
    final keys = values;
    if (lc == null || keys.isEmpty) return values.step(t);
    final lo = values.indexAt(t);
    if (lo < 0 || lo >= keys.length - 1) return values.step(t);
    final a = keys.valueAt(lo), b = keys.valueAt(lo + 1);
    if (a is! Map || b is! Map) return values.step(t);
    if (a['mAttachmentAgent'] != b['mAttachmentAgent'] ||
        _nodeOf(a) != _nodeOf(b)) {
      return values.step(t);
    }
    final trs = lc.transformAt(t);
    if (trs == null) return values.step(t);
    return {
      ...a,
      'mInitialLocalTransform': {
        r'$type': 'Transform',
        'mRot': trs.rotation,
        'mTrans': trs.translation,
      },
    };
  }

  static Object? _nodeOf(Map v) => switch (v['mAttachmentNode']) {
    {r'$sym': final Object s} => s,
    final Object s => s,
    _ => null,
  };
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
    this.blocks = const [],
    this.targetedBlocking,
    this.targetingNames,
    this.propertyParents = const [],
    this.poses = const [],
    this.paths = const [],
    this.playsOut = false,
  });

  // alloc-cold: a chore's load with a mod.
  /// This sound with another [event], [length], [blocks] or [controls] and
  /// [playsOut].
  ResourceData withSound({
    String? event,
    double? length,
    List<(double, double)>? blocks,
    Map<String, Control>? controls,
    bool playsOut = false,
  }) => ResourceData(
    nameCrc: event ?? nameCrc,
    name: event == null ? name : null,
    file: file,
    handleCrc: handleCrc,
    typeCrc: typeCrc,
    kind: kind,
    resLength: length ?? resLength,
    priority: priority,
    flags: flags,
    enabled: enabled,
    embedded: embedded,
    embeddedChore: embeddedChore,
    groupInclude: groupInclude,
    controls: controls ?? this.controls,
    properties: properties,
    blocks: blocks ?? this.blocks,
    targetedBlocking: targetedBlocking,
    targetingNames: targetingNames,
    propertyParents: propertyParents,
    poses: poses,
    paths: paths,
    playsOut: playsOut,
  );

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

  /// [controls]' values in order, for the per-frame walks (perf: iterating
  /// the map's values allocates an iterable and an iterator each time).
  late final List<Control> controlList = controls.values.toList(
    growable: false,
  );

  /// The control animation's `SkeletonPoseValue`s (kind 8): per-bone poses
  /// that enter the agent's skeleton pose mixer at this resource's priority.
  /// Kept apart from [controls] (not keyframed; every S1 one is named
  /// `SkeletonPose`).
  final List<SkeletonPoseControl> poses;

  /// The control animation's `CompressedPathBlockingValue`s (kind 4,
  /// `pathDistanceNode`): the chore editor's walk paths. They sit on path
  /// blocking agent resources (mFlags 0x800, named `<agent> path blocking`)
  /// and on chore resources embedding an empty `<chore>_<agent>_Loco.chore`
  /// (mFlags 0, an empty `Time` track). They reach the agent's Mover
  /// through their own per-name mixer. Kept apart from [controls] (not plain
  /// keyframed values).
  final List<PathBlockingControl> paths;

  /// The resource PropertySet's own keys (name, or 16-hex when unresolved).
  final Map<String, Object?> properties;

  /// `mResourceProperties`' parent props (files): their keys are the
  /// defaults of [properties] (e.g. `module_procedual_look_at.prop`).
  final List<String> propertyParents;

  /// The control animation's kind-7 `absoluteNode`: the targeted-blocking
  /// frame T that wraps this resource's non-additive clip movers (T ∘ clip;
  /// see formats/telltale/chore-values.md, "Clip movers and targeted
  /// blocking"). Kept apart from [controls], where it would collide with a
  /// kind-4 `absoluteNode` by name. Only a mod's change at the load sets it
  /// anew.
  Control? targetedBlocking;

  /// `Chore Resource- Targeted Blocking Agent Names` (a0cdef2c704c1f56): a
  /// stepped u64 track; T applies only where it equals the agent's parent
  /// symbol.
  final Control? targetingNames;

  /// `mBlocks` as (mStartTime, mEndTime) in chore time: when a sound resource
  /// triggers.
  final List<(double, double)> blocks;

  /// Whether the end of the chore leaves the last part of the sound playing,
  /// up to [lineOverlap] seconds. No sound of the game has it.
  final bool playsOut;

  /// Each control value's `GetMaxTime`: a keyframed value's last sample time,
  /// 0 without samples (also a CompressedPathBlockingValue's base samples); a
  /// SkeletonPoseValue 0 (see formats/telltale/chore.md, "Chore length").
  /// (Values the mirror keys by name collapse to one.)
  Iterable<double> get valueMaxTimes sync* {
    double last(Control c) =>
        c.values.isEmpty ? 0 : c.values.timeAt(c.values.length - 1);
    for (final c in controls.values) {
      yield last(c);
    }
    if (targetedBlocking case final t?) yield last(t);
    for (final p in paths) {
      yield last(p.path);
    }
    for (final _ in poses) {
      yield 0;
    }
  }

  /// `KeyframedValue<T>::AddSample` on the control value named [name] (found
  /// by Symbol, any type), created as a [type] value with [newFlags] when
  /// missing (`ChoreAddAttachmentKey`; see formats/telltale/chore-values.md,
  /// "Adding samples"). The key
  /// goes in time order; tangent 0 becomes 2. Equal times keep insertion
  /// order (the exe's insertion sort below 33 samples; above, std::sort).
  void addSample(
    String name,
    String type,
    double time,
    Object? value, {
    required int tangent,
    required int newFlags,
  }) {
    final crc = symbolOf(name);
    final cur = controls.values.where((c) => c.crc == crc).firstOrNull;
    final keys = [
      ...?cur?.values.keys,
      Key<Object?>(time, value, tangent == 0 ? 2 : tangent),
    ];
    // A stable insertion: the new key after every key at or before [time].
    final k = keys.removeLast();
    var at = keys.length;
    while (at > 0 && keys[at - 1].time > time) {
      at--;
    }
    keys.insert(at, k);
    if (cur != null) controls.remove(cur.name);
    final c = Control(
      cur?.name ?? name,
      cur?.type ?? type,
      Curve(keys),
      crc: crc,
      flags: cur?.flags ?? newFlags,
    );
    controls[c.name] = c;
  }

  /// `Chore Resource- Enabled Rule` (`eb5c378a30aab3cc`), the `Rule`'s typed
  /// mirror, when it isn't empty: AddResources skips the resource at
  /// instancing when `Rule::TestConditions` is false. Null for an empty rule
  /// (conditions and actions deep-empty), never tested (see
  /// formats/telltale/chore.md, "Runtime basics").
  late final Map<String, Object?>? enabledRule = nonEmptyRule(
    properties['Chore Resource- Enabled Rule'] ??
        properties['eb5c378a30aab3cc'],
  );

  /// `Chore- Agent Name Remap` (`d3f307f7bc0feea8`): parent agent → nested agent.
  Map<String, String> get remap {
    final v =
        properties['Chore- Agent Name Remap'] ?? properties['d3f307f7bc0feea8'];
    return v is Map ? v.cast<String, String>() : const {};
  }
}

class AgentData {
  AgentData(
    this.name,
    this.resources,
    this.attachment, {
    this.flags = 0,
    this.enabledRule,
  });
  final String name;
  final List<int> resources;

  /// `mAgentEnabledRule` (the `Rule`'s typed mirror) when it isn't empty:
  /// CreateAgents instances the agent only when `Rule::TestConditions` is
  /// true.
  final Map<String, Object?>? enabledRule;

  /// `mFlags`: 4 keeps the agent without a scene match; 2 exempts its
  /// non-skeletal values from resource-group includes.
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

/// A chore from the slice's typed JSON mirror.
class ChoreData {
  ChoreData._(this.name, this.flags, this.length, this.resources, this.agents)
    : fileLength = length {
    for (final r in resources) {
      r.embeddedChore?.owner = this;
    }
  }

  // alloc-cold: a chore's load.
  /// Closes the seams of this chore and of the chores that its resources
  /// embed, and applies the rules of [fixChore] before with [fixes], those for
  /// [quickCuts] among them. Returns this chore.
  ChoreData _held({bool fixes = false, bool quickCuts = false}) {
    if (fixes) fixChore(this, settle: quickCuts);
    holdClipSeams(resources, [for (final a in agents) a.resources]);
    for (final r in resources) {
      r.embeddedChore?._held(fixes: fixes, quickCuts: quickCuts);
    }
    return this;
  }

  /// The changes of mods that did not fit this chore's data, a line each.
  List<String> leftOut = const [];

  /// The times of the switches that [settleAtCuts] left where they are, from
  /// the first. Empty without quick cuts.
  Float64List switches = _noTimes;

  /// The times at which the shot changes, from the first. Empty without quick
  /// cuts.
  Float64List cuts = _noTimes;
  static final _noTimes = Float64List(0);

  /// The chore whose resource embeds this one (null for a file's root).
  ChoreData? owner;

  /// The embedded cut named [crc] among the root owner's resources: an owner
  /// resource with mFlags & 0x1000 whose mResName is [crc]. Master cuts
  /// reference sibling cuts this way (mFlags 0x2000, no file, no embedded
  /// chore). The exe registers named embedded chores in the object cache by
  /// mResName at load; that the master cut's handle resolves through it is
  /// [INF] (see formats/telltale/chore.md, "Master cuts").
  ChoreData? cutNamed(String crc) {
    var root = this;
    for (var o = owner; o != null; o = o.owner) {
      root = o;
    }
    ChoreData? search(ChoreData c) {
      for (final r in c.resources) {
        final e = r.embeddedChore;
        if (e == null) continue;
        if (r.flags & 0x1000 != 0 && r.nameCrc == crc) return e;
        if (search(e) case final hit?) return hit;
      }
      return null;
    }

    return search(root);
  }

  /// Chore `mFlags & 8`: hold the last frame at the end.
  bool get endPause => flags & 8 != 0;

  /// Whether an agent of this chore, or of a chore its resources embed
  /// (this chore at depth 0, down to depth [maxDepth] − 1), is named
  /// [lower] (lower-cased). The names are collected once per depth (the
  /// data is fixed; perf).
  bool hasAgentNamed(String lower, {int maxDepth = 8}) =>
      (_agentNames[maxDepth] ??= _collectAgentNames(
        this,
        0,
        maxDepth,
        <String>{},
      )).contains(lower);

  final _agentNames = <int, Set<String>>{};

  static Set<String> _collectAgentNames(
    ChoreData d,
    int depth,
    int maxDepth,
    Set<String> out,
  ) {
    if (depth >= maxDepth) return out;
    for (final a in d.agents) {
      out.add(a.name.toLowerCase());
    }
    for (final r in d.resources) {
      if (r.embeddedChore case final e?) {
        _collectAgentNames(e, depth + 1, maxDepth, out);
      }
    }
    return out;
  }

  /// `Chore::GetMasterCut`, which `Chore::Play` runs: the first resource with
  /// mFlags & 0x4000 (master cut; mbEnabled is not tested) — its embedded
  /// chore — else this chore. A cut chore (mFlags & 0x40) would redirect to
  /// its owner; a file's root chore plays as itself. The String is a problem
  /// when a 0x4000 resource has no embedded chore.
  (ChoreData, String?) get masterCut {
    for (final r in resources) {
      if (r.flags & 0x4000 == 0) continue;
      final e = r.embeddedChore;
      return e == null
          ? (this, 'master cut ${r.nameCrc} has no embedded chore')
          : (e, null);
    }
    return (this, null);
  }

  final String name;
  final int flags;

  /// `mLength` (+0x20). Lua changes it ([setLength]); a controller takes
  /// it when the chore plays (existing controllers keep theirs).
  double length;

  /// [length] as the file has it (a snapshot keeps the changed ones).
  final double fileLength;

  /// Whether Lua changed this chore (its length, an agent removed, a key
  /// added: game state on the parsed object), and who hears of it the
  /// first time (the slice's cache, which then holds it for good: a parsed
  /// chore no one changed can be let go and parsed again).
  bool edited = false;
  void Function(ChoreData chore)? onEdited;

  /// Lua changed this chore ([edited]).
  void markEdited() {
    if (edited) return;
    edited = true;
    onEdited?.call(this);
  }

  final List<ResourceData> resources;
  final List<AgentData> agents;

  /// `Chore::GetComputedLength`: the latest of every enabled
  /// resource's last block end (`mBlocks` +0x94, only the last block) and
  /// its control values' max times ([ResourceData.valueMaxTimes]), from 0.
  double get computedLength {
    var len = 0.0;
    for (final r in resources) {
      if (!r.enabled) continue;
      if (r.blocks.isNotEmpty && len - r.blocks.last.$2 < 0) {
        len = r.blocks.last.$2;
      }
      for (final t in r.valueMaxTimes) {
        if (len - t < 0) len = t;
      }
    }
    return len;
  }

  /// `Chore::SetLength` (`ChoreSetLength`): [len] > 0 is the
  /// length; −2 the computed length; any other value (≤ 0, NaN) the larger
  /// of the old and the computed length.
  void setLength(double len) {
    markEdited();
    if (len > 0) {
      length = len;
      return;
    }
    final old = length;
    final computed = computedLength;
    length = computed;
    if (len == -2 || len.isNaN) return;
    if (old > computed) length = old;
  }

  /// `Chore::FindAgent`: the index of the agent whose name
  /// Symbol is [name]'s (case-insensitive), or −1.
  int findAgent(String name) {
    final crc = symbolKey(name);
    for (var i = 0; i < agents.length; i++) {
      if (symbolKey(agents[i].name) == crc) return i;
    }
    return -1;
  }

  /// The first resource whose `mResName` is [name]'s Symbol: an agent's
  /// properties resource is named after the agent (`ChoreAgent`).
  ResourceData? resourceNamed(String name) {
    final crc = symbolOf(name);
    for (final r in resources) {
      if (r.nameCrc == crc) return r;
    }
    return null;
  }

  /// A chore with no agents and no resources, built at run time (a dialog
  /// Exchange's generated chore: the `Chore` ctor, then `SetLength(100)` and
  /// `SetLength(-1)`, the computed length, 0 with no resources).
  factory ChoreData.empty(String name) => ChoreData._(name, 0, 0, [], []);

  // alloc-cold: once per line.
  /// A chore of [seconds] in which its one agent `speaker` says the voice line
  /// whose resource is named [line], with its lip sync.
  factory ChoreData.ofLine(String name, String line, double seconds) =>
      ChoreData._(
        name,
        0,
        seconds,
        [
          ResourceData(
            nameCrc: line,
            name: null,
            file: null,
            handleCrc: line,
            typeCrc: TypeCrc.languageRes,
            kind: ResourceKind.languageRes,
            resLength: seconds,
            priority: 1,
            flags: 0,
            enabled: true,
            embedded: false,
            embeddedChore: null,
            groupInclude: const {},
            controls: const {},
            properties: const {},
            blocks: [(0, seconds)],
          ),
        ],
        [
          AgentData('speaker', const [0], null),
        ],
      );

  /// Loads a chore JSON; a missing or malformed file is a [FormatException]
  /// naming it. [changes] are those of the mods for this chore. With [fixes]
  /// the rules of Original Game Fixes apply ([fixChore]), and with [quickCuts]
  /// also those for shots that show at once.
  /// Without [seams] the keys stay as the file has them ([holdClipSeams]).
  static ChoreData load(
    GameFile f, {
    List<ChoreChange>? changes,
    bool fixes = false,
    bool quickCuts = false,
    bool seams = true,
  }) {
    final OwnedBytes bytes;
    try {
      // Freed once parsed: the chore keeps none of the file's bytes.
      bytes = f.readOwned();
    } on Object {
      throw FormatException('$f: missing chore JSON');
    }
    try {
      final chore = _choreOfScan(JsonScan(bytes.bytes));
      if (changes != null) chore.leftOut = applyChoreChanges(chore, changes);
      return seams ? chore._held(fixes: fixes, quickCuts: quickCuts) : chore;
    } on FormatException catch (e) {
      throw FormatException('$f: ${e.message}');
    } on Object catch (e) {
      throw FormatException('$f: malformed chore ($e)');
    } finally {
      bytes.free();
    }
  }

  /// From a whole JSON file (`{$file, root}`) or a bare Chore object.
  factory ChoreData.fromJson(Map<String, Object?> json) =>
      ChoreData._parse(json)._held();

  /// A chore as [ChoreData.fromJson] reads it, with its seams open.
  factory ChoreData._parse(Map<String, Object?> json) {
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
          _agent(a),
      ],
    );
  }
}
