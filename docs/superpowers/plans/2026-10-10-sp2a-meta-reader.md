# SP2a — MetaStream Object Reader + Typed JSON Mirror Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Read any S1 MetaStream object of the narrative classes (scene, prop, chore, dlog, landb, wbox) into a lossless value tree, prove losslessness by byte-exact re-serialization, and render it as typed JSON. All of this is reachable through `mcsm json`.

**Architecture:**
- **Type descriptors.** A generated, data-driven table gives (type → version CRC, member list). It is generated from TelltaleToolKit's MIT-licensed version DB, with attribution.
- **Reader and writer.** A generic `MetaReader` and a mirrored `MetaWriter` handle blocks, intrinsics, containers, handles and class members. Small custom codecs cover the types whose wire format isn't member-driven, ported from our research parser `research/2026-10-10/narrative/meta.py`.
- **Files.** `MetaFile` wraps header, class table and sections. Byte round-trip is the validation.
- **JSON.** A JSON renderer resolves symbol and handle names through a pluggable `SymbolNames`.

**Tech Stack:** Dart 3.13, `package:telltale` (extended), `tools/mcsm` (new `json` command). No new dependencies.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md` (plan 2a). Formats: `docs/formats/narrative.md`.

## Global Constraints

- Same as sub-project 1:
  - The `telltale` package has no Flutter or FFI.
  - `dart:io` is allowed only in `lib/src/io/`, `lib/src/testing/` and `tool/`.
  - Never commit game bytes.
  - Gates before each commit: `dart analyze` clean, `dart format`, and `dart test` green.
- Members with flag `0x1`, or with a `Ptr<…>` type, are **not serialized**.
- **Blocking rule:**
  - A member is wrapped in `u32 size (incl. itself) + payload` unless its member flags contain `0x2`, or its type is one of: the intrinsics, `bool`, `Symbol`, `Flags`, `Vector2`, `Vector3`, `Vector4`, `Quaternion`, `Color`, `Rect`, `BoundingBox`, `TRange<float>`, `TRect<float>`, `LightType`, `EnumRenderLightmapUVGenerationType`, `ToolProps`, `EnumBase`, `KeyframedValueInterface`.
  - Container elements and PropertySet values are never blocked themselves.
- **Wire encodings:**
  - `bool` is the ASCII byte `'0'`/`'1'`.
  - `String` is `u32 len` + latin1 bytes.
  - `Symbol`, `Handle<…>` and `HandleLock<…>` are a `u64`.
  - Containers are a `u32` count, then elements. `Map` is a count, then (key, value) pairs. `SArray<T,N>` is N elements with no count.
- Generated descriptor files carry TelltaleToolKit's MIT notice and the source commit `07447b60c7ce473210b44350bb1d6031ebc14d8d`.
- **Strict readers:** any malformed input raises `TelltaleFormatError` with the source and offset, including:
  - block-end mismatch;
  - a bool byte other than `'0'`/`'1'`;
  - an unknown type;
  - a version mismatch.

## Review Focus

1. **Block-end mismatch anywhere** must throw `TelltaleFormatError` naming the type, member and offset, never silently desync. Test: `block end mismatch names type and member` (Task 3).
2. **Class-table version differs from the descriptor's version** must be rejected, not parsed with the wrong layout. Test: `version mismatch is rejected` (Task 6).
3. **PropertySet value of an unknown type hash** must throw, with the key and type hash in the message. Test: `unknown property value type throws` (Task 4).
4. **u64 values ≥ 2^63** (symbols, handles, uint64) must round-trip bit-exactly and render as unsigned hex. Test: `u64 high bit round-trips` (Task 3).
5. **A tolerant sweep over files with one malformed entry** must record the failure and continue. Test: `json check records failures and continues` (Task 7).

---

## File Structure

```
packages/telltale/
  tool/gen_meta_types.dart                    generator (reads a local TTK clone; not run in tests)
  lib/src/meta/types/member.dart              MemberDesc
  lib/src/meta/types/s1_types.g.dart          GENERATED: s1TypeVersions, s1TypeMembers, s1TypeNames
  lib/src/meta/types/extra_type_names.dart    our curated container/value type spellings (+ ScriptEnum names)
  lib/src/meta/type_name.dart                 parseTypeName, intrinsic/math tables
  lib/src/meta/registry.dart                  MetaTypeRegistry (members, versions, crc→name, isBlocked)
  lib/src/meta/value.dart                     MetaObject, MetaPropertySet, MetaSymbol, MetaHandle, MetaHandleBase, MetaMap, MetaU64
  lib/src/meta/meta_reader.dart               MetaReader
  lib/src/meta/meta_writer.dart               MetaWriter
  lib/src/meta/codecs.dart                    custom codecs + post codecs (PropertySet, Scene, Chore, Dlg, …)
  lib/src/meta/meta_file.dart                 MetaFile.parse / toBytes
  lib/src/meta/symbol_names.dart              SymbolNames, MapSymbolNames, CompositeSymbolNames
  lib/src/meta/meta_json.dart                 metaToJson
tools/mcsm/lib/src/commands/json_command.dart  mcsm json (export/check, isolate fan-out)
tools/mcsm/lib/src/meta_json_job.dart          per-archive isolate job
```

---

### Task 1: Generated S1 type descriptors and registry

**Files:**
- Create: `packages/telltale/tool/gen_meta_types.dart`, `lib/src/meta/types/member.dart`, `lib/src/meta/types/s1_types.g.dart` (generated), `lib/src/meta/types/extra_type_names.dart`, `lib/src/meta/type_name.dart`, `lib/src/meta/registry.dart`
- Test: `packages/telltale/test/meta/registry_test.dart`
- Modify: `lib/telltale.dart` (exports)

**Interfaces:**
- Produces:
  - `class MemberDesc { const MemberDesc(String name, String type, int flags); bool get serialized; }`
  - `const Map<String,int> s1TypeVersions`
  - `const Map<String,List<MemberDesc>> s1TypeMembers`
  - `const List<String> s1TypeNames`
  - `const List<String> extraTypeNames`
  - `(String base, List<String> args)? parseTemplate(String type)`
  - `String normType(String)` (strips spaces)
  - `const Map<String,(int size, bool signed)> intrinsicInts`
  - `const Map<String,int> mathFloats` (Vector2: 2, Vector3: 3, Vector4: 4, Quaternion: 4, Color: 4)
  - `class MetaTypeRegistry`:
    - `MetaTypeRegistry({required Map<String,int> versions, required Map<String,List<MemberDesc>> members, required Iterable<String> typeNames})`
    - `static final MetaTypeRegistry s1`
    - `List<MemberDesc>? membersOf(String type)`
    - `int? versionOf(String type)`
    - `String? typeNameOf(int crc64)`
    - `bool isBlocked(String type, int memberFlags)`

- [ ] **Step 1: Write the generator** `packages/telltale/tool/gen_meta_types.dart`

```dart
// Generates lib/src/meta/types/<prefix>_types.g.dart from a local clone of
// iMrShadow/TelltaleToolKit (MIT): data/versiondb/global.vdb.json + a per-game list.
// Usage (from packages/telltale):
//   dart run tool/gen_meta_types.dart <ttk-dir> <ttk-commit> minecraft-story-mode-2015.vdb.json s1
// Data only — no TTK code is used. See docs/superpowers/specs/2026-10-10-slice-converters-design.md (R1).
import 'dart:convert';
import 'dart:io';

