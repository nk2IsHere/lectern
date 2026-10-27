import 'dart:typed_data';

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
        w
          ..u64(w.reg.crcOfType(g.typeName))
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
  // S1 compressed skeletal keys: u32 size + opaque blob (decoded by assets/cspk_s1.dart).
  customCodecs['CompressedSkeletonPoseKeys'] = CustomCodec(
    (r, _) => r.rawBytes(r.u32()),
    (w, _, v) {
      final b = v as Uint8List;
      w
        ..u32(b.length)
        ..bytes(b);
    },
  );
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
  // Event logs (docs/formats/metastream-and-files.md "Event stores"): an
  // event's data after its id and severity, a page's events after its
  // members, a store's unflushed page after its members.
  postCodecs['EventLoggerEvent'] = PostCodec(
    (r, o) => o.extra['data'] = r.block(() {
      final n = r.u32();
      return [for (var i = 0; i < n; i++) _readEventEntry(r)];
    }, 'EventLoggerEvent.data'),
    (w, o) => w.block(() {
      final data = (o.extra['data'] as List).cast<EventEntry>();
      w.u32(data.length);
      for (final e in data) {
        _writeEventEntry(w, e);
      }
    }),
  );
  postCodecs['EventStoragePage'] = PostCodec(
    (r, o) {
      final n = r.u32();
      o.extra['events'] = [
        for (var i = 0; i < n; i++) r.readClass('EventLoggerEvent'),
      ];
    },
    (w, o) {
      final events = (o.extra['events'] as List).cast<MetaObject>();
      w.u32(events.length);
      events.forEach(w.writeClass);
    },
  );
  postCodecs['EventStorage'] = PostCodec(
    (r, o) =>
        o.extra['page'] = r.boolean() ? r.readClass('EventStoragePage') : null,
    (w, o) {
      final page = o.extra['page'] as MetaObject?;
      w.boolean(page != null);
      if (page != null) w.writeClass(page);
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
  List<MetaObject> readPoly(MetaReader r) {
    final n = r.u32();
    return [
      for (var i = 0; i < n; i++)
        () {
          final crc = r.u64();
          return r.readClass(
            r.reg.typeNameOf(crc) ??
                r.fail('polymorphic object of unknown class ${_hex(crc)}'),
          );
        }(),
    ];
  }

  void writePoly(MetaWriter w, List<MetaObject> items) {
    w.u32(items.length);
    for (final o in items) {
      w
        ..u64(w.reg.crcOfType(o.type))
        ..writeClass(o);
    }
  }

  for (final t in ['DlgChildSet', 'DlgConditionSet']) {
    customCodecs[t] = CustomCodec(
      (r, _) => readPoly(r),
      (w, _, v) => writePoly(w, (v as List).cast<MetaObject>()),
    );
  }
  postCodecs['DlgObjectProps'] = PostCodec(
    (r, o) {
      final f = o['mFlags'] as int;
      for (final (bit, name) in const [
        (1, 'user'),
        (2, 'production'),
        (4, 'tool'),
      ]) {
        if (f & bit != 0) o.extra[name] = r.read('PropertySet');
      }
    },
    (w, o) {
      final f = o['mFlags'] as int;
      for (final (bit, name) in const [
        (1, 'user'),
        (2, 'production'),
        (4, 'tool'),
      ]) {
        if (f & bit != 0) w.write('PropertySet', o.extra[name]);
      }
    },
  );
  // ActingOverridablePropOwner (StyleGuide, ActingPaletteClass): the
  // serialization flags 0xBEEFF00D are followed by a u32: 0 → an inline
  // PropertySet of the overridable values follows.
  postCodecs['ActingOverridablePropOwner'] = PostCodec(
    (r, o) {
      if (_flagsOf(o['mSerializationFlags']) == 0xbeeff00d) {
        final empty = r.u32();
        o.extra['empty'] = empty;
        if (empty == 0) o.extra['overrides'] = r.read('PropertySet');
      }
    },
    (w, o) {
      if (_flagsOf(o['mSerializationFlags']) == 0xbeeff00d) {
        final empty = o.extra['empty'] as int;
        w.u32(empty);
        if (empty == 0) w.write('PropertySet', o.extra['overrides']);
      }
    },
  );
  // StyleGuide's palette classes and each class's palettes and groups are
  // written after the members: a count, then each object's members.
  PostCodec counted(List<(String, String)> lists) => PostCodec(
    (r, o) {
      for (final (key, type) in lists) {
        final n = r.u32();
        o.extra[key] = [for (var i = 0; i < n; i++) r.readClass(type)];
      }
    },
    (w, o) {
      for (final (key, _) in lists) {
        final items = (o.extra[key] as List).cast<MetaObject>();
        w.u32(items.length);
        for (final i in items) {
          w.writeClass(i);
        }
      }
    },
  );
  postCodecs['StyleGuide'] = counted([('classes', 'ActingPaletteClass')]);
  postCodecs['ActingPaletteClass'] = counted([
    ('palettes', 'ActingPalette'),
    ('groups', 'ActingPaletteGroup'),
  ]);
  // ParticleProperties' SerializeAsync tail (0x9e63a0; research/2026-10-13/
  // REPORT-particles.md §1.2): per animation an embedded Animation (data
  // flag 1) and ParticlePropertySamples (flag 2: i32 n, n × 48 bytes of 12
  // floats), then the T3Texture of each set texture-flag bit.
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
  postCodecs['DlgVisibilityConditions'] = PostCodec(
    (r, o) {
      if ((o['mFlags'] as int) & 1 != 0) o.extra['rule'] = r.readClass('Rule');
    },
    (w, o) {
      if ((o['mFlags'] as int) & 1 != 0) {
        w.writeClass(o.extra['rule'] as MetaObject);
      }
    },
  );
  postCodecs['DlgNodeExchange'] = PostCodec(
    (r, o) {
      final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
      if (f & 1 != 0) r.fail('DlgNodeExchange NoteCollection not supported');
      if (f & 2 != 0) o.extra['lines'] = r.readClass('DlgLineCollection');
    },
    (w, o) {
      final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
      if (f & 2 != 0) w.writeClass(o.extra['lines'] as MetaObject);
    },
  );
  postCodecs['Dlg'] = PostCodec(
    (r, o) {
      final nf = r.u32();
      o.extra['folders'] = [
        for (var i = 0; i < nf; i++) r.readClass('DlgFolder'),
      ];
      o.extra['nodes'] = readPoly(r);
      if (r.pos < r.end) o.extra['toolFlag'] = r.boolean();
    },
    (w, o) {
      final folders = (o.extra['folders'] as List).cast<MetaObject>();
      w.u32(folders.length);
      folders.forEach(w.writeClass);
      writePoly(w, (o.extra['nodes'] as List).cast<MetaObject>());
      if (o.extra.containsKey('toolFlag')) {
        w.boolean(o.extra['toolFlag'] as bool);
      }
    },
  );
  postCodecs['D3DMesh'] = PostCodec(
    (r, o) {
      if (o['mVersion'] != 18) {
        r.fail('D3DMesh version ${o['mVersion']} not supported (S1 v18 only)');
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
      if (o['mVersion'] != 5) {
        r.fail('T3Texture version ${o['mVersion']} not supported (S1 v5 only)');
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

/// A `Flags` member's value (an int, or its object's `mFlags`).
int _flagsOf(Object? v) => switch (v) {
  final int i => i & 0xffffffff,
  MetaObject(:final fields) when fields['mFlags'] is int =>
    (fields['mFlags'] as int) & 0xffffffff,
  _ => 0,
};

/// One key of an event's data and its values (`EventLoggerEvent` tail, EXE
/// 0x9322e0/0x932310/0x932340 for the value kinds). [flags] is a u32 written
/// before the key; every shipped event has 0.
class EventEntry {
  const EventEntry(this.flags, this.key, this.values);
  final int flags;
  final MetaSymbol key;
  final List<EventValue> values;
}

/// An event value: [kind] 0 a Symbol ([value] a [MetaSymbol]; Lua strings
/// become Symbols), 1 an int64 (an int), 2 a double; [level] the byte the
/// logger stores with it (0x0a from Lua and the dialog log).
class EventValue {
  const EventValue(this.kind, this.value, this.level);
  final int kind;
  final Object value;
  final int level;
}

EventEntry _readEventEntry(MetaReader r) {
  final flags = r.u32();
  final key = MetaSymbol(r.u64());
  final n = r.u32();
  final values = <EventValue>[];
  for (var i = 0; i < n; i++) {
    final kind = r.u8();
    final Object value = switch (kind) {
      0 => MetaSymbol(r.u64()),
      1 => r.u64(),
      2 => r.f64(),
      _ => r.fail('event value of unknown kind $kind'),
    };
    values.add(EventValue(kind, value, r.u8()));
  }
  return EventEntry(flags, key, values);
}

void _writeEventEntry(MetaWriter w, EventEntry e) {
  w
    ..u32(e.flags)
    ..u64(e.key.crc)
    ..u32(e.values.length);
  for (final v in e.values) {
    w.u8(v.kind);
    switch (v.value) {
      case final MetaSymbol s:
        w.u64(s.crc);
      case final int i:
        w.u64(i);
      case final double d:
        w.f64(d);
    }
    w.u8(v.level);
  }
}
