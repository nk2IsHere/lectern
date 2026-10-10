import '../hash/crc64.dart';
import 'meta_reader.dart';
import 'meta_writer.dart';
import 'value.dart';

/// Reads/writes a whole value of a type whose wire format is not member-driven.
class CustomCodec {
  const CustomCodec(this.read, this.write);
  final Object? Function(MetaReader r, String type) read;
  final void Function(MetaWriter w, String type, Object? value) write;
}

/// Reads/writes a tail after a class's members (stored in [MetaObject.extra]).
class PostCodec {
  const PostCodec(this.read, this.write);
  final void Function(MetaReader r, MetaObject o) read;
  final void Function(MetaWriter w, MetaObject o) write;
}

final Map<String, CustomCodec> customCodecs = {};
final Map<String, PostCodec> postCodecs = {};

String _hex(int v) => hex64(v);

Object? _readPropertySet(MetaReader r, String _) {
  final version = r.i32();
  final flags = r.u32();
  if (version == 1) r.fail('PropertySet version 1 (split block) not supported');
  late List<int> parents;
  final groups = <MetaPropGroup>[];
  MetaPropertySet? embedded;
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
      embedded = _readPropertySet(r, 'PropertySet') as MetaPropertySet;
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
        w
          ..u64(crc64OfName(g.typeName))
          ..u32(g.entries.length);
        for (final (key, value) in g.entries) {
          w
            ..u64(key)
            ..write(g.typeName, value);
        }
      }
      if (p.embedded != null) _writePropertySet(w, 'PropertySet', p.embedded);
    });
}

bool _registered = false;

/// Registers every codec (idempotent). Called by MetaReader/MetaWriter constructors.
void registerCoreCodecs() {
  if (_registered) return;
  _registered = true;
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
          ..u64(crc64OfName(name))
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
}