List<String> splitArgs(String s) {
  final out = <String>[];
  var depth = 0, cur = StringBuffer();
  for (final ch in s.split('')) {
    if (ch == '<') depth++;
    if (ch == '>') depth--;
    if (ch == ',' && depth == 0) {
      out.add(cur.toString());
      cur = StringBuffer();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString());
  return out;
}

(String, List<String>)? templ(String t) {
  final m = RegExp(r'^([A-Za-z_:0-9]+)<(.*)>$').firstMatch(t);
  return m == null ? null : (m[1]!, splitArgs(m[2]!));
}

const intrinsics = {
  'int8', 'uint8', 'char', 'unsignedchar', 'int16', 'short', 'uint16', 'unsignedshort', 'ushort', 'int', 'int32',
  'long', 'uint32', 'unsignedint', 'unsignedlong', 'int64', '__int64', 'uint64', 'unsigned__int64', 'float',
  'double', 'bool', 'String', 'Symbol', 'Flags'
};
const containers = {'DCArray', 'List', 'Deque', 'Set', 'StdList', 'StdVector', 'Queue', 'Map', 'StdMap', 'SArray'};

void main(List<String> a) {
  final ttk = a[0], commit = a[1], seasonFile = a[2], prefix = a[3];
  final global = jsonDecode(File('$ttk/data/versiondb/global.vdb.json').readAsStringSync()) as List;
  final season = (jsonDecode(File('$ttk/data/versiondb/$seasonFile').readAsStringSync()) as Map)
      .map((k, v) => MapEntry((k as String).replaceAll(' ', ''), v as int));
  final byType = <String, Map<int, List<Map<String, dynamic>>>>{};
  for (final e in global.cast<Map<String, dynamic>>()) {
    byType.putIfAbsent((e['type'] as String).replaceAll(' ', ''), () => {})[e['crc32'] as int] =
        (e['members'] as List).cast<Map<String, dynamic>>();
  }
  String sig(List<Map<String, dynamic>> ms) => ms
      .map((m) => '${m['name']}:${(m['type'] as String).replaceAll(' ', '')}:${(m['flags'] as int) & 1}')
      .join('|');

  final chosen = <String, (int, List<Map<String, dynamic>>)>{};
  final missing = <String>{};
  final allNames = <String>{...season.keys};
  void want(String type) {
    final t = type.replaceAll(' ', '');
    allNames.add(t);
    if (chosen.containsKey(t) || missing.contains(t) || intrinsics.contains(t)) return;
    final tp = templ(t);
    if (tp != null && (containers.contains(tp.$1) || tp.$1 == 'Handle' || tp.$1 == 'HandleLock' || tp.$1 == 'Ptr')) {
      if (tp.$1 == 'Ptr' || tp.$1 == 'Handle' || tp.$1 == 'HandleLock') return;
      final args = tp.$1 == 'SArray' ? [tp.$2.first] : tp.$2.where((x) => !x.startsWith('less<'));
      args.forEach(want);
      return;
    }
    final versions = byType[t];
    if (versions == null) {
      missing.add(t);
      return;
    }
    int crc;
    if (season.containsKey(t)) {
      crc = season[t]!;
    } else if (versions.length == 1 || versions.values.map(sig).toSet().length == 1) {
      crc = versions.keys.first;
    } else {
      missing.add('$t (ambiguous: ${versions.length} versions)');
      return;
    }
    final members = versions[crc];
    if (members == null) {
      missing.add('$t@${crc.toRadixString(16)}');
      return;
    }
    chosen[t] = (crc, members);
    for (final m in members) {
      want(m['type'] as String);
    }
    if (tp != null) tp.$2.where((x) => !RegExp(r'^\d+$').hasMatch(x)).forEach(want);
  }

  season.keys.forEach(want);
  final names = chosen.keys.toList()..sort();
  String q(String s) => "'${s.replaceAll(r'$', r'\$').replaceAll("'", r"\'")}'";
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_meta_types.dart — do not edit.')
    ..writeln('// Source data: iMrShadow/TelltaleToolKit @$commit')
    ..writeln('//   data/versiondb/global.vdb.json + data/versiondb/$seasonFile')
    ..writeln('// TelltaleToolKit is MIT licensed: Copyright (c) 2025-2026 Ivan Panayotov.')
    ..writeln('// Permission is hereby granted, free of charge, to any person obtaining a copy of this')
    ..writeln('// software and associated documentation files, to deal in the Software without')
    ..writeln('// restriction, subject to: the above copyright notice and this permission notice shall be')
    ..writeln('// included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED')
    ..writeln('// "AS IS", WITHOUT WARRANTY OF ANY KIND.')
    ..writeln('// ignore_for_file: lines_longer_than_80_chars')
    ..writeln()
    ..writeln("import 'member.dart';")
    ..writeln()
    ..writeln('const ${prefix}TypeVersions = <String, int>{');
  for (final n in names) {
    b.writeln('  ${q(n)}: 0x${chosen[n]!.$1.toRadixString(16).padLeft(8, '0')},');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('const ${prefix}TypeMembers = <String, List<MemberDesc>>{');
  for (final n in names) {
    b.writeln('  ${q(n)}: [');
    for (final m in chosen[n]!.$2) {
      b.writeln('    MemberDesc(${q(m['name'] as String)}, ${q((m['type'] as String).replaceAll(' ', ''))}, '
          '0x${(m['flags'] as int).toRadixString(16)}),');
    }
    b.writeln('  ],');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('const ${prefix}TypeNames = <String>[');
  for (final n in (allNames.toList()..sort())) {
    b.writeln('  ${q(n)},');
  }
  b.writeln('];');
  File('lib/src/meta/types/${prefix}_types.g.dart').writeAsStringSync(b.toString());
  stderr.writeln('generated ${names.length} types; missing ${missing.length}: ${missing.toList()..sort()}');
}
```

- [ ] **Step 2: Write `member.dart` and run the generator**

`lib/src/meta/types/member.dart`:
```dart
/// One serialized member of a MetaStream class (from the type descriptor table).
class MemberDesc {
  const MemberDesc(this.name, this.type, this.flags);
  final String name;
  final String type;
  final int flags;

  /// Flag 0x1 (MetaSerializeDisable) or a `Ptr<…>` type: not in the stream.
  bool get serialized => flags & 0x1 == 0 && !type.startsWith('Ptr<');
}
```
Run from `packages/telltale`:
`dart run tool/gen_meta_types.dart /private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit 07447b60c7ce473210b44350bb1d6031ebc14d8d minecraft-story-mode-2015.vdb.json s1 && dart format lib/src/meta/types`

Expected: `generated N types` with N ≥ 278, plus a list of missing types. Record the missing list in the commit message.

- [ ] **Step 3: Write `extra_type_names.dart`**, our curated spellings for PropertySet value types and polymorphic class names that don't appear as member types

```dart
/// Type-name spellings that occur as PropertySet value types (hashed CRC64 of the
/// lowercased name) but not as descriptor member types. Curated by our research
/// (research/2026-10-10/narrative/names.py, docs/formats/visual.md ScriptEnum table).
const extraTypeNames = <String>[
  'int', 'long', 'unsignedint', 'int8', 'uint8', 'int16', 'uint16', 'int32', 'uint32', 'int64', 'uint64',
  '__int64', 'unsigned__int64', 'float', 'double', 'bool', 'String', 'Symbol', 'char', 'short', 'ushort',
  'Handle<D3DMesh>', 'Handle<PropertySet>', 'Handle<Chore>', 'Handle<Scene>', 'Handle<WalkBoxes>', 'Handle<Dlg>',
  'Handle<T3Texture>', 'Handle<Skeleton>', 'Handle<Animation>', 'Handle<SoundData>', 'Handle<LanguageDB>',
  'Handle<Font>', 'Handle<SoundAmbience::AmbienceDefinition>', 'Handle<AnimOrChore>', 'Handle<StyleGuide>',
  'Handle<InputMapper>', 'Handle<Rules>', 'Handle<AgentMap>', 'Handle<T3OverlayData>',
  'Handle<ParticleProperties>', 'Handle<LightProbeData>', 'Handle<SoundEventBankDummy>',
  'Handle<SoundReverbDefinition>', 'Handle<PhonemeTable>', 'Handle<BlendGraph>', 'Handle<BlendGraphManager>',
  'Handle<EnlightenData>', 'Handle<TransitionMap>', 'Handle<Rule>', 'Handle<DlgSystemSettings>',
  'Handle<ParticleSprite>', 'Handle<LanguageResource>',
  'DCArray<Symbol>', 'DCArray<String>', 'DCArray<int>', 'DCArray<float>', 'DCArray<Handle<D3DMesh>>',
  'DCArray<Handle<T3Texture>>', 'DCArray<Handle<Scene>>', 'DCArray<HandleLock<Scene>>',
  'Set<Symbol,less<Symbol>>', 'Set<String,less<String>>', 'Map<Symbol,float,less<Symbol>>',
  'Map<String,String,less<String>>', 'Map<Symbol,Symbol,less<Symbol>>', 'Map<String,int,less<String>>',
  'Map<Symbol,int,less<Symbol>>', 'Map<int,Symbol,less<int>>', 'List<String>', 'List<Symbol>', 'DCArray<Vector3>',
  'DCArray<Color>', 'DCArray<bool>', 'DCArray<Handle<PropertySet>>', 'DCArray<Handle<Chore>>',
  'DCArray<Handle<Dlg>>', 'List<Handle<PropertySet>>', 'List<Handle<Chore>>', 'List<Handle<D3DMesh>>',
  'List<Handle<Scene>>', 'List<Handle<T3Texture>>', 'List<int>', 'List<float>', 'List<Color>', 'List<PropertySet>',
  'List<Vector3>', 'List<bool>', 'DCArray<unsignedint>', 'Set<int,less<int>>', 'Set<unsignedint,less<unsignedint>>',
  'Map<int,int,less<int>>', 'Map<String,float,less<String>>', 'Map<Symbol,String,less<Symbol>>',
  'Map<String,Symbol,less<String>>', 'SArray<int,3>', 'SArray<float,3>', 'Map<int,String,less<int>>',
  'Map<String,bool,less<String>>', 'Map<Symbol,bool,less<Symbol>>', 'Set<Handle<D3DMesh>,less<Handle<D3DMesh>>>',
  'Map<String,Vector3,less<String>>', 'Map<Symbol,Vector3,less<Symbol>>', 'DCArray<Vector2>', 'List<Vector2>',
  'DCArray<PropertySet>', 'DCArray<Transform>', 'List<Transform>', 'List<Quaternion>', 'DCArray<Quaternion>',
  'Map<Symbol,Handle<PropertySet>,less<Symbol>>', 'Map<String,Handle<PropertySet>,less<String>>', 'ScriptEnum',
  'EnumBase', 'AnimOrChore', 'LocationInfo', 'Polar', 'Color', 'Transform', 'Vector2', 'Vector3', 'Vector4',
  'Quaternion', 'Rect', 'Sphere', 'BoundingBox', 'PhonemeKey', 'TRange<float>', 'TRange<unsignedint>',
  'TRect<float>', 'SoundEventName<0>', 'SoundEventName<1>', 'SoundEventName<2>', 'LogicGroup', 'Rule', 'Rules',
  'Flags', 'KeyframedValue<float>', 'CompressedPathBlockingValue::CompressedPathInfoKey',
  'ScriptEnum:DialogMode', 'ScriptEnum:ReticleActions', 'ScriptEnum:GamepadButton', 'ScriptEnum:ControllerButtons',
  'ScriptEnum:LightComposerNodeLocation', 'ScriptEnum:PropPresetDepthofFieldSAMPLE', 'ScriptEnum:QTE_Type',
  'ScriptEnum:LightComposerLightSourceQuadrant', 'ScriptEnum:LightComposerCameraZone', 'ScriptEnum:BlendTypes',
  'ScriptEnum:StruggleType', 'ScriptEnum:ChaseForwardVector', 'ChorecorderParameters',
];
```

- [ ] **Step 4: Failing test** `test/meta/registry_test.dart`

```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final r = MetaTypeRegistry.s1;

  test('S1 versions and members for known classes', () {
    expect(r.versionOf('Scene'), 0xfc6959f2);
    expect(r.membersOf('Scene')!.map((m) => m.name),
        ['mTimeScale', 'mbActive', 'mbHidden', 'mName', 'mAgentList', 'mReferencedScenes']);
    expect(r.membersOf('Scene')!.where((m) => m.serialized).map((m) => m.name),
        ['mbHidden', 'mName', 'mReferencedScenes']);
    expect(r.versionOf('WalkBoxes::Edge'), isNotNull);
    expect(r.membersOf('NoSuchType'), isNull);
  });

  test('ScriptEnum:* types synthesize {String mCurValue}', () {
    expect(r.membersOf('ScriptEnum:DialogMode')!.single.type, 'String');
  });

  test('type names resolve from CRC64 (descriptor names, member types, extras)', () {
    for (final n in ['Scene', 'Handle<WalkBoxes>', 'Map<Symbol,Symbol,less<Symbol>>', 'ScriptEnum:DialogMode',
      'DlgNodeExchange', 'LanguageRes']) {
      expect(r.typeNameOf(crc64OfName(n)), n, reason: n);
    }
  });

  test('blocking rules', () {
    for (final t in ['int32', 'float', 'bool', 'Symbol', 'Flags', 'Vector3', 'Quaternion', 'Color', 'BoundingBox',
      'ToolProps', 'EnumBase', 'KeyframedValueInterface', 'TRange<float>']) {
      expect(r.isBlocked(t, 0), isFalse, reason: t);
    }
    for (final t in ['String', 'DCArray<int>', 'Handle<Chore>', 'PropertySet', 'Transform', 'Sphere', 'LocationInfo']) {
      expect(r.isBlocked(t, 0), isTrue, reason: t);
    }
    expect(r.isBlocked('String', 0x2), isFalse);
  });

  test('parseTemplate splits nested arguments', () {
    expect(parseTemplate('Map<Symbol,DCArray<int>,less<Symbol>>'), ('Map', ['Symbol', 'DCArray<int>', 'less<Symbol>']));
    expect(parseTemplate('Vector3'), isNull);
  });

  test('every serialized member type of every S1 class is readable in principle', () {
    final unresolved = <String>{};
    for (final entry in s1TypeMembers.entries) {
      for (final m in entry.value.where((m) => m.serialized)) {
        if (!r.canDescribe(m.type)) unresolved.add('${entry.key}.${m.name}: ${m.type}');
      }
    }
    // Known gaps (no descriptor in the source data); the reader raises if one is ever met in a file.
    expect(unresolved.length, lessThan(25), reason: unresolved.join('\n'));
  });
}
```
(`canDescribe(type)` is true for intrinsics, math types, containers whose element types can be described, handles, types with custom codecs, and classes with members. It is part of the registry API below.)

- [ ] **Step 5: Run, expect a compile failure**
- [ ] **Step 6: Implement** `lib/src/meta/type_name.dart` and `lib/src/meta/registry.dart`

```dart
// type_name.dart
/// Strips spaces (descriptor spellings are space-free; CRCs are over that form).
String normType(String t) => t.replaceAll(' ', '');

/// `Base<A,B<C>>` → ('Base', ['A', 'B<C>']); null when not a template.
(String, List<String>)? parseTemplate(String type) {
  final t = normType(type);
  final lt = t.indexOf('<');
  if (lt <= 0 || !t.endsWith('>')) return null;
  final base = t.substring(0, lt);
  final inner = t.substring(lt + 1, t.length - 1);
  final out = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (c == '<') depth++;
    if (c == '>') depth--;
    if (c == ',' && depth == 0) {
      out.add(inner.substring(start, i));
      start = i + 1;
    }
  }
  out.add(inner.substring(start));
  return (base, out);
}

/// Integer intrinsics: byte size and signedness.
const intrinsicInts = <String, (int, bool)>{
  'int8': (1, true), 'char': (1, true), 'uint8': (1, false), 'unsignedchar': (1, false),
  'int16': (2, true), 'short': (2, true), 'uint16': (2, false), 'unsignedshort': (2, false), 'ushort': (2, false),
  'int': (4, true), 'int32': (4, true), 'long': (4, true),
  'uint32': (4, false), 'unsignedint': (4, false), 'unsignedlong': (4, false),
  'int64': (8, true), '__int64': (8, true), 'uint64': (8, false), 'unsigned__int64': (8, false),
};

/// Fixed float tuples read as `List<double>`.
const mathFloats = <String, int>{'Vector2': 2, 'Vector3': 3, 'Vector4': 4, 'Quaternion': 4, 'Color': 4};

const listContainers = {'DCArray', 'List', 'Deque', 'Set', 'StdList', 'StdVector', 'Queue'};
const mapContainers = {'Map', 'StdMap'};
```
```dart
// registry.dart
import '../hash/crc64.dart';
import 'type_name.dart';
import 'types/extra_type_names.dart';
import 'types/member.dart';
import 'types/s1_types.g.dart';

const _unblocked = {
  'bool', 'Symbol', 'Flags', 'Vector2', 'Vector3', 'Vector4', 'Quaternion', 'Color', 'Rect', 'BoundingBox',
  'TRange<float>', 'TRect<float>', 'LightType', 'EnumRenderLightmapUVGenerationType', 'ToolProps', 'EnumBase',
  'KeyframedValueInterface', 'float', 'double',
};

/// Types read by custom codecs (see codecs.dart) — describable without members.
const customCodecTypes = {
  'PropertySet', 'ToolProps', 'DependencyLoader<1>', 'HandleBase', 'JiraRecordManager', 'DlgChildSet',
  'DlgConditionSet', 'EnumBase', 'KeyframedValueInterface',
};

/// Type descriptors for one season: members, versions, CRC64 → type name, blocking.
class MetaTypeRegistry {
  MetaTypeRegistry({
    required Map<String, int> versions,
    required Map<String, List<MemberDesc>> members,
    required Iterable<String> typeNames,
  })  : _versions = versions,
        _members = members {
    for (final n in [...typeNames, ...versions.keys]) {
      _names.putIfAbsent(crc64OfName(normType(n)), () => normType(n));
    }
  }

  static final MetaTypeRegistry s1 = MetaTypeRegistry(
      versions: s1TypeVersions, members: s1TypeMembers, typeNames: [...s1TypeNames, ...extraTypeNames]);

  final Map<String, int> _versions;
  final Map<String, List<MemberDesc>> _members;
  final Map<int, String> _names = {};

  static const _scriptEnum = [MemberDesc('mCurValue', 'String', 0)];

  List<MemberDesc>? membersOf(String type) {
    final t = normType(type);
    return _members[t] ?? (t.startsWith('ScriptEnum:') ? _scriptEnum : null);
  }

  int? versionOf(String type) => _versions[normType(type)];
  String? typeNameOf(int crc64) => _names[crc64];

  bool isBlocked(String type, int memberFlags) {
    if (memberFlags & 0x2 != 0) return false;
    final t = normType(type);
    return !(_unblocked.contains(t) || intrinsicInts.containsKey(t));
  }

  /// Whether the reader knows how to read [type] (used to audit the descriptor table).
  bool canDescribe(String type, [Set<String>? visiting]) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t) || mathFloats.containsKey(t) || customCodecTypes.contains(t)) return true;
    if (const {'bool', 'String', 'Symbol', 'Flags', 'float', 'double'}.contains(t)) return true;
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock' || base == 'Ptr') return true;
      if (listContainers.contains(base)) return canDescribe(args.first, visiting);
      if (mapContainers.contains(base)) return canDescribe(args[0], visiting) && canDescribe(args[1], visiting);
      if (base == 'SArray') return canDescribe(args.first, visiting);
    }
    return membersOf(t) != null;
  }
}
```
Export these from `lib/telltale.dart`: `src/meta/types/member.dart`, `src/meta/types/s1_types.g.dart`, `src/meta/type_name.dart`, `src/meta/registry.dart`.

- [ ] **Step 7: Run, expect PASS.** If the `canDescribe` audit lists more than 24 gaps, inspect them. Gaps that are genuinely absent from the source data are fine (the test tolerates them). Gaps caused by a spelling difference must be fixed in `normType` or `extraTypeNames`.
- [ ] **Step 8: Gates and commit:** `git commit -m "Add generated S1 MetaStream type descriptors and registry"`. Record the generator's missing-types list in the commit body.

---

### Task 2: MetaValue model and symbol names

**Files:**
- Create: `lib/src/meta/value.dart`, `lib/src/meta/symbol_names.dart`
- Test: `test/meta/value_test.dart`
- Modify: `lib/telltale.dart`, `lib/src/meta/symbols.dart` (SymbolTable implements SymbolNames)

**Interfaces:**
- Produces:
  - `MetaObject(String type, {Map<String,Object?>? fields, Map<String,Object?>? extra})`
  - `MetaPropertySet(int version, int flags, List<int> parents, List<MetaPropGroup> groups, {MetaPropertySet? embedded})`
  - `MetaPropGroup(String typeName, List<(int key, Object? value)> entries)`
  - `MetaSymbol(int crc)`, `MetaHandle(int crc)`, `MetaHandleBase(int crc, int typeCrc)`
  - `MetaMap(List<(Object?, Object?)> entries)`, `MetaU64(int value)`
  - `abstract interface class SymbolNames { String? nameOf(int crc); }`
  - `MapSymbolNames(Iterable<String> names)`, `CompositeSymbolNames(List<SymbolNames>)`
  - `SymbolTable implements SymbolNames`

- [ ] **Step 1: Failing test** `test/meta/value_test.dart`

```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('MetaObject keeps member order and separates extras', () {
    final o = MetaObject('Scene', fields: {'mbHidden': false, 'mName': 'x'}, extra: {'agents': []});
    expect(o.fields.keys, ['mbHidden', 'mName']);
    expect(o.extra.keys, ['agents']);
    expect(o['mName'], 'x');
  });

  test('MapSymbolNames resolves case-insensitively; composite falls through', () {
    final a = MapSymbolNames(['adv_forestTreehouse.prop']);
    final b = MapSymbolNames(['Walk Boxes']);
    final c = CompositeSymbolNames([a, b]);
    expect(c.nameOf(crc64OfName('ADV_FORESTTREEHOUSE.PROP')), 'adv_forestTreehouse.prop');
    expect(c.nameOf(crc64OfName('walk boxes')), 'Walk Boxes');
    expect(c.nameOf(1), isNull);
  });

  test('SymbolTable is a SymbolNames', () {
    final t = SymbolTable()..add('PropertySet');
    final SymbolNames n = t;
    expect(n.nameOf(crc64OfName('PropertySet')), 'PropertySet');
  });
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`lib/src/meta/value.dart`:
```dart
/// Lossless in-memory form of a MetaStream value. Primitives are Dart values:
/// int (all integer intrinsics except unsigned 64-bit → [MetaU64]), double, bool,
/// String; math tuples (Vector2/3/4, Quaternion, Color) are `List<double>`;
/// list containers are `List<Object?>`; zero-size types are null.
class MetaObject {
  MetaObject(this.type, {Map<String, Object?>? fields, Map<String, Object?>? extra})
      : fields = fields ?? {},
        extra = extra ?? {};
  final String type;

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
  MetaPropertySet(this.version, this.flags, this.parents, this.groups, {this.embedded});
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
```
`lib/src/meta/symbol_names.dart`:
```dart
import '../hash/crc64.dart';

/// Resolves a CRC64 (Symbol, Handle file name) back to a string, if known.
abstract interface class SymbolNames {
  String? nameOf(int crc);
}

class MapSymbolNames implements SymbolNames {
  MapSymbolNames(Iterable<String> names) {
    for (final n in names) {
      _m.putIfAbsent(crc64OfName(n), () => n);
    }
  }
  final _m = <int, String>{};
  @override
  String? nameOf(int crc) => _m[crc];
}

class CompositeSymbolNames implements SymbolNames {
  CompositeSymbolNames(this.parts);
  final List<SymbolNames> parts;
  @override
  String? nameOf(int crc) {
    for (final p in parts) {
      final n = p.nameOf(crc);
      if (n != null) return n;
    }
    return null;
  }
}
```
In `lib/src/meta/symbols.dart`, change `class SymbolTable {` to `class SymbolTable implements SymbolNames {`, add `@override String? nameOf(int crc) => _names[crc];`, and import `symbol_names.dart`. Export `value.dart` and `symbol_names.dart`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add MetaValue model and SymbolNames"`

