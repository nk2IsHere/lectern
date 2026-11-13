// S2's node-compiled materials: T3MaterialData and the BinaryBuffer its
// compiled data holds (see formats/s2/materials.md). The bit sets inside are
// codecs_t3_assets.dart's.
part of 'codecs.dart';

void _registerT3MaterialCodecs() {
  // BinaryBuffer: its member mDataSize, then that many raw bytes
  // (materials.md "Binary buffers").
  postCodecs['BinaryBuffer'] = PostCodec(
    (r, o) => o.extra['data'] = r.rawBytes(o['mDataSize'] as int),
    (w, o) => w.bytes(o.extra['data'] as Uint8List),
  );
  // T3MaterialData's tail after its members: u32 n, then n × (u32 slot,
  // T3MaterialCompiledData); the exe writes both slots, 0 and 1
  // (materials.md "T3MaterialData").
  postCodecs['T3MaterialData'] = PostCodec(
    (r, o) {
      final n = r.u32();
      if (n > 16) r.fail('T3MaterialData: $n compiled slots');
      o.extra['compiled'] = [
        for (var i = 0; i < n; i++)
          (r.u32(), r.readClass('T3MaterialCompiledData')),
      ];
    },
    (w, o) {
      final compiled = (o.extra['compiled'] as List).cast<(int, MetaObject)>();
      w.u32(compiled.length);
      for (final (slot, data) in compiled) {
        w
          ..u32(slot)
          ..writeClass(data);
      }
    },
  );
}
