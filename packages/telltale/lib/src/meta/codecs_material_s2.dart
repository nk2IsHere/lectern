// S2 material data embedded in mesh materials: T3MaterialData's compiled
// shader entries and the BinaryBuffer inside them; enough for D3DMesh v45's
// internal-resource PropertySets to read and write back exactly.
part of 'codecs.dart';

void _registerMaterialS2Codecs() {
  // BinaryBuffer: u32 size, then that many bytes (blocked as a member).
  customCodecs['BinaryBuffer'] = CustomCodec((r, _) => r.rawBytes(r.u32()), (
    w,
    _,
    v,
  ) {
    final b = v as Uint8List;
    w
      ..u32(b.length)
      ..bytes(b);
  });
  // T3MaterialData's tail after its members: u32 n, then n × (u32 quality
  // index, T3MaterialCompiledData).
  postCodecs['T3MaterialData'] = PostCodec(
    (r, o) {
      final n = r.u32();
      if (n > 16) r.fail('T3MaterialData: bad compiled entry count $n');
      o.extra['compiled'] = [
        for (var i = 0; i < n; i++)
          (r.u32(), r.readClass('T3MaterialCompiledData')),
      ];
    },
    (w, o) {
      final c = (o.extra['compiled'] as List).cast<(int, MetaObject)>();
      w.u32(c.length);
      for (final (index, data) in c) {
        w
          ..u32(index)
          ..writeClass(data);
      }
    },
  );
}