---

### Task 3: MetaReader and MetaWriter (generic core)

**Files:**
- Create: `lib/src/meta/meta_reader.dart`, `lib/src/meta/meta_writer.dart`, `lib/src/meta/codecs.dart` (empty registries for now)
- Test: `test/meta/reader_writer_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: registry, value model, `TelltaleFormatError`.
- Produces:
  - `MetaReader(Uint8List bytes, MetaTypeRegistry reg, {String source, Map<String,int> fileVersions})`, with members:
    - `int pos`, `int get end`
    - `Object? read(String type)`
    - `MetaObject readClass(String type)`
    - `T block<T>(T Function() body, String what)`
    - `int u8()`, `int u16()`, `int u32()`, `int i32()`, `int u64()`, `double f32()`, `bool boolean()`, `String string()`
  - `MetaWriter(MetaTypeRegistry reg)`, with members:
    - `void write(String type, Object? v)`
    - `void writeClass(MetaObject o)`
    - `void block(void Function() body)`
    - `u8/u16/u32/i32/u64/f32/boolean/string`
    - `Uint8List takeBytes()`
  - `codecs.dart`:
    - `class CustomCodec { final Object? Function(MetaReader, String) read; final void Function(MetaWriter, String, Object?) write; }`
    - `class PostCodec { final void Function(MetaReader, MetaObject) read; final void Function(MetaWriter, MetaObject) write; }`
    - `final Map<String, CustomCodec> customCodecs`, `final Map<String, PostCodec> postCodecs` (empty in this task)

- [ ] **Step 1: Failing tests** `test/meta/reader_writer_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Uint8List roundTrip(String type, Object? v) {
  final w = MetaWriter(reg)..write(type, v);
  final bytes = w.takeBytes();
  final r = MetaReader(bytes, reg, source: 't');
  final back = r.read(type);
  expect(r.pos, bytes.length, reason: 'consumed exactly');
  final w2 = MetaWriter(reg)..write(type, back);
  expect(w2.takeBytes(), bytes, reason: 'stable re-serialization');
  return bytes;
}

