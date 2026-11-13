// Render assets: particle properties, meshes and textures.
part of 'codecs.dart';

void _registerAssetsCodecs() {
  // ParticleProperties' SerializeAsync tail (see
  // formats/telltale/visual/particles.md, "`.particle`"): per animation an
  // embedded Animation (data flag 1) and ParticlePropertySamples (flag 2: i32
  // n, n × 48 bytes of 12 floats), then the T3Texture of each set texture-flag
  // bit.
  postCodecs['ParticleProperties'] = PostCodec(
    (r, o) {
      final anims = <MetaObject?>[], samples = <Uint8List?>[];
      for (final a in (o['mAnimations'] as List).cast<MetaObject>()) {
        final fl = _flagsOf(a['mDataFlags']);
        anims.add(fl & 1 != 0 ? r.readClass('Animation') : null);
        // ParticlePropertySamples: i32 count, then count × 12 floats.
        samples.add(fl & 2 != 0 ? r.rawBytes(48 * r.i32()) : null);
      }
      o.extra['animations'] = anims;
      o.extra['samples'] = samples;
      final flags = _flagsOf(o['mTextureFlags']);
      final n = o['mTextureCount'] as int;
      o.extra['textures'] = [
        for (var i = 0; i < n; i++)
          if (flags & (1 << i) != 0) r.readClass('T3Texture') else null,
      ];
    },
    (w, o) {
      final anims = o.extra['animations'] as List;
      final samples = o.extra['samples'] as List;
      for (var i = 0; i < anims.length; i++) {
        if (anims[i] case final MetaObject a) w.writeClass(a);
        if (samples[i] case final Uint8List b) {
          w
            ..i32(b.length ~/ 48)
            ..bytes(b);
        }
      }
      for (final t in o.extra['textures'] as List) {
        if (t is MetaObject) w.writeClass(t);
      }
    },
  );
  postCodecs['D3DMesh'] = PostCodec(
    (r, o) {
      if (_isT3Mesh(o)) return _readT3Mesh(r, o);
      if (o['mVersion'] != 18) {
        r.unsupported('D3DMesh', o['mVersion'], 'S1 v18, S2 v45/v46');
      }
      final ib = r.readClass('T3IndexBuffer');
      o.extra['indexBuffer'] = ib;
      o.extra['indexData'] = (o['mFlags'] as int) & 1 != 0
          ? r.rawBytes(2 * (ib['mNumIndicies'] as int))
          : Uint8List(0);
      o.extra['vertexBuffers'] = [
        for (var i = 0; i < 2; i++)
          () {
            final vb = r.readClass('T3VertexBuffer');
            return (
              vb,
              r.rawBytes((vb['mNumVerts'] as int) * (vb['mVertSize'] as int)),
            );
          }(),
      ];
    },
    (w, o) {
      if (_isT3Mesh(o)) return _writeT3Mesh(w, o);
      w
        ..writeClass(o.extra['indexBuffer'] as MetaObject)
        ..bytes(o.extra['indexData'] as Uint8List);
      for (final (vb, data)
          in (o.extra['vertexBuffers'] as List)
              .cast<(MetaObject, Uint8List)>()) {
        w
          ..writeClass(vb)
          ..bytes(data);
      }
    },
  );
  postCodecs['T3Texture'] = PostCodec(
    (r, o) {
      if (o['mVersion'] == 9) return _readTextureV9(r, o);
      if (o['mVersion'] != 5) {
        r.unsupported('T3Texture', o['mVersion'], 'S1 v5, S2 v9');
      }
      final n = r.i32();
      o.extra['auxCount'] = r.i32();
      o.extra['totalDataSize'] = r.i32();
      if (n < 0 || n > 4096) r.fail('T3Texture: bad region count $n');
      o.extra['regions'] = [
        for (var i = 0; i < n; i++) [for (var j = 0; j < 5; j++) r.i32()],
      ];
    },
    (w, o) {
      if (o['mVersion'] == 9) return _writeTextureV9(w, o);
      final regions = (o.extra['regions'] as List).cast<List>();
      w
        ..i32(regions.length)
        ..i32(o.extra['auxCount'] as int)
        ..i32(o.extra['totalDataSize'] as int);
      for (final reg in regions) {
        for (final x in reg.cast<int>()) {
          w.i32(x);
        }
      }
    },
  );
}
