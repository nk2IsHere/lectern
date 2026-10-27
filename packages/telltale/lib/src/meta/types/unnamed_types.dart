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

/// S1's unnamed classes.
///
/// `691c7ae3b992f499` (version `69aba9f4`): one Animation value, the kind-7
/// targeted `absoluteNode` of `env_labMesaUnderground_cs_portalNetwork_16`'s
/// path-blocking control animation (Ep107; the only value of its type in
/// the whole install). Its bytes: a blocked `KeyframedValue<Transform>`
/// base, then two blocked `KeyframedValue<unsigned__int64>` (whose
/// descriptors the file's class table lists right after it), all three
/// without samples. Member names below are ours. [LOCAL]
///
/// The exe can't load the chore: `ChoreGetLength` gives 0 (its neighbours
/// 15 and 17: 7 and 16.273 s), `ChoreGetAgents` nil, and the exchange
/// that names it plays an unnamed chore at 9900 for two frames with no
/// lines, as for an exchange with no chore [ORACLE 2026-10-27, VM 1,
/// data/reference/oracle/ep107-bringup].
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