void main() {
  test('intrinsics, bool as ASCII, string as len+latin1', () {
    expect(roundTrip('int32', -5), [0xfb, 0xff, 0xff, 0xff]);
    expect(roundTrip('bool', true), [0x31]);
    expect(roundTrip('String', 'ab'), [2, 0, 0, 0, 0x61, 0x62]);
    expect(roundTrip('float', 1.5).length, 4);
    expect(roundTrip('Vector3', [1.0, 2.0, 3.0]).length, 12);
  });

  test('u64 high bit round-trips', () {
    final b = roundTrip('Symbol', const MetaSymbol(-0x2000000000000000));
    expect(b.length, 8);
    expect(MetaReader(b, reg).read('Symbol'), isA<MetaSymbol>().having((s) => s.crc, 'crc', -0x2000000000000000));
    roundTrip('uint64', const MetaU64(-1));
  });

  test('containers: DCArray (count), SArray (fixed), Map (pairs)', () {
    expect(roundTrip('DCArray<int>', [1, 2]), [2, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0]);
    expect(roundTrip('SArray<int,3>', [1, 2, 3]).length, 12);
    roundTrip('Map<Symbol,int,less<Symbol>>', MetaMap([(const MetaSymbol(7), 1)]));
  });

  test('class members: blocked String, unblocked Symbol; Ptr and flag-1 members skipped', () {
    // DlgObjID{Symbol mID} and ActorAgentBinding{String mActorName}.
    final abb = MetaObject('ActorAgentBinding', fields: {'mActorName': 'JESSE'});
    final bytes = roundTrip('ActorAgentBinding', abb);
    // block(4 + 4 + 5) then content
    expect(bytes.sublist(0, 4), [13, 0, 0, 0]);
    final b = roundTrip('ChoreResource::Block',
        MetaObject('ChoreResource::Block', fields: {'mStartTime': 0.0, 'mEndTime': 1.0, 'mbLoopingBlock': false, 'mScale': 1.0}));
    expect(b.length, 13, reason: 'mbSelected (flag 0x1) is not serialized');
  });

  test('block end mismatch names type and member', () {
    final good = MetaWriter(reg)..write('ActorAgentBinding', MetaObject('ActorAgentBinding', fields: {'mActorName': 'X'}));
    final bytes = good.takeBytes()..[0] = 99; // corrupt the block size
    expect(
        () => MetaReader(bytes, reg, source: 'f.chore').read('ActorAgentBinding'),
        throwsA(isA<TelltaleFormatError>()
            .having((e) => e.message, 'message', contains('ActorAgentBinding.mActorName'))
            .having((e) => e.source, 'source', 'f.chore')));
  });

  test('bad bool byte is a format error', () {
    expect(() => MetaReader(Uint8List.fromList([2]), reg).read('bool'), throwsA(isA<TelltaleFormatError>()));
  });

  test('unknown type is a format error', () {
    expect(() => MetaReader(Uint8List(8), reg).read('NoSuchClass'), throwsA(isA<TelltaleFormatError>()));
  });

  test('EnumBase and KeyframedValueInterface are zero bytes', () {
    expect(roundTrip('EnumBase', null), isEmpty);
    roundTrip('SoundFootsteps::EnumMaterial',
        MetaObject('SoundFootsteps::EnumMaterial', fields: {'mVal': 3, 'Baseclass_EnumBase': null}));
  });
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`lib/src/meta/codecs.dart` (registries only; codecs are added in Tasks 4–6):
```dart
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
```
`lib/src/meta/meta_reader.dart`:
```dart
import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import 'codecs.dart';
import 'registry.dart';
import 'type_name.dart';
import 'value.dart';

/// Reads MetaStream values from a section (docs/formats/narrative.md, serialization rules).
class MetaReader {
  MetaReader(this.bytes, this.reg, {this.source = '?', Map<String, int>? fileVersions})
      : _bd = ByteData.sublistView(bytes),
        fileVersions = fileVersions ?? const {};
  final Uint8List bytes;
  final MetaTypeRegistry reg;
  final String source;

  /// Type name → version CRC from the file's class table (checked against descriptors).
  final Map<String, int> fileVersions;
  final ByteData _bd;
  int pos = 0;
  int get end => bytes.length;

  Never fail(String msg, [int? at]) => throw TelltaleFormatError(msg, source: source, offset: at ?? pos);

  void need(int n) {
    if (n < 0 || pos + n > bytes.length) fail('unexpected end of data (need $n bytes)');
  }

  int u8() {
    need(1);
    return bytes[pos++];
  }

  int u16() {
    need(2);
    final v = _bd.getUint16(pos, Endian.little);
    pos += 2;
    return v;
  }

  int u32() {
    need(4);
    final v = _bd.getUint32(pos, Endian.little);
    pos += 4;
    return v;
  }

  int i32() {
    need(4);
    final v = _bd.getInt32(pos, Endian.little);
    pos += 4;
    return v;
  }

  int u64() {
    need(8);
    final v = _bd.getUint64(pos, Endian.little);
    pos += 8;
    return v;
  }

  double f32() {
    need(4);
    final v = _bd.getFloat32(pos, Endian.little);
    pos += 4;
    return v;
  }

  double f64() {
    need(8);
    final v = _bd.getFloat64(pos, Endian.little);
    pos += 8;
    return v;
  }

  bool boolean() {
    final c = u8();
    if (c == 0x31) return true;
    if (c == 0x30) return false;
    fail('bad bool byte 0x${c.toRadixString(16)}', pos - 1);
  }

  String string() {
    final n = u32();
    if (n > end - pos) fail('string length $n past end', pos - 4);
    final s = latin1.decode(Uint8List.sublistView(bytes, pos, pos + n));
    pos += n;
    return s;
  }

  /// `u32 size` (including itself) then [body]; the body must end exactly at the block end.
  T block<T>(T Function() body, String what) {
    final start = pos;
    final size = u32();
    if (size < 4 || start + size > end) fail('$what: bad block size $size', start);
    final v = body();
    if (pos != start + size) fail('$what: block end mismatch (at $pos, expected ${start + size})', start);
    return v;
  }

  int _int(String t) {
    final (size, signed) = intrinsicInts[t]!;
    need(size);
    final v = switch ((size, signed)) {
      (1, true) => _bd.getInt8(pos),
      (1, false) => _bd.getUint8(pos),
      (2, true) => _bd.getInt16(pos, Endian.little),
      (2, false) => _bd.getUint16(pos, Endian.little),
      (4, true) => _bd.getInt32(pos, Endian.little),
      (4, false) => _bd.getUint32(pos, Endian.little),
      _ => _bd.getUint64(pos, Endian.little),
    };
    pos += size;
    return v;
  }

  Object? read(String type) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t)) {
      final v = _int(t);
      return intrinsicInts[t]!.$1 == 8 && !intrinsicInts[t]!.$2 ? MetaU64(v) : v;
    }
    switch (t) {
      case 'float':
        return f32();
      case 'double':
        return f64();
      case 'bool':
        return boolean();
      case 'String':
        return string();
      case 'Symbol':
        return MetaSymbol(u64());
      case 'Flags':
        return u32();
      case 'EnumBase':
      case 'KeyframedValueInterface':
        return null;
    }
    final n = mathFloats[t];
    if (n != null) return [for (var i = 0; i < n; i++) f32()];
    final custom = customCodecs[t];
    if (custom != null) return custom.read(this, t);
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock') return MetaHandle(u64());
      if (listContainers.contains(base)) {
        final c = u32();
        if (c > end - pos) fail('$t: count $c past end', pos - 4);
        return [for (var i = 0; i < c; i++) read(args.first)];
      }
      if (mapContainers.contains(base)) {
        final c = u32();
        if (c > end - pos) fail('$t: count $c past end', pos - 4);
        return MetaMap([for (var i = 0; i < c; i++) (read(args[0]), read(args[1]))]);
      }
      if (base == 'SArray') {
        return [for (var i = 0; i < int.parse(args[1]); i++) read(args[0])];
      }
    }
    return readClass(t);
  }

  MetaObject readClass(String type) {
    final t = normType(type);
    final members = reg.membersOf(t);
    if (members == null) fail('unknown type "$t"');
    final want = reg.versionOf(t), have = fileVersions[t];
    if (want != null && have != null && want != have) {
      fail('version mismatch for $t: file 0x${have.toRadixString(16)}, descriptor 0x${want.toRadixString(16)}');
    }
    final o = MetaObject(t);
    for (final m in members) {
      if (!m.serialized) continue;
      o.fields[m.name] =
          reg.isBlocked(m.type, m.flags) ? block(() => read(m.type), '$t.${m.name}') : read(m.type);
    }
    postCodecs[t]?.read(this, o);
    return o;
  }
}
```
`lib/src/meta/meta_writer.dart`:
```dart
import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import 'codecs.dart';
import 'registry.dart';
import 'type_name.dart';
import 'value.dart';

/// Mirror of [MetaReader]: serializes a value tree back to MetaStream bytes.
class MetaWriter {
  MetaWriter(this.reg);
  final MetaTypeRegistry reg;
  Uint8List _buf = Uint8List(1024);
  int _len = 0;

  void _ensure(int n) {
    if (_len + n <= _buf.length) return;
    var cap = _buf.length * 2;
    while (cap < _len + n) {
      cap *= 2;
    }
    _buf = Uint8List(cap)..setRange(0, _len, _buf);
  }

  ByteData get _bd => ByteData.sublistView(_buf);

  void u8(int v) {
    _ensure(1);
    _buf[_len++] = v;
  }

  void u16(int v) {
    _ensure(2);
    _bd.setUint16(_len, v, Endian.little);
    _len += 2;
  }

  void u32(int v) {
    _ensure(4);
    _bd.setUint32(_len, v, Endian.little);
    _len += 4;
  }

  void i32(int v) {
    _ensure(4);
    _bd.setInt32(_len, v, Endian.little);
    _len += 4;
  }

  void u64(int v) {
    _ensure(8);
    _bd.setUint64(_len, v, Endian.little);
    _len += 8;
  }

  void f32(double v) {
    _ensure(4);
    _bd.setFloat32(_len, v, Endian.little);
    _len += 4;
  }

  void f64(double v) {
    _ensure(8);
    _bd.setFloat64(_len, v, Endian.little);
    _len += 8;
  }

  void boolean(bool v) => u8(v ? 0x31 : 0x30);

  void string(String s) {
    final b = latin1.encode(s);
    u32(b.length);
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  void bytes(Uint8List b) {
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  void block(void Function() body) {
    final start = _len;
    u32(0);
    body();
    _bd.setUint32(start, _len - start, Endian.little);
  }

  Uint8List takeBytes() => Uint8List.fromList(Uint8List.sublistView(_buf, 0, _len));

  Never _bad(String t, Object? v) =>
      throw TelltaleFormatError('cannot write ${v.runtimeType} as $t', source: 'MetaWriter');

  void _int(String t, Object? v) {
    final (size, signed) = intrinsicInts[t]!;
    final x = v is MetaU64 ? v.value : (v is int ? v : _bad(t, v));
    _ensure(size);
    switch ((size, signed)) {
      case (1, _):
        _bd.setUint8(_len, x & 0xff);
      case (2, _):
        _bd.setUint16(_len, x & 0xffff, Endian.little);
      case (4, true):
        _bd.setInt32(_len, x, Endian.little);
      case (4, false):
        _bd.setUint32(_len, x, Endian.little);
      default:
        _bd.setUint64(_len, x, Endian.little);
    }
    _len += size;
  }

  void write(String type, Object? v) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t)) return _int(t, v);
    switch (t) {
      case 'float':
        return f32(v is double ? v : _bad(t, v));
      case 'double':
        return f64(v is double ? v : _bad(t, v));
      case 'bool':
        return boolean(v is bool ? v : _bad(t, v));
      case 'String':
        return string(v is String ? v : _bad(t, v));
      case 'Symbol':
        return u64(v is MetaSymbol ? v.crc : _bad(t, v));
      case 'Flags':
        return u32(v is int ? v : _bad(t, v));
      case 'EnumBase':
      case 'KeyframedValueInterface':
        return;
    }
    final n = mathFloats[t];
    if (n != null) {
      final l = v is List ? v : _bad(t, v);
      for (var i = 0; i < n; i++) {
        f32(l[i] as double);
      }
      return;
    }
    final custom = customCodecs[t];
    if (custom != null) return custom.write(this, t, v);
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock') return u64(v is MetaHandle ? v.crc : _bad(t, v));
      if (listContainers.contains(base)) {
        final l = v is List ? v : _bad(t, v);
        u32(l.length);
        for (final e in l) {
          write(args.first, e);
        }
        return;
      }
      if (mapContainers.contains(base)) {
        final m = v is MetaMap ? v : _bad(t, v);
        u32(m.entries.length);
        for (final (k, val) in m.entries) {
          write(args[0], k);
          write(args[1], val);
        }
        return;
      }
      if (base == 'SArray') {
        final l = v is List ? v : _bad(t, v);
        for (final e in l) {
          write(args[0], e);
        }
        return;
      }
    }
    writeClass(v is MetaObject ? v : _bad(t, v));
  }

  void writeClass(MetaObject o) {
    final members = reg.membersOf(o.type) ?? _bad(o.type, o);
    for (final m in members) {
      if (!m.serialized) continue;
      final v = o.fields[m.name];
      if (reg.isBlocked(m.type, m.flags)) {
        block(() => write(m.type, v));
      } else {
        write(m.type, v);
      }
    }
    postCodecs[o.type]?.write(this, o);
  }
}
```
Export `meta_reader.dart`, `meta_writer.dart` and `codecs.dart`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add generic MetaReader/MetaWriter with block-exact checking"`

---

### Task 4: Codecs: PropertySet, ToolProps, DependencyLoader, HandleBase, Scene

**Files:**
- Modify: `lib/src/meta/codecs.dart` (add codecs plus `registerCoreCodecs()`, which is idempotent and called from `MetaReader`/`MetaWriter` constructors)
- Test: `test/meta/codecs_core_test.dart`

**Interfaces:**
- Produces registered codecs:
  - `customCodecs`: `PropertySet`, `ToolProps`, `DependencyLoader<1>`, `HandleBase`, `JiraRecordManager`
  - `postCodecs`: `Scene`

**Wire formats** (`docs/formats/narrative.md`):
- **PropertySet:** `i32 version; u32 flags; [block]{u32 nParents; nParents×u64; u32 nTypes; nTypes×{u64 typeCrc; u32 n; n×{u64 key; value}}; if flags&0x400: PropertySet}`. Version 1 is unsupported (raise).
- **ToolProps:** `bool`; if true, a PropertySet follows.
- **DependencyLoader<1>:** `bool`; if true, `u64 typeCrc` + the value of that type.
- **HandleBase:** `u64 name`; if ≠0, `u64 typeCrc`.
- **JiraRecordManager:** zero bytes.
- **Scene post:** `[block]{u32 n; n × Scene::AgentInfo}`.

- [ ] **Step 1: Failing test** `test/meta/codecs_core_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Uint8List rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg, source: 't');
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
  return bytes;
}

MetaPropertySet ps({MetaPropertySet? embedded}) => MetaPropertySet(2, embedded == null ? 0x100 : 0x500,
    [crc64OfName('scene.prop')], [
      MetaPropGroup('Handle<WalkBoxes>', [(crc64OfName('Walk Boxes'), MetaHandle(crc64OfName('a.wbox')))]),
      MetaPropGroup('String', [(crc64OfName('Scene - Dialog Node'), 'cs_treeHouse')]),
    ], embedded: embedded);

void main() {
  test('PropertySet with parents, typed groups, embedded child', () {
    final bytes = rt('PropertySet', ps(embedded: ps()));
    expect(ByteData.sublistView(bytes).getInt32(0, Endian.little), 2);
    final back = MetaReader(bytes, reg).read('PropertySet') as MetaPropertySet;
    expect(back.groups.map((g) => g.typeName), ['Handle<WalkBoxes>', 'String']);
    expect(back.embedded, isNotNull);
  });

  test('unknown property value type throws', () {
    // version 2, flags 0, block{size 32, 0 parents, 1 type group (unknown crc 0x0807060504030201), 1 entry, key}
    final b = BytesBuilder()
      ..add([2, 0, 0, 0, 0, 0, 0, 0])
      ..add([32, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0])
      ..add([1, 2, 3, 4, 5, 6, 7, 8, 1, 0, 0, 0])
      ..add(List.filled(8, 0));
    expect(() => MetaReader(b.toBytes(), reg, source: 'x.prop').read('PropertySet'),
        throwsA(isA<TelltaleFormatError>().having((e) => e.message, 'message', contains('0807060504030201'))));
  });

  test('ToolProps false is one byte', () => expect(rt('ToolProps', null), [0x30]));

  test('DependencyLoader present and absent', () {
    expect(rt('DependencyLoader<1>', null), [0x30]);
    rt('DependencyLoader<1>', MetaObject('DependencyLoader<1>', extra: {'type': 'DCArray<String>', 'value': ['a.dlog']}));
  });

  test('HandleBase null is 8 bytes, typed is 16', () {
    expect(rt('HandleBase', const MetaHandleBase(0, 0)).length, 8);
    expect(rt('HandleBase', MetaHandleBase(crc64OfName('x.anm'), crc64OfName('Animation'))).length, 16);
  });

  test('Scene with agents tail', () {
    final agent = MetaObject('Scene::AgentInfo', fields: {'mAgentName': 'Reuben', 'mAgentSceneProps': ps()});
    rt('Scene', MetaObject('Scene',
        fields: {'mbHidden': false, 'mName': 'adv_x.scene', 'mReferencedScenes': <Object?>[]},
        extra: {'agents': [agent, agent]}));
  });
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** in `codecs.dart`

```dart
import '../errors.dart';
import '../hash/crc64.dart';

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
        if (typeName == null) r.fail('unknown property value type ${_hex(typeCrc)} (key ${_hex(key)})');
        entries.add((key, r.read(typeName)));
      }
      groups.add(MetaPropGroup(typeName ?? '#${_hex(typeCrc)}', entries));
    }
    if (flags & 0x400 != 0) embedded = _readPropertySet(r, 'PropertySet') as MetaPropertySet;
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
  customCodecs['PropertySet'] = const CustomCodec(_readPropertySet, _writePropertySet);
  customCodecs['ToolProps'] = CustomCodec(
      (r, _) => r.boolean() ? r.read('PropertySet') : null,
      (w, _, v) {
        w.boolean(v != null);
        if (v != null) w.write('PropertySet', v);
      });
  customCodecs['DependencyLoader<1>'] = CustomCodec((r, t) {
    if (!r.boolean()) return null;
    final crc = r.u64();
    final name = r.reg.typeNameOf(crc) ?? r.fail('DependencyLoader: unknown type ${_hex(crc)}');
    return MetaObject(t, extra: {'type': name, 'value': r.read(name)});
  }, (w, _, v) {
    w.boolean(v != null);
    if (v is MetaObject) {
      final name = v.extra['type'] as String;
      w
        ..u64(crc64OfName(name))
        ..write(name, v.extra['value']);
    }
  });
  customCodecs['HandleBase'] = CustomCodec((r, _) {
    final c = r.u64();
    return MetaHandleBase(c, c == 0 ? 0 : r.u64());
  }, (w, _, v) {
    final h = v as MetaHandleBase;
    w.u64(h.crc);
    if (h.crc != 0) w.u64(h.typeCrc);
  });
  customCodecs['JiraRecordManager'] = CustomCodec((r, _) => null, (w, _, v) {});
  postCodecs['Scene'] = PostCodec((r, o) {
    o.extra['agents'] = r.block(() {
      final n = r.u32();
      return [for (var i = 0; i < n; i++) r.readClass('Scene::AgentInfo')];
    }, 'Scene.agents');
  }, (w, o) {
    final agents = (o.extra['agents'] as List).cast<MetaObject>();
    w.block(() {
      w.u32(agents.length);
      agents.forEach(w.writeClass);
    });
  });
}
```
Call `registerCoreCodecs()` as the first statement in both the `MetaReader` and `MetaWriter` constructor bodies. Import `codecs.dart` in both files. The codecs file imports `meta_reader.dart`, `meta_writer.dart`, `value.dart`, and `../hash/crc64.dart` for `hex64` and `crc64OfName`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gamedata check, scenes and props.** Create `test/meta/meta_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
  late GameVfs vfs;
  setUpAll(() => vfs = GameVfs.mount(GameInstall.open(dir!)));
  tearDownAll(() => vfs.close());

  (int, List<String>) sweep(String ext, {int every = 1}) {
    final winners = [
      for (final c in vfs.allCopies()) if (c.first.name.toLowerCase().endsWith('.$ext')) c.first
    ]..sort((a, b) => a.name.compareTo(b.name));
    final failures = <String>[];
    var n = 0;
    for (var i = 0; i < winners.length; i += every) {
      final c = winners[i];
      n++;
      try {
        final src = c.open();
        final original = src.read(0, c.entry.size);
        final f = MetaFile.parse(src, reg);
        if (!_eq(f.toBytes(), original)) failures.add('${c.name}: round-trip differs');
      } on TelltaleFormatError catch (e) {
        failures.add('${c.name}: ${e.message}');
      }
    }
    print('$ext: $n parsed, ${failures.length} failures${failures.isEmpty ? '' : '\n  ${failures.take(10).join('\n  ')}'}');
    return (n, failures);
  }

  for (final (ext, every, maxFailures) in [
    ('scene', 1, 0),
    ('prop', 10, 2),
  ]) {
    test('$ext: block-exact parse and byte round-trip', () {
      final (n, failures) = sweep(ext, every: every);
      expect(n, greaterThan(0));
      expect(failures.length, lessThanOrEqualTo(maxFailures), reason: failures.join('\n'));
    }, skip: dir == null ? 'no s1 install' : false);
  }
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
```
Run it: `dart test test/meta/meta_gamedata_test.dart`. Expect 0 scene failures and at most 2 prop failures (the known chorecorder dev props).
- [ ] **Step 6: Gates and commit:** `git commit -m "Add PropertySet, ToolProps, DependencyLoader, HandleBase and Scene codecs"`

---

### Task 5: Codecs: Chore family, Animation value block, WalkPath

**Files:**
- Modify: `lib/src/meta/codecs.dart`
- Test: `test/meta/codecs_chore_test.dart`

**Interfaces:**
- Produces `postCodecs`: `Chore`, `ChoreResource`, `Animation`, `WalkPath`.

**Wire formats:**
- **Chore post:** `mNumResources × ChoreResource`, then `mNumAgents × ChoreAgent`. Elements are not blocked.
- **ChoreResource post:** if `mbEmbedded`, then `u64 typeCrc; u64 second; value(typeName)`. If `mVersion == 0`, raise.
- **Animation post:**

  ```
  [block]{u32 nValues; u32 bufferSize; u32 nTypes;
          nTypes × {u64 typeCrc; u16 count; u16 ver};
          values grouped by type (each read as its type, unblocked);
          nValues × u32 flags;
          u16 marker;
          if marker == 0: nValues × u64 names}
  ```

- **WalkPath post:** `u32 n × {u64 segTypeCrc; value}`.

- [ ] **Step 1: Failing test** `test/meta/codecs_chore_test.dart`

```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

void rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg);
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
}

MetaPropertySet emptyPs() => MetaPropertySet(2, 0x100, const [], const []);

MetaObject animation({List<(String, List<MetaObject>)> values = const [], bool names = true}) {
  final flat = [for (final (_, vs) in values) ...vs];
  return MetaObject('Animation', fields: {
    'mVersion': 4, 'mFlags': 0, 'mName': const MetaSymbol(0), 'mLength': 0.0, 'mAdditiveMask': 0.0, 'mToolProps': null,
  }, extra: {
    'valueCount': flat.length,
    'bufferSize': 0,
    'types': [for (final (t, vs) in values) (t, vs.length, 0)],
    'values': flat,
    'valueFlags': List.filled(flat.length, 0),
    'marker': names ? 0 : 1,
    'valueNames': names ? List.filled(flat.length, 0) : null,
  });
}

MetaObject kvFloat() => MetaObject('KeyframedValue<float>', fields: {
      'Baseclass_AnimatedValueInterface<T>': MetaObject('AnimatedValueInterface<float>', fields: {
        'Baseclass_AnimationValueInterfaceBase':
            MetaObject('AnimationValueInterfaceBase', fields: {'mName': const MetaSymbol(5), 'mFlags': 0}),
      }),
      'Baseclass_KeyframedValueInterface': null,
      'mMinVal': 0.0,
      'mMaxVal': 1.0,
      'mSamples': [
        MetaObject('KeyframedValue<float>::Sample',
            fields: {'mTime': 0.0, 'mbInterpolateToNextKey': true, 'mTangentMode': 1, 'mValue': 0.5}),
      ],
    });

