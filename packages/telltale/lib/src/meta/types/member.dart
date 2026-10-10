/// One serialized member of a MetaStream class (from the type descriptor table).
class MemberDesc {
  const MemberDesc(this.name, this.type, this.flags);
  final String name;
  final String type;
  final int flags;

  /// Flag 0x1 (MetaSerializeDisable) or a `Ptr<…>` type: not in the stream.
  bool get serialized => flags & 0x1 == 0 && !type.startsWith('Ptr<');
}
