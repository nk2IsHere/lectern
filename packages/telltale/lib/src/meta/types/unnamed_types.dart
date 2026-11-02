import 'member.dart';

/// A class a shipped file names only by its type CRC64: no reference
/// database lists it and GameApp.exe holds no type string that hashes to it.
/// [name] is ours (the file's CRC and JSON `$type`); [members] come from
/// parsing the shipped bytes exactly.
class UnnamedType {
  const UnnamedType(
    this.crc,
    this.name,
    this.version,
    this.members, {
    this.exeKnows = true,
  });
  final int crc;
  final String name;
  final int version;
  final List<MemberDesc> members;

  /// Whether GameApp.exe can load a file holding this class.
  final bool exeKnows;
}

/// S1's unnamed classes (see formats/telltale/archives.md, "S1's unnamed
/// class").
///
/// `691c7ae3b992f499` (version `69aba9f4`): one Animation value in Ep107's
/// `env_labMesaUnderground_cs_portalNetwork_16`, a blocked
/// `KeyframedValue<Transform>` base and two blocked
/// `KeyframedValue<unsigned__int64>`, all three without samples. Member
/// names below are ours [LOCAL]. The exe can't load that chore
/// [ORACLE ep107 cs_portalNetwork_16].
const s1UnnamedTypes = <UnnamedType>[
  UnnamedType(0x691c7ae3b992f499, 'Unnamed_691c7ae3b992f499', 0x69aba9f4, [
    MemberDesc(
      'Baseclass_KeyframedValue<Transform>',
      'KeyframedValue<Transform>',
      0x10,
    ),
    MemberDesc('mUnknownKeys0', 'KeyframedValue<unsigned__int64>', 0x0),
    MemberDesc('mUnknownKeys1', 'KeyframedValue<unsigned__int64>', 0x0),
  ], exeKnows: false),
];