void main() {
  test('Animation value block: empty, and one KeyframedValue<float>', () {
    rt('Animation', animation());
    rt('Animation', animation(values: [('KeyframedValue<float>', [kvFloat()])]));
  });

  test('ChoreResource with and without an embedded Chore; Chore tails', () {
    MetaObject res({MetaObject? embedded}) => MetaObject('ChoreResource', fields: {
          'mVersion': 2, 'mResName': const MetaSymbol(1), 'mResLength': 1.0, 'mPriority': 0, 'mFlags': 0,
          'mResourceGroup': '', 'mhObject': const MetaHandleBase(0, 0), 'mControlAnimation': animation(),
          'mBlocks': <Object?>[], 'mbNoPose': false, 'mbEmbedded': embedded != null, 'mbEnabled': true,
          'mbIsAgentResource': false, 'mbViewGraphs': false, 'mbViewEmptyGraphs': false, 'mbViewProperties': false,
          'mbViewResourceGroups': false, 'mResourceProperties': emptyPs(), 'mResourceGroupInclude': MetaMap([]),
          'mAAStatus': 0,
        }, extra: embedded == null ? {} : {'embeddedType': 'Chore', 'embeddedSecond': 0, 'embedded': embedded});
    MetaObject chore(List<MetaObject> resources) => MetaObject('Chore', fields: {
          'mName': 'c', 'mFlags': 0, 'mLength': 1.0, 'mNumResources': resources.length, 'mNumAgents': 0,
          'mEditorProps': emptyPs(), 'mChoreSceneFile': '', 'mRenderDelay': 0,
          'mSynchronizedToLocalization': MetaObject('LocalizeInfo', fields: {'mFlags': 0}),
          'mDependencies': null, 'mToolProps': null, 'mWalkPaths': MetaMap([]),
        }, extra: {'resources': resources, 'agents': <MetaObject>[]});
    rt('Chore', chore([res(), res(embedded: chore([res()]))]));
  });
}
```
- [ ] **Step 2: Run, expect a failure** (the test fails because the post codecs don't exist yet)
- [ ] **Step 3: Implement** in `registerCoreCodecs()`

```dart
  postCodecs['Chore'] = PostCodec((r, o) {
    o.extra['resources'] = [for (var i = 0; i < (o['mNumResources'] as int); i++) r.readClass('ChoreResource')];
    o.extra['agents'] = [for (var i = 0; i < (o['mNumAgents'] as int); i++) r.readClass('ChoreAgent')];
  }, (w, o) {
    (o.extra['resources'] as List).cast<MetaObject>().forEach(w.writeClass);
    (o.extra['agents'] as List).cast<MetaObject>().forEach(w.writeClass);
  });
  postCodecs['ChoreResource'] = PostCodec((r, o) {
    if (o['mbEmbedded'] != true) return;
    if (o['mVersion'] == 0) r.fail('embedded chore resource with version 0 not supported');
    final crc = r.u64();
    final second = r.u64();
    final name = r.reg.typeNameOf(crc) ?? r.fail('embedded resource of unknown type ${_hex(crc)}');
    o.extra
      ..['embeddedType'] = name
      ..['embeddedSecond'] = second
      ..['embedded'] = r.read(name);
  }, (w, o) {
    if (o['mbEmbedded'] != true) return;
    final name = o.extra['embeddedType'] as String;
    w
      ..u64(crc64OfName(name))
      ..u64(o.extra['embeddedSecond'] as int)
      ..write(name, o.extra['embedded']);
  });
  postCodecs['Animation'] = PostCodec((r, o) {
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
        types.add((r.reg.typeNameOf(crc) ?? r.fail('animation value of unknown type ${_hex(crc)}'), count, ver));
      }
      o.extra['types'] = types;
      o.extra['values'] = [
        for (final (t, count, _) in types)
          for (var i = 0; i < count; i++) r.read(t)
      ];
      o.extra['valueFlags'] = [for (var i = 0; i < total; i++) r.u32()];
      final marker = r.u16();
      o.extra['marker'] = marker;
      o.extra['valueNames'] = marker == 0 ? [for (var i = 0; i < total; i++) r.u64()] : null;
    }, 'Animation.values');
  }, (w, o) {
    w.block(() {
      final types = (o.extra['types'] as List).cast<(String, int, int)>();
      final values = o.extra['values'] as List;
      w
        ..u32(o.extra['valueCount'] as int)
        ..u32(o.extra['bufferSize'] as int)
        ..u32(types.length);
      for (final (t, count, ver) in types) {
        w
          ..u64(crc64OfName(t))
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
      (o.extra['valueNames'] as List?)?.cast<int>().forEach(w.u64);
    });
  });
  postCodecs['WalkPath'] = PostCodec((r, o) {
    final n = r.u32();
    o.extra['segments'] = [
      for (var i = 0; i < n; i++)
        () {
          final crc = r.u64();
          final name = r.reg.typeNameOf(crc) ?? r.fail('walk path segment of unknown type ${_hex(crc)}');
          return (name, r.read(name));
        }()
    ];
  }, (w, o) {
    final segs = (o.extra['segments'] as List).cast<(String, Object?)>();
    w.u32(segs.length);
    for (final (name, v) in segs) {
      w
        ..u64(crc64OfName(name))
        ..write(name, v);
    }
  });
```
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add Chore, ChoreResource, Animation and WalkPath codecs"`

---

### Task 6: Codecs: Dlg family; MetaFile; gamedata sweep across all six classes

**Files:**
- Modify: `lib/src/meta/codecs.dart`
- Create: `lib/src/meta/meta_file.dart`
- Test: `test/meta/codecs_dlg_test.dart`, `test/meta/meta_file_test.dart`, `test/meta/meta_gamedata_test.dart`

**Interfaces:**
- Produces:
  - `customCodecs`: `DlgChildSet`, `DlgConditionSet`, each a polymorphic list `u32 n × {u64 classCrc; class}` stored as `List<MetaObject>`
  - `postCodecs`:
    - `DlgObjectProps`: if flags & 1, 2, 4, then a user, production and tool PropertySet
    - `DlgVisibilityConditions`: if flags & 1, then a Rule
    - `DlgNodeExchange`: base `mFlags` & 1 means NoteCollection (raise); & 2 means a DlgLineCollection
    - `Dlg`: `u32 nFolders × DlgFolder`, then the polymorphic node list, then an optional `bool` while bytes remain
  - `MetaFile`:
    - `static MetaFile parse(ByteSource src, MetaTypeRegistry reg)`, with fields `header`, `rootType`, `root`, `debug`, `async`
    - `Uint8List toBytes()`

- [ ] **Step 1: Failing tests**

