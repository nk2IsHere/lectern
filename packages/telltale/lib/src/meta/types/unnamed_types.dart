import 'member.dart';

/// A class a shipped file names only by its type CRC64: no reference
/// database lists it and GameApp.exe holds no type string that hashes to it.
/// [name] is ours (the file's CRC and JSON `$type`); [members] come from
/// parsing the shipped bytes exactly.
class UnnamedType {
  const UnnamedType(this.crc, this.name, this.version, this.members);
  final int crc;
  final String name;
  final int version;
  final List<MemberDesc> members;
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
const s1UnnamedTypes = <UnnamedType>[
  UnnamedType(0x691c7ae3b992f499, 'Unnamed_691c7ae3b992f499', 0x69aba9f4, [
    MemberDesc(
      'Baseclass_KeyframedValue<Transform>',
      'KeyframedValue<Transform>',
      0x10,
    ),
    MemberDesc('mUnknownKeys0', 'KeyframedValue<unsigned__int64>', 0x0),
    MemberDesc('mUnknownKeys1', 'KeyframedValue<unsigned__int64>', 0x0),
  ]),
];
