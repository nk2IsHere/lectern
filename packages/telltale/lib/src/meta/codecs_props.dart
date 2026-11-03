// Property sets and handles: PropertySet, ToolProps, DependencyLoader,
// HandleBase and JiraRecordManager.
part of 'codecs.dart';

Object? _readPropertySet(MetaReader r, String _) {
  final version = r.i32();
  final flags = r.u32();
  if (version == 1) r.fail('PropertySet version 1 (split block) not supported');
  late List<int> parents;
  final groups = <MetaPropGroup>[];
  MetaPropertySet? embedded;
  final blockEnd = r.pos + _u32At(r.bytes, r.pos);
  r.block(() {
    final np = r.u32();
    parents = [for (var i = 0; i < np; i++) r.u64()];
    final nt = r.u32();
    for (var i = 0; i < nt; i++) {
      final typeCrc = r.u64();
      final n = r.u32();
      final typeName = r.reg.typeNameOf(typeCrc);
      final entries = <(int, Object?)>[];
      for (var j = 0; j < n; j++) {
        final key = r.u64();
        if (typeName == null &&
            i == nt - 1 &&
            j == n - 1 &&
            flags & 0x400 == 0) {
          // A value type no reader names (S2's dialog-tool schema props;
          // formats/telltale/scene.md "PropertySet"): as the set's last
          // value, its bytes run to the block end and are kept verbatim.
          entries.add((key, r.rawBytes(blockEnd - r.pos)));
          continue;
        }
        if (typeName == null) {
          r.fail(
            'unknown property value type ${_hex(typeCrc)} (key ${_hex(key)})',
          );
        }
        entries.add((key, r.read(typeName)));
      }
      groups.add(MetaPropGroup(typeName ?? '#${_hex(typeCrc)}', entries));
    }
    if (flags & 0x400 != 0) {
      embedded = r.read('PropertySet') as MetaPropertySet;
    }
  }, 'PropertySet');
  return MetaPropertySet(version, flags, parents, groups, embedded: embedded);
}

void _writePropertySet(MetaWriter w, String _, Object? v) {
  final p = v as MetaPropertySet;
  w
    ..i32(p.version)
    ..u32(p.flags)
    ..block(() {
      w.u32(p.parents.length);
      p.parents.forEach(w.u64);
      w.u32(p.groups.length);
      for (final g in p.groups) {
        final unnamed = g.typeName.startsWith('#');
        w
          ..u64(unnamed ? _crcOfHex(g.typeName) : w.reg.crcOfType(g.typeName))
          ..u32(g.entries.length);
        for (final (key, value) in g.entries) {
          w.u64(key);
          if (unnamed) {
            w.bytes(value as Uint8List);
          } else {
            w.write(g.typeName, value);
          }
        }
      }
      if (p.embedded != null) _writePropertySet(w, 'PropertySet', p.embedded);
    });
}

int _u32At(Uint8List b, int at) => at + 4 > b.length
    ? 0
    : b[at] | b[at + 1] << 8 | b[at + 2] << 16 | b[at + 3] << 24;

/// The CRC of a group named `#<16 hex digits>` (a type no reader names).
int _crcOfHex(String name) =>
    int.parse(name.substring(1, 9), radix: 16) << 32 |
    int.parse(name.substring(9, 17), radix: 16);

void _registerPropsCodecs() {
  customCodecs['PropertySet'] = const CustomCodec(
    _readPropertySet,
    _writePropertySet,
  );
  customCodecs['ToolProps'] = CustomCodec(
    (r, _) => r.boolean() ? r.read('PropertySet') : null,
    (w, _, v) {
      w.boolean(v != null);
      if (v != null) w.write('PropertySet', v);
    },
  );
  customCodecs['DependencyLoader<1>'] = CustomCodec(
    (r, t) {
      if (!r.boolean()) return null;
      final crc = r.u64();
      final name =
          r.reg.typeNameOf(crc) ??
          r.fail('DependencyLoader: unknown type ${_hex(crc)}');
      return MetaObject(t, extra: {'type': name, 'value': r.read(name)});
    },
    (w, _, v) {
      w.boolean(v != null);
      if (v is MetaObject) {
        final name = v.extra['type'] as String;
        w
          ..u64(w.reg.crcOfType(name))
          ..write(name, v.extra['value']);
      }
    },
  );
  customCodecs['HandleBase'] = CustomCodec(
    (r, _) {
      final c = r.u64();
      return MetaHandleBase(c, c == 0 ? 0 : r.u64());
    },
    (w, _, v) {
      final h = v as MetaHandleBase;
      w.u64(h.crc);
      if (h.crc != 0) w.u64(h.typeCrc);
    },
  );
  customCodecs['JiraRecordManager'] = CustomCodec((r, _) => null, (w, _, v) {});
}