`test/meta/codecs_dlg_test.dart`:
```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

void rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg);
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
}

MetaPropertySet emptyPs() => MetaPropertySet(2, 0x100, const [], const []);

void main() {
  test('DlgObjectProps with user + tool property sets', () {
    rt('DlgObjectProps', MetaObject('DlgObjectProps', fields: {'mFlags': 5}, extra: {'user': emptyPs(), 'tool': emptyPs()}));
  });

  test('DlgVisibilityConditions with a Rule', () {
    MetaObject group() => MetaObject('LogicGroup', fields: {
          'mOperator': 0, 'mItems': MetaMap([]), 'mLogicGroups': <Object?>[], 'mGroupOperator': 0, 'mType': 0, 'mName': ''
        });
    rt('DlgVisibilityConditions', MetaObject('DlgVisibilityConditions', fields: {
      'mbDiesOff': false,
      'mFlags': 1,
      'mDownstreamVisCond': MetaObject('DlgDownstreamVisibilityConditions', fields: {'mNodeTypeFlags': 0, 'mMaxNumNodeEvals': 0}),
      'mScriptVisCond': 'IsFemale()',
    }, extra: {
      'rule': MetaObject('Rule', fields: {
        'mName': '', 'mRuntimePropName': '', 'mFlags': 0, 'mConditions': group(), 'mActions': group(), 'mElse': group(),
        'mAgentCategory': ''
      })
    }));
  });

  test('DlgChildSet polymorphic list (empty)', () => rt('DlgChildSet', <MetaObject>[]));
}
```
`test/meta/meta_file_test.dart`:
```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final reg = MetaTypeRegistry.s1;

  Uint8List file(MetaObject root, {List<int> debug = const [], int? version}) {
    final body = (MetaWriter(reg)..write(root.type, root)).takeBytes();
    final b = BytesBuilder()..add('5VSM'.codeUnits);
    void u32(int v) => b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
    void u64(int v) => b.add(Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little));
    u32(body.length);
    u32(debug.length);
    u32(0);
    u32(1);
    u64(crc64OfName(root.type));
    u32(version ?? reg.versionOf(root.type)!);
    b
      ..add(body)
      ..add(debug);
    return b.toBytes();
  }

  final wbox = MetaObject('WalkBoxes', fields: {
    'mName': 'a.wbox', 'mTris': <Object?>[], 'mVerts': <Object?>[], 'mNormals': <Object?>[], 'mQuads': <Object?>[]
  });

  test('parse → toBytes is byte-identical, debug section kept', () {
    final bytes = file(wbox, debug: [1, 2, 3]);
    final f = MetaFile.parse(MemoryByteSource(bytes, name: 'a.wbox'), reg);
    expect(f.rootType, 'WalkBoxes');
    expect((f.root as MetaObject)['mName'], 'a.wbox');
    expect(f.toBytes(), bytes);
  });

  test('version mismatch is rejected', () {
    expect(() => MetaFile.parse(MemoryByteSource(file(wbox, version: 0x1234)), reg),
        throwsA(isA<TelltaleFormatError>().having((e) => e.message, 'message', contains('version mismatch'))));
  });

  test('trailing bytes in the default section are an error', () {
    final bytes = file(wbox);
    final def = ByteData.sublistView(bytes).getUint32(4, Endian.little);
    final longer = BytesBuilder()
      ..add(bytes.sublist(0, 4))
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, def + 1, Endian.little))
      ..add(bytes.sublist(8))
      ..addByte(0);
    expect(() => MetaFile.parse(MemoryByteSource(longer.toBytes()), reg),
        throwsA(isA<TelltaleFormatError>().having((e) => e.message, 'message', contains('trailing'))));
  });
}
```

- [ ] **Step 2: Run the unit tests, expect a failure**
- [ ] **Step 3: Implement the Dlg codecs** (in `registerCoreCodecs()`)

```dart
  List<MetaObject> readPoly(MetaReader r) {
    final n = r.u32();
    return [
      for (var i = 0; i < n; i++)
        () {
          final crc = r.u64();
          return r.readClass(r.reg.typeNameOf(crc) ?? r.fail('polymorphic object of unknown class ${_hex(crc)}'));
        }()
    ];
  }

  void writePoly(MetaWriter w, List<MetaObject> items) {
    w.u32(items.length);
    for (final o in items) {
      w
        ..u64(crc64OfName(o.type))
        ..writeClass(o);
    }
  }

  for (final t in ['DlgChildSet', 'DlgConditionSet']) {
    customCodecs[t] = CustomCodec((r, _) => readPoly(r), (w, _, v) => writePoly(w, (v as List).cast<MetaObject>()));
  }
  postCodecs['DlgObjectProps'] = PostCodec((r, o) {
    final f = o['mFlags'] as int;
    for (final (bit, name) in const [(1, 'user'), (2, 'production'), (4, 'tool')]) {
      if (f & bit != 0) o.extra[name] = r.read('PropertySet');
    }
  }, (w, o) {
    final f = o['mFlags'] as int;
    for (final (bit, name) in const [(1, 'user'), (2, 'production'), (4, 'tool')]) {
      if (f & bit != 0) w.write('PropertySet', o.extra[name]);
    }
  });
  postCodecs['DlgVisibilityConditions'] = PostCodec((r, o) {
    if ((o['mFlags'] as int) & 1 != 0) o.extra['rule'] = r.readClass('Rule');
  }, (w, o) {
    if ((o['mFlags'] as int) & 1 != 0) w.writeClass(o.extra['rule'] as MetaObject);
  });
  postCodecs['DlgNodeExchange'] = PostCodec((r, o) {
    final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
    if (f & 1 != 0) r.fail('DlgNodeExchange NoteCollection not supported');
    if (f & 2 != 0) o.extra['lines'] = r.readClass('DlgLineCollection');
  }, (w, o) {
    final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
    if (f & 2 != 0) w.writeClass(o.extra['lines'] as MetaObject);
  });
  postCodecs['Dlg'] = PostCodec((r, o) {
    final nf = r.u32();
    o.extra['folders'] = [for (var i = 0; i < nf; i++) r.readClass('DlgFolder')];
    o.extra['nodes'] = readPoly(r);
    if (r.pos < r.end) o.extra['toolFlag'] = r.boolean();
  }, (w, o) {
    final folders = (o.extra['folders'] as List).cast<MetaObject>();
    w.u32(folders.length);
    folders.forEach(w.writeClass);
    writePoly(w, (o.extra['nodes'] as List).cast<MetaObject>());
    if (o.extra.containsKey('toolFlag')) w.boolean(o.extra['toolFlag'] as bool);
  });
```
`readPoly` and `writePoly` are local functions declared inside `registerCoreCodecs()`, before their use.

- [ ] **Step 4: Implement** `lib/src/meta/meta_file.dart`

```dart
import 'dart:typed_data';

import '../errors.dart';
import '../io/byte_source.dart';
import 'meta_header.dart';
import 'meta_reader.dart';
import 'meta_writer.dart';
import 'registry.dart';

/// A whole MSV5/MSV6 file: header, class table, the root value of the default
/// section, and the raw debug/async sections. [toBytes] re-serializes it.
class MetaFile {
  MetaFile._(this.header, this.rootType, this.root, this.debug, this.async, this._reg);

  static MetaFile parse(ByteSource src, MetaTypeRegistry reg) {
    final h = parseMetaHeader(src);
    final names = <String, int>{};
    String? rootType;
    for (final c in h.classes) {
      final n = reg.typeNameOf(c.typeCrc);
      if (n != null) names[n] = c.versionCrc;
      rootType ??= n ?? (throw TelltaleFormatError('root class ${c.typeCrc} unknown', source: src.name));
    }
    if (rootType == null) throw TelltaleFormatError('empty class table', source: src.name);
    final base = h.headerSize;
    final def = src.read(base, h.defaultSize);
    final r = MetaReader(def, reg, source: src.name, fileVersions: names);
    final root = r.read(rootType);
    if (r.pos != def.length) {
      throw TelltaleFormatError('${def.length - r.pos} trailing bytes in default section',
          source: src.name, offset: base + r.pos);
    }
    return MetaFile._(h, rootType, root, src.read(base + h.defaultSize, h.debugSize),
        src.read(base + h.defaultSize + h.debugSize, h.asyncSize), reg);
  }

  final MetaHeader header;
  final String rootType;
  final Object? root;
  final Uint8List debug;
  final Uint8List async;
  final MetaTypeRegistry _reg;

  Uint8List toBytes() {
    final body = (MetaWriter(_reg)..write(rootType, root)).takeBytes();
    final w = MetaWriter(_reg)..bytes(Uint8List.fromList(header.version.split('').reversed.join().codeUnits));
    final sizes = [body.length, debug.length, async.length];
    for (var i = 0; i < 3; i++) {
      w.u32(sizes[i] | (header.compressed[i] ? 0x80000000 : 0));
    }
    w.u32(header.classes.length);
    for (final c in header.classes) {
      w
        ..u64(c.typeCrc)
        ..u32(c.versionCrc);
    }
    w
      ..bytes(body)
      ..bytes(debug)
      ..bytes(async);
    return w.takeBytes();
  }
}
```
Export `meta_file.dart`.

- [ ] **Step 5: Run the unit tests, expect PASS**
- [ ] **Step 6: Extend and run the gamedata sweep.** In `test/meta/meta_gamedata_test.dart`, replace the class list with:
```dart
    ('scene', 1, 0),
    ('wbox', 1, 0),
    ('dlog', 1, 0),
    ('landb', 3, 0),
    ('prop', 10, 2),
    ('chore', 20, 0),
```
Run `dart test test/meta/meta_gamedata_test.dart`. Expected: every class within its failure budget. Investigate any other failure with superpowers:systematic-debugging, starting from the printed type, member and offset.
  - Fix a descriptor-name spelling or a codec.
  - Never loosen the block check.
  - Record new format facts in `docs/formats/narrative.md`.
- [ ] **Step 7: Gates and commit:** `git commit -m "Add Dlg codecs, MetaFile, and S1 narrative-class round-trip sweep"`

---

### Task 7: Typed JSON rendering and `mcsm json`

**Files:**
- Create: `packages/telltale/lib/src/meta/meta_json.dart`, `tools/mcsm/lib/src/meta_json_job.dart`, `tools/mcsm/lib/src/commands/json_command.dart`
- Test: `packages/telltale/test/meta/meta_json_test.dart`, `tools/mcsm/test/json_command_test.dart`
- Modify: `packages/telltale/lib/telltale.dart`, `tools/mcsm/lib/mcsm_tool.dart`

**Interfaces:**
- Produces:
  - `Object? metaToJson(Object? value, {SymbolNames? names})`, returning JSON-encodable maps, lists and primitives
  - `class JsonJobResult { int files; List<String> failures; }`
  - `JsonJobResult runJsonJob({required String installDir, required String archivePath, required List<String> names, required List<String> symbolNames, String? outDir, required bool check})`
  - `JsonCommand`: `mcsm json <install> --glob <g> [--out DIR] [--check] [--jobs N]`

JSON shape:
- **MetaObject:** `{"$type": t, …fields, "$extra": {…}}`
- **MetaPropertySet:** `{"$type":"PropertySet","version":v,"flags":f,"parents":[handle…],"props":[{"type":T,"key":sym,"value":…}],"embedded":…}`
- **MetaSymbol:** `{"$sym":hex,"name":n?}`
- **MetaHandle:** `{"$handle":hex,"file":n?}`
- **MetaHandleBase:** `{"$handle":hex,"file":n?,"typeCrc":hex}` (`typeCrc` only when the name is non-zero)
- **MetaMap:** `{"$map":[[k,v],…]}`
- **MetaU64:** `{"$u64":hex}`
- **double:** a finite number, or the string `"NaN"`, `"Infinity"` or `"-Infinity"`
- **Records** (custom tails stored as Dart records, e.g. Animation `types`, WalkPath `segments`): a JSON list of the record fields

- [ ] **Step 1: Failing tests**

