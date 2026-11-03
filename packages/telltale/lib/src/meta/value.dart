import 'dart:typed_data';

/// Lossless in-memory form of a MetaStream value. Primitives are Dart values:
/// int (all integer intrinsics except unsigned 64-bit → [MetaU64]), double, bool,
/// String; math tuples (Vector2/3/4, Quaternion, Color) are `List<double>`;
/// list containers are `List<Object?>`; zero-size types are null.
class MetaObject {
  MetaObject(
    this.type, {
    Map<String, Object?>? fields,
    Map<String, Object?>? extra,
    this.version,
  }) : fields = fields ?? {},
       extra = extra ?? {};
  final String type;

  /// The class version CRC when the file stores [type] at an alternate
  /// version (MetaTypeRegistry.alternateMembers); null for the registry's.
  final int? version;

  /// Serialized members in descriptor order.
  final Map<String, Object?> fields;

  /// Data from custom tails (post codecs), in stream order.
  final Map<String, Object?> extra;

  Object? operator [](String member) => fields[member];
}

class MetaPropGroup {
  MetaPropGroup(this.typeName, this.entries);
  final String typeName;
  final List<(int, Object?)> entries;
}

class MetaPropertySet {
  MetaPropertySet(
    this.version,
    this.flags,
    this.parents,
    this.groups, {
    this.embedded,
  });
  final int version;
  final int flags;
  final List<int> parents;
  final List<MetaPropGroup> groups;
  final MetaPropertySet? embedded;
}

class MetaSymbol {
  const MetaSymbol(this.crc);
  final int crc;
}

class MetaHandle {
  const MetaHandle(this.crc);
  final int crc;
}

/// Untyped handle: name CRC, and (when the name is non-zero) the object type's CRC64.
class MetaHandleBase {
  const MetaHandleBase(this.crc, this.typeCrc);
  final int crc;
  final int typeCrc;
}

class MetaMap {
  MetaMap(this.entries);
  final List<(Object?, Object?)> entries;
}

class MetaU64 {
  const MetaU64(this.value);
  final int value;
}

/// A float32 whose exact bits a Dart double cannot carry (NaN payloads such as
/// signaling NaNs in uninitialised fields). Written back bit-for-bit.
class MetaF32Bits {
  const MetaF32Bits(this.bits);
  final int bits;
}

/// A String whose bytes are not valid UTF-8; kept verbatim (rendered as latin1).
class MetaRawString {
  const MetaRawString(this.bytes);
  final Uint8List bytes;
}
