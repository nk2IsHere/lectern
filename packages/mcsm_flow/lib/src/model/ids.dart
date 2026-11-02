// Ids, symbols, handles and links of the flow format
// (docs/formats/port/flow.md).

/// The DlgObjID every S1 dlog uses for "no node" (named `_*_**_TheEnd_**_*_`);
/// the flow writes it as JSON null.
const int nullDlgObjId = 0x988d0903f713877b;

/// [v] as 16 lowercase hex digits (unsigned).
String hex64(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') +
    (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

/// 16 hex digits as a 64-bit int (values ≥ 2^63 come back negative).
int parseHex64(String s) {
  if (s.length != 16 || !_hex.hasMatch(s)) {
    throw FormatException('expected 16 hex digits', s);
  }
  return (int.parse(s.substring(0, 8), radix: 16) << 32) |
      int.parse(s.substring(8), radix: 16);
}

final _hex = RegExp(r'^[0-9a-fA-F]+$');

/// A DlgObjID as JSON: 16 hex digits, or null for [nullDlgObjId].
Object? idToJson(int id) => id == nullDlgObjId ? null : hex64(id);
int idFromJson(Object? j) => j == null ? nullDlgObjId : parseHex64(j as String);

/// A Symbol (CRC-64 of the lowercased name) with its name when known, in the
/// typed mirror's form `{"$sym": hex, "name": text}`. Equal by crc.
final class FlowSym {
  const FlowSym(this.crc, [this.name]);
  final int crc;
  final String? name;

  static const zero = FlowSym(0);

  factory FlowSym.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowSym(parseHex64(m[r'$sym'] as String), m['name'] as String?);
  }

  Map<String, Object?> toJson() => {r'$sym': hex64(crc), 'name': ?name};

  @override
  bool operator ==(Object other) => other is FlowSym && other.crc == crc;

  @override
  int get hashCode => crc.hashCode;

  @override
  String toString() => name ?? '#${hex64(crc)}';
}

/// A resource handle (CRC-64 of the file name) with the file when known; crc 0
/// is the null handle. JSON `{"$handle": hex, "file": name}`.
final class FlowHandle {
  const FlowHandle(this.crc, [this.file]);
  final int crc;
  final String? file;

  static const none = FlowHandle(0);

  bool get isNull => crc == 0;

  factory FlowHandle.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowHandle(
      parseHex64(m[r'$handle'] as String),
      m['file'] as String?,
    );
  }

  Map<String, Object?> toJson() => {r'$handle': hex64(crc), 'file': ?file};

  @override
  bool operator ==(Object other) => other is FlowHandle && other.crc == crc;

  @override
  int get hashCode => crc.hashCode;

  @override
  String toString() => file ?? '#${hex64(crc)}';
}

/// `DlgNodeLink`: a node id and its `mRequiredCCType` (1–3).
final class FlowLink {
  const FlowLink(this.id, this.cc);
  final int id;
  final int cc;

  static const none = FlowLink(nullDlgObjId, 1);

  bool get isNull => id == nullDlgObjId;

  factory FlowLink.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowLink(idFromJson(m['to']), m['cc'] as int);
  }

  Map<String, Object?> toJson() => {'to': idToJson(id), 'cc': cc};

  @override
  bool operator ==(Object other) =>
      other is FlowLink && other.id == id && other.cc == cc;

  @override
  int get hashCode => Object.hash(id, cc);

  @override
  String toString() => '→${isNull ? 'null' : hex64(id)}/cc$cc';
}