`packages/telltale/test/meta/meta_json_test.dart`:
```dart
import 'dart:convert';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final names = MapSymbolNames(['a.wbox', 'Walk Boxes', 'scene.prop']);
  test('objects, symbols, handles, maps, u64, non-finite doubles', () {
    final v = MetaObject('X', fields: {
      's': MetaSymbol(crc64OfName('walk boxes')),
      'h': MetaHandle(crc64OfName('a.wbox')),
      'm': MetaMap([(1, 2)]),
      'u': const MetaU64(-1),
      'd': double.nan,
      'l': [1.5, true, 'x'],
      'r': [('Chore', 2, 0)],
    }, extra: {'agents': <Object?>[]});
    final j = metaToJson(v, names: names) as Map;
    expect(j[r'$type'], 'X');
    expect(j['s'], {r'$sym': hex64(crc64OfName('walk boxes')), 'name': 'Walk Boxes'});
    expect(j['h'], {r'$handle': hex64(crc64OfName('a.wbox')), 'file': 'a.wbox'});
    expect(j['m'], {r'$map': [[1, 2]]});
    expect(j['u'], {r'$u64': 'ffffffffffffffff'});
    expect(j['d'], 'NaN');
    expect(j['r'], [['Chore', 2, 0]]);
    expect(j[r'$extra'], {'agents': []});
    expect(() => jsonEncode(j), returnsNormally);
  });

  test('property set renders parents and typed props', () {
    final p = MetaPropertySet(2, 0x100, [crc64OfName('scene.prop')], [
      MetaPropGroup('Handle<WalkBoxes>', [(crc64OfName('walk boxes'), MetaHandle(crc64OfName('a.wbox')))])
    ]);
    final j = metaToJson(p, names: names) as Map;
    expect((j['parents'] as List).single, {r'$handle': hex64(crc64OfName('scene.prop')), 'file': 'scene.prop'});
    expect((j['props'] as List).single['type'], 'Handle<WalkBoxes>');
  });
}
```
`tools/mcsm/test/json_command_test.dart`:
```dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List wboxFile(String name) {
  final reg = MetaTypeRegistry.s1;
  final root = MetaObject('WalkBoxes', fields: {
    'mName': name, 'mTris': <Object?>[], 'mVerts': <Object?>[], 'mNormals': <Object?>[], 'mQuads': <Object?>[]
  });
  final body = (MetaWriter(reg)..write('WalkBoxes', root)).takeBytes();
  final w = MetaWriter(reg)
    ..bytes(Uint8List.fromList('5VSM'.codeUnits))
    ..u32(body.length)
    ..u32(0)
    ..u32(0)
    ..u32(1)
    ..u64(crc64OfName('WalkBoxes'))
    ..u32(reg.versionOf('WalkBoxes')!)
    ..bytes(body);
  return w.takeBytes();
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('json');
    buildFakeInstall('${dir.path}/game', archives: {
      'a.ttarch2': {
        'good.wbox': wboxFile('good.wbox'),
        'bad.wbox': Uint8List.fromList([0x35, 0x56, 0x53, 0x4D, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x30]),
      },
    }, resdescs: {
      '_resdesc_50_A.lua': resdescSource(name: 'A', priority: 0, mode: 'constant', archives: ['a.ttarch2']),
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('json export writes one file per winner; check records failures and continues', () async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {})
        .run(['json', '${dir.path}/game', '--glob', '*.wbox', '--out', '${dir.path}/o', '--jobs', '1']);
    expect(code, 1);
    final j = jsonDecode(File('${dir.path}/o/json/wbox/good.wbox.json').readAsStringSync()) as Map;
    expect(j[r'$type'], 'WalkBoxes');
    expect(out.toString(), contains('bad.wbox'));
    expect(out.toString(), contains('1 failed'));
  });

  test('json check records failures and continues', () async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {})
        .run(['json', '${dir.path}/game', '--glob', '*.wbox', '--check', '--jobs', '2']);
    expect(code, 1);
    expect(out.toString(), contains('2 files, 1 failed'));
  });
}
```
- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `lib/src/meta/meta_json.dart`

```dart
import '../hash/crc64.dart';
import 'symbol_names.dart';
import 'value.dart';

Object? _num(double d) => d.isNaN ? 'NaN' : (d.isInfinite ? (d > 0 ? 'Infinity' : '-Infinity') : d);

/// Lossless, typed, JSON-encodable rendering of a MetaValue tree.
Object? metaToJson(Object? v, {SymbolNames? names}) {
  Object? go(Object? x) {
    switch (x) {
      case null || bool() || int() || String():
        return x;
      case double d:
        return _num(d);
      case MetaSymbol s:
        return {r'$sym': hex64(s.crc), if (names?.nameOf(s.crc) != null) 'name': names!.nameOf(s.crc)};
      case MetaHandle h:
        return {r'$handle': hex64(h.crc), if (names?.nameOf(h.crc) != null) 'file': names!.nameOf(h.crc)};
      case MetaHandleBase h:
        return {
          r'$handle': hex64(h.crc),
          if (names?.nameOf(h.crc) != null) 'file': names!.nameOf(h.crc),
          if (h.crc != 0) 'typeCrc': hex64(h.typeCrc),
        };
      case MetaU64 u:
        return {r'$u64': hex64(u.value)};
      case MetaMap m:
        return {r'$map': [for (final (k, val) in m.entries) [go(k), go(val)]]};
      case MetaPropertySet p:
        return {
          r'$type': 'PropertySet',
          'version': p.version,
          'flags': p.flags,
          'parents': [for (final c in p.parents) go(MetaHandle(c))],
          'props': [
            for (final g in p.groups)
              for (final (k, val) in g.entries) {'type': g.typeName, 'key': go(MetaSymbol(k)), 'value': go(val)}
          ],
          if (p.embedded != null) 'embedded': go(p.embedded),
        };
      case MetaObject o:
        return {
          r'$type': o.type,
          for (final e in o.fields.entries) e.key: go(e.value),
          if (o.extra.isNotEmpty) r'$extra': {for (final e in o.extra.entries) e.key: go(e.value)},
        };
      case List l:
        return [for (final e in l) go(e)];
      case (Object?, Object?) r:
        return [go(r.$1), go(r.$2)];
      case (Object?, Object?, Object?) r:
        return [go(r.$1), go(r.$2), go(r.$3)];
      default:
        return x.toString();
    }
  }

  return go(v);
}
```
Note: a `MetaPropertySet` rendered this way loses the per-group grouping order. That's harmless for JSON, because byte losslessness is proven by the binary round-trip, and each prop's type stays explicit. Export the file.

- [ ] **Step 4: Implement the job and the command**

`tools/mcsm/lib/src/meta_json_job.dart`:
```dart
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';

import 'util.dart';

class JsonJobResult {
  JsonJobResult(this.files, this.failures);
  final int files;
  final List<String> failures;
}

/// Parses (and optionally exports or round-trip checks) the named winners of one archive.
JsonJobResult runJsonJob({
  required String installDir,
  required String archivePath,
  required List<String> names,
  required List<String> symbolNames,
  String? outDir,
  required bool check,
}) {
  final inst = GameInstall.open(installDir);
  final reg = MetaTypeRegistry.s1;
  final syms = MapSymbolNames(symbolNames);
  final failures = <String>[];
  var files = 0;
  Tta4Archive? a;
  try {
    a = inst.openArchive(archivePath);
    for (final n in names) {
      files++;
      try {
        final e = a.lookup(n) ?? (throw TelltaleFormatError('missing entry', source: n));
        final src = a.open(e);
        final f = MetaFile.parse(src, reg);
        if (check) {
          final original = src.read(0, e.size);
          final again = f.toBytes();
          if (again.length != original.length || !_same(again, original)) {
            failures.add('$n: round-trip differs');
          }
        }
        if (outDir != null) {
          final ext = n.contains('.') ? n.substring(n.lastIndexOf('.') + 1).toLowerCase() : 'none';
          File('$outDir/json/$ext/${safeFileName(n)}.json')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(metaToJson(f.root, names: syms)));
        }
      } on TelltaleFormatError catch (err) {
        failures.add('$n: ${err.message}');
      }
    }
  } on TelltaleFormatError catch (err) {
    failures.add('${baseName(archivePath)}: ${err.message}');
  } finally {
    a?.close();
  }
  return JsonJobResult(files, failures);
}

bool _same(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
```
`tools/mcsm/lib/src/commands/json_command.dart`:
```dart
import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../meta_json_job.dart';
import '../util.dart';
import 'info_command.dart';

class JsonCommand extends Command<int> {
  JsonCommand(this.out) {
    argParser
      ..addOption('glob', help: 'Which winning files (e.g. "*.chore").', defaultsTo: '*')
      ..addOption('out', help: 'Write <out>/json/<ext>/<name>.json.')
      ..addFlag('check', help: 'Verify byte-exact re-serialization; write nothing unless --out.')
      ..addOption('jobs', abbr: 'j', defaultsTo: '${Platform.numberOfProcessors}');
  }
  final StringSink out;
  @override
  final name = 'json';
  @override
  final description = 'Export MetaStream files as typed JSON and/or verify lossless round-trip.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final inst = GameInstall.open(dir);
    final re = globToRegExp(argResults!['glob'] as String);
    final outDir = argResults!['out'] as String?;
    final check = argResults!['check'] as bool;
    final jobs = int.parse(argResults!['jobs'] as String);
    final vfs = GameVfs.mount(inst, tolerant: true);
    warnFailed(vfs);
    final byArchive = <String, List<String>>{};
    final allNames = <String>[];
    for (final copies in vfs.allCopies()) {
      final c = copies.first;
      allNames.add(c.name);
      if (re.hasMatch(c.name)) byArchive.putIfAbsent(c.mount.path, () => []).add(c.name);
    }
    vfs.close();
    final symbolNames = [
      ...allNames,
      ...SymbolTable.fromExecutable(inst.readExecutable()).names,
    ];
    final archives = byArchive.keys.toList()..sort();
    final results = await runPool(archives, jobs, (String p) {
      final names = byArchive[p]!;
      return Isolate.run(() => runJsonJob(
          installDir: dir, archivePath: p, names: names, symbolNames: symbolNames, outDir: outDir, check: check));
    });
    final files = results.fold<int>(0, (n, r) => n + r.files);
    final failures = [for (final r in results) ...r.failures]..sort();
    out.writeln('$files files, ${failures.length} failed');
    for (final f in failures.take(200)) {
      out.writeln('  $f');
    }
    return failures.isEmpty ? 0 : 1;
  }
}
```
Add `Iterable<String> get names => _names.values;` to `SymbolTable`. Register `JsonCommand(out)` in `buildRunner`.

- [ ] **Step 5: Run both packages' tests, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add typed JSON rendering and mcsm json (export + round-trip check)"`

---

### Task 8: Full S1 sweep, slice export, docs

- [ ] **Step 1:** `dart run tools/mcsm/bin/mcsm.dart json s1 --glob '*.<ext>' --check` for each of scene, prop, chore, dlog, landb and wbox. Record the counts and failures.
- [ ] **Step 2:** Export the slice's narrative JSON for inspection: `mcsm json s1 --glob '*forestTreehouse*' --out $MCSM_DATA/converted/s1`, plus `env_foresttreehouse_english.landb` and `adv_forestTreeHouse.wbox`. Spot-check that the JSON shows agent names, prop keys and dialog nodes.
- [ ] **Step 3:** Write `docs/reports/2026-10-10-sp2a-meta-sweep.md` (numbers only). Update `docs/formats/narrative.md` with anything new, and `docs/memory` with the status.
- [ ] **Step 4: Commit:** `git commit -m "Record SP2a sweep results"`
