// Scenes, chores, animations and walk paths: the tails after their members.
part of 'codecs.dart';

void _registerSceneCodecs() {
  // Compressed skeletal keys, S1's and S2's: u32 size + opaque blob (decoded
  // by assets/cspk_s1.dart and assets/cspk_s2.dart).
  for (final t in const [
    'CompressedSkeletonPoseKeys',
    'CompressedSkeletonPoseKeys2',
  ]) {
    customCodecs[t] = CustomCodec((r, _) => r.rawBytes(r.u32()), (w, _, v) {
      final b = v as Uint8List;
      w
        ..u32(b.length)
        ..bytes(b);
    });
  }
  postCodecs['Scene'] = PostCodec(
    (r, o) {
      o.extra['agents'] = r.block(() {
        final n = r.u32();
        return [for (var i = 0; i < n; i++) r.readClass('Scene::AgentInfo')];
      }, 'Scene.agents');
    },
    (w, o) {
      final agents = (o.extra['agents'] as List).cast<MetaObject>();
      w.block(() {
        w.u32(agents.length);
        agents.forEach(w.writeClass);
      });
    },
  );
  postCodecs['Chore'] = PostCodec(
    (r, o) {
      o.extra['resources'] = [
        for (var i = 0; i < (o['mNumResources'] as int); i++)
          r.readClass('ChoreResource'),
      ];
      o.extra['agents'] = [
        for (var i = 0; i < (o['mNumAgents'] as int); i++)
          r.readClass('ChoreAgent'),
      ];
    },
    (w, o) {
      (o.extra['resources'] as List).cast<MetaObject>().forEach(w.writeClass);
      (o.extra['agents'] as List).cast<MetaObject>().forEach(w.writeClass);
    },
  );
  postCodecs['ChoreResource'] = PostCodec(
    (r, o) {
      if (o['mbEmbedded'] != true) return;
      if (o['mVersion'] == 0) {
        r.fail('embedded chore resource with version 0 not supported');
      }
      final crc = r.u64();
      final second = r.u64();
      final name =
          r.reg.typeNameOf(crc) ??
          r.fail('embedded resource of unknown type ${_hex(crc)}');
      o.extra
        ..['embeddedType'] = name
        ..['embeddedSecond'] = MetaU64(second)
        ..['embedded'] = r.read(name);
    },
    (w, o) {
      if (o['mbEmbedded'] != true) return;
      final name = o.extra['embeddedType'] as String;
      w
        ..u64(w.reg.crcOfType(name))
        ..u64((o.extra['embeddedSecond'] as MetaU64).value)
        ..write(name, o.extra['embedded']);
    },
  );
  postCodecs['Animation'] = PostCodec(
    (r, o) {
      r.block(() {
        final total = r.u32();
        o.extra['valueCount'] = total;
        o.extra['bufferSize'] = r.u32();
        final nTypes = r.u32();
        final types = <(String, int, int)>[];
        for (var i = 0; i < nTypes; i++) {
          final crc = r.u64();
          final count = r.u16();
          final ver = r.u16();
          types.add((
            r.reg.typeNameOf(crc) ??
                r.fail('animation value of unknown type ${_hex(crc)}'),
            count,
            ver,
          ));
        }
        o.extra['types'] = types;
        o.extra['values'] = [
          for (final (t, count, _) in types)
            for (var i = 0; i < count; i++) r.read(t),
        ];
        o.extra['valueFlags'] = [for (var i = 0; i < total; i++) r.u32()];
        final marker = r.u16();
        o.extra['marker'] = marker;
        o.extra['valueNames'] = marker == 0
            ? [for (var i = 0; i < total; i++) MetaSymbol(r.u64())]
            : null;
      }, 'Animation.values');
    },
    (w, o) {
      w.block(() {
        final types = (o.extra['types'] as List).cast<(String, int, int)>();
        final values = o.extra['values'] as List;
        w
          ..u32(o.extra['valueCount'] as int)
          ..u32(o.extra['bufferSize'] as int)
          ..u32(types.length);
        for (final (t, count, ver) in types) {
          w
            ..u64(w.reg.crcOfType(t))
            ..u16(count)
            ..u16(ver);
        }
        var i = 0;
        for (final (t, count, _) in types) {
          for (var j = 0; j < count; j++) {
            w.write(t, values[i++]);
          }
        }
        (o.extra['valueFlags'] as List).cast<int>().forEach(w.u32);
        w.u16(o.extra['marker'] as int);
        for (final n
            in (o.extra['valueNames'] as List?)?.cast<MetaSymbol>() ??
                const <MetaSymbol>[]) {
          w.u64(n.crc);
        }
      });
    },
  );
  postCodecs['WalkPath'] = PostCodec(
    (r, o) {
      final n = r.u32();
      o.extra['segments'] = [
        for (var i = 0; i < n; i++)
          () {
            final crc = r.u64();
            final name =
                r.reg.typeNameOf(crc) ??
                r.fail('walk path segment of unknown type ${_hex(crc)}');
            return (name, r.read(name));
          }(),
      ];
    },
    (w, o) {
      final segs = (o.extra['segments'] as List).cast<(String, Object?)>();
      w.u32(segs.length);
      for (final (name, v) in segs) {
        w
          ..u64(w.reg.crcOfType(name))
          ..write(name, v);
      }
    },
  );
}
