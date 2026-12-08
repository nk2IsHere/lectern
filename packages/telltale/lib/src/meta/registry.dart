import '../game/profile.dart';
import '../hash/crc64.dart';
import 'type_name.dart';
import 'types/extra_type_names.dart';
import 'types/generated/s1_types.g.dart';
import 'types/generated/s2_types.g.dart';
import 'types/member.dart';
import 'types/s2_alternate_types.dart';
import 'types/s2_versions.dart';
import 'types/unnamed_types.dart';

const _unblocked = {
  'bool',
  'Symbol',
  'Flags',
  'Vector2',
  'Vector3',
  'Vector4',
  'Quaternion',
  'Color',
  'Rect',
  'BoundingBox',
  'TRange<float>',
  // S1's and S2's language lookup maps store it inline (the MSV6 version
  // CRC of DlgIDSet needs it unblocked; formats/s2/data-files.md "`.llm`").
  'TRange<unsignedint>',
  'TRect<float>',
  'LightType',
  'EnumRenderLightmapUVGenerationType',
  'ToolProps',
  'EnumBase',
  'KeyframedValueInterface',
  // Empty IK bases with no class description: a ParticleInverseKinematics
  // resource stores no bytes for them (formats/s2/data-files.md "Chores").
  'InverseKinematicsBase',
  'InverseKinematicsDerived',
  'float',
  'double',
};

/// Types read by custom codecs (see codecs.dart) — describable without members.
const customCodecTypes = {
  'PropertySet',
  'ToolProps',
  'DependencyLoader<1>',
  'HandleBase',
  'JiraRecordManager',
  'DlgChildSet',
  'DlgConditionSet',
  'EnumBase',
  'KeyframedValueInterface',
};

/// Type descriptors for one season: members, versions, CRC64 → type name, blocking.
class MetaTypeRegistry {
  MetaTypeRegistry({
    required Map<String, int> versions,
    required Map<String, List<MemberDesc>> members,
    required Iterable<String> typeNames,
    Iterable<UnnamedType> unnamed = const [],
    Map<String, Map<int, List<MemberDesc>>> alternates = const {},
  }) : _alternates = alternates,
       _versions = {...versions, for (final u in unnamed) u.name: u.version},
       _members = {...members, for (final u in unnamed) u.name: u.members} {
    for (final n in [...typeNames, ...versions.keys]) {
      _names.putIfAbsent(crc64OfName(normType(n)), () => normType(n));
    }
    for (final u in unnamed) {
      _names[u.crc] = u.name;
      _crcs[u.name] = u.crc;
      if (!u.exeKnows) _exeUnknown.add(u.crc);
    }
  }

  static final MetaTypeRegistry s1 = MetaTypeRegistry(
    versions: s1TypeVersions,
    members: s1TypeMembers,
    typeNames: [...s1TypeNames, ...extraTypeNames],
    unnamed: s1UnnamedTypes,
  );

  /// Season 2's descriptors: TTK's season-2 list, with the versions S2's own
  /// class tables hold where that list is wrong or silent, and S1's choice
  /// for ambiguous nested types it doesn't name (tool/gen_meta_types.dart
  /// `--picks=tool/s2_picks.txt --fallback=...2015...`). S2 has no unnamed
  /// classes.
  static final MetaTypeRegistry s2 = MetaTypeRegistry(
    versions: {...s2TypeVersions, ...s2VersionFixes},
    members: s2TypeMembers,
    typeNames: [...s2TypeNames, ...extraTypeNames],
    alternates: s2AlternateTypes,
  );

  /// The registry of the traced exe that [game]'s season runs on.
  static MetaTypeRegistry of(GameProfile game) => switch (game.engine) {
    TracedExe.gameApp => s1,
    TracedExe.minecraft2 => s2,
  };

  final Map<String, int> _versions;
  final Map<String, Map<int, List<MemberDesc>>> _alternates;
  final Map<String, List<MemberDesc>> _members;
  final Map<int, String> _names = {};
  final Map<String, int> _crcs = {};
  final Set<int> _exeUnknown = {};

  /// Whether GameApp.exe has a description for the class of [crc64] (false
  /// only for the unnamed classes it can't load).
  bool exeKnows(int crc64) => !_exeUnknown.contains(crc64);

  static const _scriptEnum = [MemberDesc('mCurValue', 'String', 0)];

  List<MemberDesc>? membersOf(String type) {
    final t = normType(type);
    return _members[t] ?? (t.startsWith('ScriptEnum:') ? _scriptEnum : null);
  }

  int? versionOf(String type) => _versions[normType(type)];

  /// [type]'s members at a second shipped [version] beside [versionOf]'s,
  /// or null.
  List<MemberDesc>? alternateMembers(String type, int version) =>
      _alternates[normType(type)]?[version];
  String? typeNameOf(int crc64) => _names[crc64];

  /// The CRC64 a file stores for [type]: its name's hash, or an unnamed
  /// class's own CRC.
  int crcOfType(String type) => _crcs[normType(type)] ?? crc64OfName(type);

  bool isBlocked(String type, int memberFlags) {
    if (memberFlags & 0x2 != 0) return false;
    final t = normType(type);
    return !(_unblocked.contains(t) || intrinsicInts.containsKey(t));
  }

  /// Whether the reader knows how to read [type] (used to audit the descriptor table).
  bool canDescribe(String type, [Set<String>? visiting]) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t) ||
        mathFloats.containsKey(t) ||
        customCodecTypes.contains(t)) {
      return true;
    }
    if (const {
      'bool',
      'String',
      'Symbol',
      'Flags',
      'float',
      'double',
    }.contains(t)) {
      return true;
    }
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock' || base == 'Ptr') {
        return true;
      }
      if (listContainers.contains(base)) {
        return canDescribe(args.first, visiting);
      }
      if (mapContainers.contains(base)) {
        return canDescribe(args[0], visiting) && canDescribe(args[1], visiting);
      }
      if (base == 'SArray') return canDescribe(args.first, visiting);
    }
    return membersOf(t) != null;
  }
}
