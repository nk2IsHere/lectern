# Telltale Unpacker & Catalog Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pure-Dart `telltale` library and an `mcsm` CLI that read, verify and catalog every `.ttarch2` archive and encrypted Lua file of Minecraft: Story Mode S1 and S2, without extracting the archives.

**Architecture:** Strictly layered:
- byte sources (pooled file handles);
- container: NCTT/ZCTT/ECTT chunk stream with on-demand Telltale-Blowfish decrypt and raw inflate;
- TTA4 archive table;
- resource-descriptor sets and VFS search order;
- typed readers: Lua decode, Lua 5.2 bytecode loader with a straight-line evaluator, meta headers, RTTI-derived symbol table, sniffing;
- CLI, which fans archives out over isolates.

Every layer is tested with synthetic data built by `package:telltale/testing.dart`. Tests tagged `gamedata` check invariants against `s1/` and `s2/`.

**Tech Stack:** Dart 3.13 (pub workspace, `sdk: ^3.10.0`), `package:test`, `package:lints`, `package:args` (CLI only). Inflate uses `dart:io` `ZLibDecoder(raw: true)`.

**Spec:** `docs/superpowers/specs/2026-10-10-telltale-unpacker-design.md`. Format facts are in `docs/formats/*.md`.

## Global Constraints

- `packages/telltale` must not import `package:flutter`, `dart:ui` or `dart:ffi`. Only `lib/src/io/` and `lib/src/testing/` may import `dart:io`.
- Never commit game bytes. Tests use synthetic fixtures or read `s1/` / `s2/` at test time (tag `gamedata`, skipped when absent).
- Data output goes under `/Volumes/external/mcsm-data/` (env `MCSM_DATA`). Never write large outputs to the internal disk.
- Name and type hash: CRC-64/ECMA-182 (poly `0x42F0E1EBA9EA3693`, init 0, no reflection, no xorout) of the ASCII-lowercased string. Format 64-bit values as hex with `hex64()`, never `toRadixString` on a possibly negative int.
- Telltale Blowfish = modified variant (`S0[118]=0xC29E5C5E`; encrypt round keys `[0,3,4,1,2,5..15]`; key schedule uses standard rounds), little-endian words, ECB, tail `len % 8` left plain. Keys are in `docs/formats/ttarch2.md`.
- The library is Dart VM–only, because the 64-bit integer CRC needs native ints. That is acceptable for pipeline tooling.
- Copy no code from community tools. Facts are allowed, and comments cite the `docs/formats` file they come from.
- Gates before each commit: `dart analyze` reports no issues, `dart format --set-exit-if-changed .` is clean, and `dart test` passes for the touched package.

## Review Focus

1. **Reads that cross a chunk boundary, and a short last chunk.** These must be byte-exact; reading past the end must throw `RangeError`. Tests: `ZCTT read spanning three chunks`, `last chunk short` (Task 3).
2. **Wrong key or corrupted chunk.** This must surface as `TelltaleFormatError` naming the archive, never a raw `FormatException`/`RangeError` from deep inside. Tests: `wrong season key is a TelltaleFormatError` (Task 6), `garbage LEo is a format error` (Task 7).
3. **Many archives mounted at once.** Mounting a season (~220 archives) must not exhaust OS file handles. Test: `pool closes least-recently-used handles` (Task 2).
4. **One unreadable file during catalog/verify.** It must be recorded, and the run must continue and report it. Tests: `bad file recorded, run continues` (Task 15), `verify reports a corrupt entry and exits 1` (Task 14).
5. **Override precedence.** A patch set mapped into `<Boot>` must beat Boot's own archive. Disabled bootable/localization sets must not be searched. Tests: the `GameVfs precedence` group (Task 10).

---

## File Structure

```
pubspec.yaml, analysis_options.yaml        workspace root
packages/telltale/
  lib/telltale.dart                        public API exports
  lib/testing.dart                         test-support exports (writer, fake install)
  lib/src/errors.dart                      TelltaleFormatError
  lib/src/hash/crc64.dart                  crc64(), crc64OfName(), hex64(), ucmp()
  lib/src/io/byte_source.dart              ByteSource, MemoryByteSource, SliceSource, ByteReader
  lib/src/io/file_byte_source.dart         FileByteSource (lazy, pooled handles)
  lib/src/io/inflate.dart                  rawInflate
  lib/src/io/game_install.dart             GameInstall (dir listing, exe, openArchive)
  lib/src/container/container.dart         ContainerKind, ChunkDecryptor, openContainer, ContainerStream
  lib/src/archive/tta4.dart                Tta4Entry, Tta4Archive
  lib/src/crypto/blowfish_tables.dart      GENERATED pi constants
  lib/src/crypto/blowfish.dart             Blowfish (standard + Telltale)
  lib/src/game/profile.dart                GameId, GameProfile (keys)
  lib/src/lua/lua_file.dart                LuaEncryption, LuaForm, DecodedLua, decodeLua
  lib/src/lua/lua52.dart                   LuaChunk, LuaProto (5.2 binary chunk loader)
  lib/src/lua/lua_eval.dart                LuaTable, LuaNative, runStraightLine
  lib/src/vfs/resdesc.dart                 EnableMode, ArchiveSet, evalResdescSource, readResdesc
  lib/src/vfs/search_order.dart            resolveSearchOrder (pure)
  lib/src/vfs/game_vfs.dart                MountedArchive, FileCopy, GameVfs
  lib/src/sniff/sniff.dart                 sniff()
  lib/src/meta/meta_header.dart            MetaClassRef, MetaHeader, parseMetaHeader
  lib/src/meta/symbols.dart                demangleRtti, normalizeTypeName, SymbolTable
  lib/src/testing/archive_writer.dart      wrapNctt, wrapChunked, buildTta4
  lib/src/testing/lua_writer.dart          buildLua52Chunk, iABC/iABx encoders
  lib/src/testing/fake_install.dart        buildFakeInstall
  tool/gen_blowfish_tables.dart            generator (pi digits via BigInt Machin)
  test/...                                 mirrors lib/src; gamedata tests tagged
tools/mcsm/
  bin/mcsm.dart
  lib/mcsm_tool.dart                       buildRunner()
  lib/src/util.dart                        globToRegExp, runPool, defaultOutDir, safeFileName
  lib/src/commands/{info,ls,cat,extract,verify,catalog}_command.dart
  lib/src/verify.dart                      ArchiveReport, verifyArchiveAt
  lib/src/catalog.dart                     CatalogRecord, scanArchiveAt, buildCatalog, summaries
  test/...
```

---

### Task 1: Workspace scaffold and CRC-64

**Files:**
- Create: `pubspec.yaml`, `analysis_options.yaml`, `packages/telltale/{pubspec.yaml,analysis_options.yaml,lib/telltale.dart,lib/src/hash/crc64.dart}`
- Test: `packages/telltale/test/hash/crc64_test.dart`
- Modify: `.gitignore` (add `.dart_tool/`, `build/`)

**Interfaces:**
- Produces:
  - `int crc64(List<int> bytes)`
  - `int crc64OfName(String name)`
  - `String hex64(int v)` (16 lowercase hex digits, unsigned)
  - `int ucmp(int a, int b)` (unsigned 64-bit compare)

- [ ] **Step 1: Scaffold**

`pubspec.yaml`:
```yaml
name: mcsm_workspace
publish_to: none
environment:
  sdk: ^3.10.0
workspace:
  - packages/telltale
```
`analysis_options.yaml` (root and `packages/telltale/`): `include: package:lints/recommended.yaml`

`packages/telltale/pubspec.yaml`:
```yaml
name: telltale
description: Reads Telltale Tool game data (ttarch2 archives, encrypted Lua, meta streams).
publish_to: none
environment:
  sdk: ^3.10.0
resolution: workspace
```
Run `cd packages/telltale && dart pub add --dev test lints`, then `dart pub get` from the root. Append `.dart_tool/` and `build/` to `.gitignore`.

- [ ] **Step 2: Failing test** `test/hash/crc64_test.dart`

```dart
import 'dart:convert';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('CRC-64/ECMA-182 check value', () {
    expect(crc64(ascii.encode('123456789')), 0x6C40DF5F0B497347);
  });
  test('empty input hashes to 0', () => expect(crc64(const []), 0));
  test('name hash matches a real TTA4 entry (s1 voice archive)', () {
    expect(crc64OfName('367088355.wav'), 7925251099862704);
  });
  test('name hash is ASCII case-insensitive', () {
    expect(crc64OfName('Foo_Bar.D3DTX'), crc64OfName('foo_bar.d3dtx'));
  });
  test('hex64 is unsigned and padded', () {
    expect(hex64(0x1c27f9509026b0), '001c27f9509026b0');
    expect(hex64(-1), 'ffffffffffffffff');
  });
  test('ucmp orders as unsigned', () {
    expect(ucmp(1, 2), lessThan(0));
    expect(ucmp(-1, 1), greaterThan(0)); // 0xFFFF... > 1
    expect(ucmp(5, 5), 0);
  });
}
```

- [ ] **Step 3: Run, expect a compile failure:** `dart test test/hash/crc64_test.dart`
- [ ] **Step 4: Implement** `lib/src/hash/crc64.dart`

```dart
import 'dart:convert';

/// CRC-64/ECMA-182: poly 0x42F0E1EBA9EA3693, init 0, MSB-first, no xorout.
/// Telltale hashes resource names and type names with it (docs/formats/ttarch2.md).
/// Needs 64-bit ints (Dart VM).
const int _poly = 0x42F0E1EBA9EA3693;

final List<int> _table = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0 ? (crc << 1) ^ _poly : crc << 1;
  }
  return crc;
}, growable: false);

int crc64(List<int> bytes) {
  var crc = 0;
  for (final b in bytes) {
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}

/// Hash of a resource or type name: ASCII-lowercased UTF-8 bytes.
int crc64OfName(String name) {
  final bytes = utf8.encode(name);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b >= 0x41 && b <= 0x5A) bytes[i] = b + 0x20;
  }
  return crc64(bytes);
}

/// 16 hex digits of [v] read as unsigned 64-bit.
String hex64(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') + (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

/// Unsigned 64-bit comparison (Dart ints are signed).
int ucmp(int a, int b) => (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);
```
`lib/telltale.dart`:
```dart
/// Reads Telltale Tool game data.
library;

export 'src/hash/crc64.dart';
```
- [ ] **Step 5: Run, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add Dart workspace and CRC-64/ECMA-182 name hashing"`

---

### Task 2: Errors, byte sources (pooled file handles) and the LE reader

**Files:**
- Create: `lib/src/errors.dart`, `lib/src/io/byte_source.dart`, `lib/src/io/file_byte_source.dart`
- Test: `test/io/byte_source_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Produces:
  - `TelltaleFormatError(String message, {String? source, int? offset})`
  - `abstract interface class ByteSource { String get name; int get length; Uint8List read(int offset, int length); void close(); }`
  - `void checkReadRange(ByteSource s, int offset, int length)` (throws `RangeError`)
  - `MemoryByteSource(Uint8List, {String name})`
  - `SliceSource(ByteSource parent, int start, int length, {String? name})`
  - `ByteReader(Uint8List, {String source, int baseOffset})`: `position`, `remaining`, `u8/u16/u32/u64/bytes(n)`; an overrun throws `TelltaleFormatError(source, baseOffset+position)`
  - `FileByteSource.open(String path)`: lazy and pooled; `static int maxOpenHandles = 128`

- [ ] **Step 1: Failing tests** `test/io/byte_source_test.dart`

```dart
import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final data = Uint8List.fromList(List.generate(32, (i) => i));

  group('MemoryByteSource', () {
    test('reads ranges', () {
      final s = MemoryByteSource(data);
      expect(s.length, 32);
      expect(s.read(4, 3), [4, 5, 6]);
    });
    test('read past end throws RangeError', () {
      expect(() => MemoryByteSource(data).read(30, 4), throwsRangeError);
    });
  });

  test('SliceSource offsets into parent and bounds-checks', () {
    final s = SliceSource(MemoryByteSource(data), 10, 5);
    expect(s.length, 5);
    expect(s.read(1, 2), [11, 12]);
    expect(() => s.read(4, 2), throwsRangeError);
  });

  group('ByteReader', () {
    test('little-endian integers', () {
      final r = ByteReader(Uint8List.fromList(
          [1, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12, 8, 7, 6, 5, 4, 3, 2, 1]));
      expect(r.u8(), 1);
      expect(r.u16(), 0x1234);
      expect(r.u32(), 0x12345678);
      expect(r.u64(), 0x0102030405060708);
      expect(r.remaining, 0);
    });
    test('overrun throws TelltaleFormatError with source and absolute offset', () {
      final r = ByteReader(Uint8List(2), source: 'x.ttarch2', baseOffset: 100);
      r.u8();
      expect(
          () => r.u32(),
          throwsA(isA<TelltaleFormatError>()
              .having((e) => e.source, 'source', 'x.ttarch2')
              .having((e) => e.offset, 'offset', 101)));
    });
  });

  group('FileByteSource', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tt'));
    tearDown(() {
      FileByteSource.maxOpenHandles = 128;
      dir.deleteSync(recursive: true);
    });

    test('reads a real file', () {
      final f = File('${dir.path}/a.bin')..writeAsBytesSync(data);
      final s = FileByteSource.open(f.path);
      expect(s.length, 32);
      expect(s.read(30, 2), [30, 31]);
      expect(s.name, endsWith('a.bin'));
      s.close();
      expect(() => s.read(0, 1), throwsStateError);
    });

    test('pool closes least-recently-used handles', () {
      FileByteSource.maxOpenHandles = 2;
      final sources = [
        for (var i = 0; i < 5; i++)
          FileByteSource.open((File('${dir.path}/$i.bin')..writeAsBytesSync([i, i])).path)
      ];
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 5; i++) {
          expect(sources[i].read(1, 1), [i]);
        }
      }
      expect(FileByteSource.openHandleCount, lessThanOrEqualTo(2));
      for (final s in sources) {
        s.close();
      }
      expect(FileByteSource.openHandleCount, 0);
    });
  });
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`lib/src/errors.dart`:
```dart
/// Malformed or unsupported Telltale data. Carries where it happened.
class TelltaleFormatError implements Exception {
  TelltaleFormatError(this.message, {this.source, this.offset});
  final String message;
  final String? source;
  final int? offset;

  @override
  String toString() {
    final where = [
      if (source != null) source,
      if (offset != null) '@0x${offset!.toRadixString(16)}',
    ].join(' ');
    return 'TelltaleFormatError: $message${where.isEmpty ? '' : ' [$where]'}';
  }
}
```
`lib/src/io/byte_source.dart`:
```dart
import 'dart:typed_data';

import '../errors.dart';

/// Random-access, synchronous view of bytes (file, memory, slice, or decoded stream).
abstract interface class ByteSource {
  String get name;
  int get length;

  /// Exactly [length] bytes at [offset]; throws [RangeError] if out of bounds.
  Uint8List read(int offset, int length);
  void close();
}

void checkReadRange(ByteSource s, int offset, int length) {
  if (offset < 0 || length < 0 || offset + length > s.length) {
    throw RangeError('read($offset, $length) outside ${s.name} (length ${s.length})');
  }
}

class MemoryByteSource implements ByteSource {
  MemoryByteSource(this._bytes, {this.name = 'memory'});
  final Uint8List _bytes;
  @override
  final String name;
  @override
  int get length => _bytes.length;
  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    return Uint8List.sublistView(_bytes, offset, offset + length);
  }

  @override
  void close() {}
}

class SliceSource implements ByteSource {
  SliceSource(this._parent, this._start, this.length, {String? name})
      : name = name ?? '${_parent.name}[$_start+$length]' {
    if (_start < 0 || length < 0 || _start + length > _parent.length) {
      throw RangeError('slice $_start+$length outside ${_parent.name}');
    }
  }
  final ByteSource _parent;
  final int _start;
  @override
  final int length;
  @override
  final String name;
  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    return _parent.read(_start + offset, length);
  }

  /// The parent owns the underlying resource.
  @override
  void close() {}
}

/// Little-endian cursor over a byte buffer.
class ByteReader {
  ByteReader(this._bytes, {this.source = '?', this.baseOffset = 0})
      : _data = ByteData.sublistView(_bytes);
  final Uint8List _bytes;
  final ByteData _data;
  final String source;
  final int baseOffset;
  int position = 0;

  int get remaining => _bytes.length - position;

  void _need(int n) {
    if (n < 0 || position + n > _bytes.length) {
      throw TelltaleFormatError('unexpected end of data (need $n bytes)',
          source: source, offset: baseOffset + position);
    }
  }

  int u8() {
    _need(1);
    return _bytes[position++];
  }

  int u16() {
    _need(2);
    final v = _data.getUint16(position, Endian.little);
    position += 2;
    return v;
  }

  int u32() {
    _need(4);
    final v = _data.getUint32(position, Endian.little);
    position += 4;
    return v;
  }

  int u64() {
    _need(8);
    final v = _data.getUint64(position, Endian.little);
    position += 8;
    return v;
  }

  Uint8List bytes(int n) {
    _need(n);
    final v = Uint8List.sublistView(_bytes, position, position + n);
    position += n;
    return v;
  }
}
```
`lib/src/io/file_byte_source.dart`:
```dart
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'byte_source.dart';

/// File-backed [ByteSource]. OS handles are opened lazily and pooled per isolate
/// (LRU, [maxOpenHandles]) so a whole season's archives can be mounted at once.
class FileByteSource implements ByteSource {
  FileByteSource._(this.name, this.length);

  factory FileByteSource.open(String path) => FileByteSource._(path, File(path).lengthSync());

  static int maxOpenHandles = 128;
  static final _pool = LinkedHashMap<FileByteSource, RandomAccessFile>.identity();
  static int get openHandleCount => _pool.length;

  @override
  final String name;
  @override
  final int length;
  bool _closed = false;

  RandomAccessFile _handle() {
    if (_closed) throw StateError('$name is closed');
    final hit = _pool.remove(this);
    if (hit != null) return _pool[this] = hit;
    while (_pool.isNotEmpty && _pool.length >= maxOpenHandles) {
      _pool.remove(_pool.keys.first)!.closeSync();
    }
    return _pool[this] = File(name).openSync();
  }

  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    final f = _handle()..setPositionSync(offset);
    final out = Uint8List(length);
    var got = 0;
    while (got < length) {
      final n = f.readIntoSync(out, got, length);
      if (n == 0) throw RangeError('short read in $name at ${offset + got}');
      got += n;
    }
    return out;
  }

  @override
  void close() {
    _closed = true;
    _pool.remove(this)?.closeSync();
  }
}
```
Add exports `src/errors.dart`, `src/io/byte_source.dart`, `src/io/file_byte_source.dart`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add byte sources with pooled file handles and LE reader"`

---

### Task 3: Container stream (NCTT / ZCTT / ECTT) and the archive writer

**Files:**
- Create: `lib/src/io/inflate.dart`, `lib/src/container/container.dart`, `lib/src/testing/archive_writer.dart`, `lib/testing.dart`, `test/support/gamedata.dart`
- Test: `test/container/container_test.dart`, `test/container/container_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `ByteSource`, `ByteReader`, `TelltaleFormatError`.
- Produces:
  - `typedef ChunkDecryptor = Uint8List Function(Uint8List chunk)`
  - `typedef Inflater = Uint8List Function(Uint8List compressed)`
  - `Uint8List rawInflate(Uint8List)`
  - `enum ContainerKind { nctt, zctt, ectt }`
  - `ContainerKind containerKindOf(ByteSource)`
  - `ContainerStream openContainer(ByteSource file, {ChunkDecryptor? decrypt, Inflater inflate = rawInflate, int cacheChunks = 64})`
  - `ContainerStream implements ByteSource`: `kind`, `chunkCount` (0 for NCTT), `verifyAllChunks()`. **`close()` closes the underlying file**: the container owns it.
  - Testing:
    - `wrapNctt(Uint8List stream)`
    - `wrapChunked(Uint8List stream, {required ContainerKind kind, int chunkSize = 0x10000, Uint8List Function(Uint8List)? encrypt})`
  - Test helpers:
    - `String? gameDir(String season)` (env `MCSM_S1`/`MCSM_S2` or `../../s1`)
    - `List<File> archivesOf(String dir)`

Facts are in `docs/formats/ttarch2.md` (container section). A stored chunk exactly `chunkSize` long is treated as uncompressed, defensively (MCSM has none).

- [ ] **Step 1: Write the writer and helpers**

`lib/src/testing/archive_writer.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import '../container/container.dart';
import '../hash/crc64.dart';

Uint8List _u16(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
Uint8List _u64(int v) => Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little);

/// NCTT container around a decoded stream.
Uint8List wrapNctt(Uint8List stream) =>
    (BytesBuilder()..add('NCTT'.codeUnits)..add(_u64(stream.length))..add(stream)).toBytes();

/// ZCTT/ECTT container: raw-deflated chunks, optionally encrypted after compression.
Uint8List wrapChunked(Uint8List stream,
    {required ContainerKind kind, int chunkSize = 0x10000, Uint8List Function(Uint8List)? encrypt}) {
  final magic = switch (kind) {
    ContainerKind.zctt => 'ZCTT',
    ContainerKind.ectt => 'ECTT',
    ContainerKind.nctt => throw ArgumentError('use wrapNctt'),
  };
  final chunks = <Uint8List>[];
  for (var o = 0; o < stream.length; o += chunkSize) {
    final end = o + chunkSize < stream.length ? o + chunkSize : stream.length;
    var c = Uint8List.fromList(ZLibEncoder(raw: true).convert(stream.sublist(o, end)));
    if (encrypt != null) c = encrypt(c);
    chunks.add(c);
  }
  final b = BytesBuilder()..add(magic.codeUnits)..add(_u32(chunkSize))..add(_u32(chunks.length));
  var off = 12 + 8 * (chunks.length + 1);
  for (final c in chunks) {
    b.add(_u64(off));
    off += c.length;
  }
  b.add(_u64(off));
  for (final c in chunks) {
    b.add(c);
  }
  return b.toBytes();
}

/// TTA4 stream (table sorted by unsigned name hash, names packed in 0x10000 blocks).
Uint8List buildTta4(Map<String, Uint8List> files, {Map<String, int>? crcOverride}) {
  int crcOf(String n) => crcOverride?[n] ?? crc64OfName(n);
  final names = files.keys.toList()..sort((a, b) => ucmp(crcOf(a), crcOf(b)));
  final nameTable = BytesBuilder();
  final nameRef = <String, (int, int)>{};
  for (final n in names) {
    final bytes = [...n.codeUnits, 0];
    final pos = nameTable.length;
    if ((pos + bytes.length - 1) ~/ 0x10000 != pos ~/ 0x10000) {
      nameTable.add(Uint8List(0x10000 - pos % 0x10000));
    }
    final p = nameTable.length;
    nameRef[n] = (p ~/ 0x10000, p % 0x10000);
    nameTable.add(bytes);
  }
  if (nameTable.length % 0x10000 != 0) nameTable.add(Uint8List(0x10000 - nameTable.length % 0x10000));
  final table = nameTable.toBytes();
  final b = BytesBuilder()..add('4ATT'.codeUnits)..add(_u32(table.length))..add(_u32(names.length));
  var off = 0;
  for (final n in names) {
    final (blk, noff) = nameRef[n]!;
    b
      ..add(_u64(crcOf(n)))
      ..add(_u64(off))
      ..add(_u32(files[n]!.length))
      ..add(_u32(0))
      ..add(_u16(blk))
      ..add(_u16(noff));
    off += files[n]!.length;
  }
  b.add(table);
  for (final n in names) {
    b.add(files[n]!);
  }
  return b.toBytes();
}
```
(`buildTta4` is used from Task 4 on; adding it now keeps the writer in one place.)

`lib/testing.dart`:
```dart
/// Builders for synthetic Telltale data, for tests in this and dependent packages.
library;

export 'src/testing/archive_writer.dart';
```
`test/support/gamedata.dart`:
```dart
import 'dart:io';

/// Path to an original install (`s1`/`s2`) for gamedata tests, or null if absent.
String? gameDir(String season) {
  final path = Platform.environment['MCSM_${season.toUpperCase()}'] ?? '../../$season';
  return Directory('$path/Archives').existsSync() ? path : null;
}

List<File> archivesOf(String dir) => Directory('$dir/Archives')
    .listSync()
    .whereType<File>()
    .where((f) => f.path.endsWith('.ttarch2'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));
```

- [ ] **Step 2: Failing tests** `test/container/container_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List pattern(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + (i >> 9)) & 0xFF));
Uint8List xor(Uint8List c) => Uint8List.fromList(c.map((b) => b ^ 0x5A).toList());

void main() {
  test('NCTT exposes the inline stream', () {
    final s = pattern(1000);
    final c = openContainer(MemoryByteSource(wrapNctt(s)));
    expect(c.kind, ContainerKind.nctt);
    expect(c.length, 1000);
    expect(c.read(990, 10), s.sublist(990));
  });

  test('NCTT length mismatch is a format error', () {
    final bytes = wrapNctt(pattern(10));
    expect(() => openContainer(MemoryByteSource(Uint8List.sublistView(bytes, 0, 20))),
        throwsA(isA<TelltaleFormatError>()));
  });

  test('ZCTT read spanning three chunks', () {
    final s = pattern(5000);
    final c = openContainer(MemoryByteSource(wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024)));
    expect(c.kind, ContainerKind.zctt);
    expect(c.chunkCount, 5);
    expect(c.read(1000, 2100), s.sublist(1000, 3100));
  });

  test('last chunk short: exact length, RangeError past it', () {
    final s = pattern(2500);
    final c = openContainer(MemoryByteSource(wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024)));
    expect(c.length, 2500);
    expect(c.read(2490, 10), s.sublist(2490));
    expect(() => c.read(2495, 10), throwsRangeError);
  });

  test('ECTT decrypts each chunk before inflating', () {
    final s = pattern(3000);
    final c = openContainer(
        MemoryByteSource(wrapChunked(s, kind: ContainerKind.ectt, chunkSize: 1024, encrypt: xor)),
        decrypt: xor);
    expect(c.read(0, 3000), s);
  });

  test('ECTT without a decryptor is a format error', () {
    final bytes = wrapChunked(pattern(10), kind: ContainerKind.ectt, encrypt: xor);
    expect(() => openContainer(MemoryByteSource(bytes)), throwsA(isA<TelltaleFormatError>()));
  });

  test('wrong decryptor surfaces as TelltaleFormatError naming the source', () {
    final bytes = wrapChunked(pattern(3000), kind: ContainerKind.ectt, chunkSize: 1024, encrypt: xor);
    expect(
        () => openContainer(MemoryByteSource(bytes, name: 'e.ttarch2'), decrypt: (c) => c).read(0, 10),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'e.ttarch2')));
  });

  test('unknown magic is a format error naming the source', () {
    expect(() => openContainer(MemoryByteSource(Uint8List(16), name: 'bad.ttarch2')),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'bad.ttarch2')));
  });

  test('a full (non-last) chunk that inflates short is a format error', () {
    final good = wrapChunked(pattern(3000), kind: ContainerKind.zctt, chunkSize: 1024);
    final bad = Uint8List.fromList(good)..buffer.asByteData().setUint32(4, 2048, Endian.little);
    final c = openContainer(MemoryByteSource(bad));
    expect(() => c.read(0, 1), throwsA(isA<TelltaleFormatError>()));
  });

  test('verifyAllChunks passes on a good archive', () {
    openContainer(MemoryByteSource(wrapChunked(pattern(4000), kind: ContainerKind.zctt, chunkSize: 1024)))
        .verifyAllChunks();
  });
}
```
`test/container/container_gamedata_test.dart` (NCTT/ZCTT only; ECTT is covered in Task 6):
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every NCTT/ZCTT archive opens and its stream starts with 4ATT', () {
      for (final f in archivesOf(dir!)) {
        final file = FileByteSource.open(f.path);
        if (containerKindOf(file) == ContainerKind.ectt) {
          file.close();
          continue;
        }
        final c = openContainer(file);
        expect(String.fromCharCodes(c.read(0, 4)), '4ATT', reason: f.path);
        c.close();
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```
Add `dart_test.yaml` in `packages/telltale/`:
```yaml
tags:
  gamedata:
    timeout: 30m
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement**

`lib/src/io/inflate.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

/// Raw (headerless) deflate, as used by ttarch2 chunks.
Uint8List rawInflate(Uint8List compressed) =>
    Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed));
```
`lib/src/container/container.dart`:
```dart
import 'dart:collection';
import 'dart:typed_data';

import '../errors.dart';
import '../io/byte_source.dart';
import '../io/inflate.dart';

typedef ChunkDecryptor = Uint8List Function(Uint8List chunk);
typedef Inflater = Uint8List Function(Uint8List compressed);

/// ttarch2 container kinds. Layouts: docs/formats/ttarch2.md.
enum ContainerKind { nctt, zctt, ectt }

ContainerKind containerKindOf(ByteSource file) {
  final magic = file.length >= 4 ? String.fromCharCodes(file.read(0, 4)) : '';
  return switch (magic) {
    'NCTT' => ContainerKind.nctt,
    'ZCTT' => ContainerKind.zctt,
    'ECTT' => ContainerKind.ectt,
    _ => throw TelltaleFormatError('unknown ttarch2 container magic "$magic"', source: file.name, offset: 0),
  };
}

/// Opens the logical (decoded) stream of a ttarch2 file. The stream owns [file].
ContainerStream openContainer(ByteSource file,
    {ChunkDecryptor? decrypt, Inflater inflate = rawInflate, int cacheChunks = 64}) {
  final kind = containerKindOf(file);
  if (kind == ContainerKind.nctt) {
    if (file.length < 12) throw TelltaleFormatError('NCTT header truncated', source: file.name, offset: 4);
    final len = ByteReader(file.read(4, 8), source: file.name, baseOffset: 4).u64();
    if (len + 12 != file.length) {
      throw TelltaleFormatError('NCTT length $len does not match file size ${file.length}',
          source: file.name, offset: 4);
    }
    return ContainerStream._nctt(file, len);
  }
  if (kind == ContainerKind.ectt && decrypt == null) {
    throw TelltaleFormatError('ECTT archive needs a decryptor (game key)', source: file.name);
  }
  if (file.length < 12) throw TelltaleFormatError('chunk header truncated', source: file.name, offset: 4);
  final h = ByteReader(file.read(4, 8), source: file.name, baseOffset: 4);
  final chunkSize = h.u32();
  final n = h.u32();
  final tableLen = 8 * (n + 1);
  if (chunkSize == 0 || n == 0 || 12 + tableLen > file.length) {
    throw TelltaleFormatError('bad chunk header (size $chunkSize, count $n)', source: file.name, offset: 4);
  }
  final t = ByteReader(file.read(12, tableLen), source: file.name, baseOffset: 12);
  final offsets = List<int>.generate(n + 1, (_) => t.u64(), growable: false);
  if (offsets.first != 12 + tableLen || offsets.last != file.length) {
    throw TelltaleFormatError('chunk table does not span the file', source: file.name, offset: 12);
  }
  for (var i = 0; i < n; i++) {
    if (offsets[i + 1] <= offsets[i]) {
      throw TelltaleFormatError('chunk offsets not increasing at $i', source: file.name, offset: 12 + 8 * i);
    }
  }
  final s = ContainerStream._chunked(file, kind, chunkSize, offsets, decrypt, inflate, cacheChunks);
  s._length = (n - 1) * chunkSize + s._chunk(n - 1).length;
  return s;
}

class ContainerStream implements ByteSource {
  ContainerStream._nctt(this._file, int length)
      : kind = ContainerKind.nctt,
        _chunkSize = 0,
        _offsets = const [],
        _decrypt = null,
        _inflate = rawInflate,
        _cacheSize = 0,
        _length = length;

  ContainerStream._chunked(
      this._file, this.kind, this._chunkSize, this._offsets, this._decrypt, this._inflate, this._cacheSize);

  final ByteSource _file;
  final ContainerKind kind;
  final int _chunkSize;
  final List<int> _offsets;
  final ChunkDecryptor? _decrypt;
  final Inflater _inflate;
  final int _cacheSize;
  final _cache = LinkedHashMap<int, Uint8List>();
  int _length = 0;

  @override
  String get name => _file.name;
  @override
  int get length => _length;
  int get chunkCount => kind == ContainerKind.nctt ? 0 : _offsets.length - 1;

  Uint8List _chunk(int i) {
    final hit = _cache.remove(i);
    if (hit != null) return _cache[i] = hit;
    var raw = _file.read(_offsets[i], _offsets[i + 1] - _offsets[i]);
    if (_decrypt != null) raw = _decrypt(raw);
    final Uint8List out;
    if (raw.length == _chunkSize) {
      out = raw; // stored uncompressed (ttarchext behaviour; unseen in MCSM)
    } else {
      try {
        out = _inflate(raw);
      } on FormatException catch (e) {
        throw TelltaleFormatError('chunk $i failed to inflate (${e.message}); wrong key or corrupt data',
            source: name, offset: _offsets[i]);
      }
    }
    final isLast = i == _offsets.length - 2;
    if (isLast ? (out.isEmpty || out.length > _chunkSize) : out.length != _chunkSize) {
      throw TelltaleFormatError('chunk $i inflated to ${out.length} bytes (chunk size $_chunkSize)',
          source: name, offset: _offsets[i]);
    }
    _cache[i] = out;
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return out;
  }

  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    if (kind == ContainerKind.nctt) return _file.read(12 + offset, length);
    final out = Uint8List(length);
    var done = 0;
    while (done < length) {
      final pos = offset + done;
      final chunk = _chunk(pos ~/ _chunkSize);
      final within = pos % _chunkSize;
      final avail = chunk.length - within;
      final take = avail < length - done ? avail : length - done;
      out.setRange(done, done + take, chunk, within);
      done += take;
    }
    return out;
  }

  /// Decodes every chunk once; throws [TelltaleFormatError] on the first bad one.
  void verifyAllChunks() {
    for (var i = 0; i < chunkCount; i++) {
      _cache.remove(i);
      _chunk(i);
    }
  }

  @override
  void close() {
    _cache.clear();
    _file.close();
  }
}
```
Export `src/io/inflate.dart` and `src/container/container.dart`.

- [ ] **Step 5: Run the unit tests, expect PASS:** `dart test test/container/container_test.dart`
- [ ] **Step 6: Run the gamedata test, expect PASS:** `dart test test/container/container_gamedata_test.dart`
- [ ] **Step 7: Gates and commit:** `git commit -m "Add ttarch2 container stream (NCTT/ZCTT/ECTT) with chunk cache"`

---

### Task 4: TTA4 archive table

**Files:**
- Create: `lib/src/archive/tta4.dart`
- Test: `test/archive/tta4_test.dart`, `test/archive/tta4_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `ByteSource`, `SliceSource`, `ByteReader`, `crc64OfName`, `ucmp`, `buildTta4`.
- Produces:
  - `Tta4Entry { String name; int nameCrc; int offset; int size; int preloadSize }` (`preloadSize` is the u32 "X" field)
  - `Tta4Archive`:
    - `static Tta4Archive parse(ByteSource stream)`
    - `String name`, `List<Tta4Entry> entries`, `int dataBase`
    - `Tta4Entry? lookup(String)`, `ByteSource open(Tta4Entry)`
    - `List<String> checkIntegrity()`, `void close()` (closes the stream)

- [ ] **Step 1: Failing tests** `test/archive/tta4_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List bytes(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  final files = {
    'env_forest.scene': bytes('scene-bytes'),
    'Jesse.d3dmesh': bytes('mesh'),
    'a.lua': bytes(''),
    for (var i = 0; i < 50; i++) '36708$i.wav': bytes('voice $i'),
  };
  late Tta4Archive a;
  setUp(() => a = Tta4Archive.parse(MemoryByteSource(buildTta4(files), name: 't.ttarch2')));

  test('lists every entry, sorted by unsigned crc', () {
    expect(a.entries.map((e) => e.name).toSet(), files.keys.toSet());
    for (var i = 1; i < a.entries.length; i++) {
      expect(ucmp(a.entries[i - 1].nameCrc, a.entries[i].nameCrc), lessThan(0));
    }
  });

  test('open returns exact file bytes (including empty files)', () {
    for (final e in a.entries) {
      expect(a.open(e).read(0, e.size), files[e.name], reason: e.name);
    }
  });

  test('lookup is case-insensitive', () {
    expect(a.lookup('JESSE.D3DMESH')?.name, 'Jesse.d3dmesh');
    expect(a.lookup('missing.prop'), isNull);
  });

  test('integrity passes on a good archive', () => expect(a.checkIntegrity(), isEmpty));

  test('integrity reports bad hash', () {
    final bad = Tta4Archive.parse(
        MemoryByteSource(buildTta4({'x.lua': bytes('1')}, crcOverride: {'x.lua': 12345})));
    expect(bad.checkIntegrity(), [contains('x.lua')]);
  });

  test('wrong magic is a format error', () {
    expect(() => Tta4Archive.parse(MemoryByteSource(Uint8List(12))), throwsA(isA<TelltaleFormatError>()));
  });

  test('truncated table throws TelltaleFormatError', () {
    final full = buildTta4(files);
    expect(() => Tta4Archive.parse(MemoryByteSource(Uint8List.sublistView(full, 0, 40), name: 'cut')),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'cut')));
  });

  test('entry past end of stream is a format error at parse time', () {
    final full = buildTta4({'x.lua': bytes('12345678')});
    expect(() => Tta4Archive.parse(MemoryByteSource(Uint8List.sublistView(full, 0, full.length - 2))),
        throwsA(isA<TelltaleFormatError>()));
  });
}
```
`test/archive/tta4_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every NCTT/ZCTT table parses and passes integrity', () {
      for (final f in archivesOf(dir!)) {
        final file = FileByteSource.open(f.path);
        if (containerKindOf(file) == ContainerKind.ectt) {
          file.close();
          continue;
        }
        final a = Tta4Archive.parse(openContainer(file));
        expect(a.entries, isNotEmpty, reason: f.path);
        expect(a.checkIntegrity(), isEmpty, reason: f.path);
        a.close();
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `lib/src/archive/tta4.dart`

```dart
import 'dart:convert';

import '../errors.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';

class Tta4Entry {
  const Tta4Entry(
      {required this.name, required this.nameCrc, required this.offset, required this.size, this.preloadSize = 0});
  final String name;
  final int nameCrc;

  /// Relative to [Tta4Archive.dataBase].
  final int offset;
  final int size;

  /// The u32 after `size`. S1: 0, or the meta file size minus its async section; S2: always 0.
  final int preloadSize;
}

/// TTA4 table of a decoded ttarch2 stream (docs/formats/ttarch2.md).
class Tta4Archive {
  Tta4Archive._(this._stream, this.entries, this.dataBase);

  static Tta4Archive parse(ByteSource stream) {
    final src = stream.name;
    if (stream.length < 12) throw TelltaleFormatError('stream too short for TTA4', source: src, offset: 0);
    final h = ByteReader(stream.read(0, 12), source: src);
    final magic = String.fromCharCodes(h.bytes(4));
    if (magic != '4ATT') {
      throw TelltaleFormatError('expected TTA4 table (4ATT), found "$magic"', source: src, offset: 0);
    }
    final nameTableSize = h.u32();
    final count = h.u32();
    final tableEnd = 12 + 28 * count + nameTableSize;
    if (tableEnd > stream.length) {
      throw TelltaleFormatError('TTA4 table ($count entries) runs past end of stream', source: src, offset: 12);
    }
    final r = ByteReader(stream.read(12, 28 * count), source: src, baseOffset: 12);
    final names = stream.read(12 + 28 * count, nameTableSize);
    final entries = <Tta4Entry>[];
    for (var i = 0; i < count; i++) {
      final crc = r.u64();
      final offset = r.u64();
      final size = r.u32();
      final preload = r.u32();
      final p = r.u16() * 0x10000 + r.u16();
      var end = p;
      while (end < names.length && names[end] != 0) {
        end++;
      }
      if (end >= names.length) {
        throw TelltaleFormatError('entry $i name offset $p outside name table', source: src, offset: 12 + 28 * i);
      }
      if (tableEnd + offset + size > stream.length) {
        throw TelltaleFormatError('entry $i data runs past end of stream', source: src, offset: 12 + 28 * i);
      }
      entries.add(Tta4Entry(
          name: latin1.decode(names.sublist(p, end)),
          nameCrc: crc,
          offset: offset,
          size: size,
          preloadSize: preload));
    }
    return Tta4Archive._(stream, List.unmodifiable(entries), tableEnd);
  }

  final ByteSource _stream;
  final List<Tta4Entry> entries;
  final int dataBase;

  String get name => _stream.name;

  Tta4Entry? lookup(String fileName) {
    final h = crc64OfName(fileName);
    var lo = 0, hi = entries.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = ucmp(entries[mid].nameCrc, h);
      if (c == 0) return entries[mid];
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  ByteSource open(Tta4Entry e) => SliceSource(_stream, dataBase + e.offset, e.size, name: '$name:${e.name}');

  /// Hash, ordering, uniqueness and overlap checks. Empty = healthy.
  List<String> checkIntegrity() {
    final problems = <String>[];
    final seen = <String>{};
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (crc64OfName(e.name) != e.nameCrc) problems.add('hash mismatch: ${e.name}');
      if (!seen.add(e.name.toLowerCase())) problems.add('duplicate name: ${e.name}');
      if (i > 0 && ucmp(entries[i - 1].nameCrc, e.nameCrc) >= 0) problems.add('table not sorted at ${e.name}');
    }
    final bySpan = [...entries.where((e) => e.size > 0)]..sort((a, b) => a.offset.compareTo(b.offset));
    for (var i = 1; i < bySpan.length; i++) {
      final prev = bySpan[i - 1];
      if (prev.offset + prev.size > bySpan[i].offset) problems.add('overlap: ${prev.name} / ${bySpan[i].name}');
    }
    return problems;
  }

  void close() => _stream.close();
}
```
Export it. Add `export 'src/testing/archive_writer.dart';` to `testing.dart` if it isn't already there.

- [ ] **Step 4: Run the unit and gamedata tests, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add TTA4 archive table parsing, lookup and integrity checks"`

---

### Task 5: Blowfish (standard and Telltale variant)

**Files:**
- Create: `tool/gen_blowfish_tables.dart`, `lib/src/crypto/blowfish_tables.dart` (generated), `lib/src/crypto/blowfish.dart`
- Test: `test/crypto/blowfish_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Produces:
  - `Blowfish(List<int> key, {bool telltale = false})`
  - `(int, int) encryptWords(int l, int r)`, `(int, int) decryptWords(int l, int r)`
  - `Uint8List encrypt(Uint8List)`, `Uint8List decrypt(Uint8List)`: ECB over little-endian words; the tail stays plain; the input is not modified
  - `const List<int> blowfishInitP` (18 values) and `blowfishInitS` (1024 values)

- [ ] **Step 1: Write the generator** `tool/gen_blowfish_tables.dart`

```dart
// Generates lib/src/crypto/blowfish_tables.dart: Blowfish's initial P-array and
// S-boxes, which are the fractional hex digits of pi (Machin's formula, BigInt).
// Run from packages/telltale: dart run tool/gen_blowfish_tables.dart && dart format lib
import 'dart:io';

BigInt _arctanInv(int x, BigInt unity) {
  final bx = BigInt.from(x), x2 = bx * bx;
  var term = unity ~/ bx, total = term, add = false;
  for (var n = 1; term != BigInt.zero; n++) {
    term = term ~/ x2;
    final t = term ~/ BigInt.from(2 * n + 1);
    total = add ? total + t : total - t;
    add = !add;
  }
  return total;
}

void main() {
  const count = 18 + 1024;
  const bits = count * 32 + 64;
  final unity = BigInt.one << bits;
  final pi = (_arctanInv(5, unity) * BigInt.from(4) - _arctanInv(239, unity)) * BigInt.from(4);
  final frac = pi - (BigInt.from(3) << bits);
  final mask = BigInt.from(0xFFFFFFFF);
  final w = [for (var i = 0; i < count; i++) ((frac >> (bits - 32 * (i + 1))) & mask).toInt()];
  if (w[0] != 0x243F6A88 || w[17] != 0x8979FB1B || w[18] != 0xD1310BA6 || w.last != 0x3AC372E6) {
    throw StateError('pi digits wrong');
  }
  String list(Iterable<int> xs) => xs.map((x) => '0x${x.toRadixString(16).padLeft(8, '0')}').join(', ');
  File('lib/src/crypto/blowfish_tables.dart').writeAsStringSync('''
// GENERATED by tool/gen_blowfish_tables.dart. Do not edit.
// Blowfish initial P-array and S-boxes: fractional hex digits of pi.

const List<int> blowfishInitP = [${list(w.take(18))}];

const List<int> blowfishInitS = [${list(w.skip(18))}];
''');
}
```
Run: `cd packages/telltale && dart run tool/gen_blowfish_tables.dart && dart format lib`

- [ ] **Step 2: Failing tests** `test/crypto/blowfish_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/src/crypto/blowfish_tables.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('generated pi tables', () {
    expect(blowfishInitP.length, 18);
    expect(blowfishInitS.length, 1024);
    expect(blowfishInitP.first, 0x243F6A88);
    expect(blowfishInitP.last, 0x8979FB1B);
    expect(blowfishInitS.first, 0xD1310BA6);
    expect(blowfishInitS.last, 0x3AC372E6);
    expect(blowfishInitS[118], 0x5E5C9EC2); // the word Telltale byte-swaps
  });

  group('standard Blowfish known answers (Eric Young vectors)', () {
    final vectors = [
      ([0, 0, 0, 0, 0, 0, 0, 0], (0x00000000, 0x00000000), (0x4EF99745, 0x6198DD78)),
      ([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], (0xFFFFFFFF, 0xFFFFFFFF), (0x51866FD5, 0xB85ECB8A)),
      ([0x30, 0, 0, 0, 0, 0, 0, 0], (0x10000000, 0x00000001), (0x7D856F9A, 0x613063F2)),
    ];
    for (final (key, plain, cipher) in vectors) {
      test('key ${key.first.toRadixString(16)}..', () {
        final bf = Blowfish(key);
        expect(bf.encryptWords(plain.$1, plain.$2), cipher);
        expect(bf.decryptWords(cipher.$1, cipher.$2), plain);
      });
    }
  });

  group('Telltale variant', () {
    final key = List<int>.generate(55, (i) => (i * 37 + 11) & 0xFF);

    test('round-trips buffers; tail len%8 stays plaintext', () {
      final bf = Blowfish(key, telltale: true);
      final plain = Uint8List.fromList(List.generate(37, (i) => i * 3));
      final enc = bf.encrypt(plain);
      expect(enc.sublist(32), plain.sublist(32));
      expect(enc.sublist(0, 32), isNot(plain.sublist(0, 32)));
      expect(bf.decrypt(enc), plain);
      expect(plain[0], 0, reason: 'input not modified');
    });

    test('differs from standard Blowfish for the same key', () {
      expect(Blowfish(key, telltale: true).encryptWords(1, 2), isNot(Blowfish(key).encryptWords(1, 2)));
    });

    test('buffer API uses little-endian words', () {
      final bf = Blowfish(key, telltale: true);
      final block = Uint8List.fromList([1, 0, 0, 0, 2, 0, 0, 0]);
      final (l, r) = bf.encryptWords(1, 2);
      final bd = ByteData.sublistView(bf.encrypt(block));
      expect((bd.getUint32(0, Endian.little), bd.getUint32(4, Endian.little)), (l, r));
    });
  });
}
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement** `lib/src/crypto/blowfish.dart`

```dart
import 'dart:typed_data';

import 'blowfish_tables.dart';

/// Blowfish in ECB mode over little-endian 32-bit words, as Telltale uses it.
///
/// [telltale] selects the modified variant used by MCSM S1 and S2 (ttarchext "version 7"):
/// S0[118] is byte-swapped before keying, and encryption rounds 1-4 use P3, P4, P1, P2.
/// Key expansion always uses the standard round order. See docs/formats/ttarch2.md.
class Blowfish {
  Blowfish(List<int> key, {this.telltale = false}) : _order = telltale ? _telltaleOrder : _standardOrder {
    if (key.isEmpty || key.length > 72) throw ArgumentError('Blowfish key length ${key.length}');
    _p.setAll(0, blowfishInitP);
    _s.setAll(0, blowfishInitS);
    if (telltale) _s[118] = 0xC29E5C5E;
    var k = 0;
    for (var i = 0; i < 18; i++) {
      var d = 0;
      for (var j = 0; j < 4; j++) {
        d = (d << 8) | key[k];
        k = (k + 1) % key.length;
      }
      _p[i] ^= d;
    }
    var l = 0, r = 0;
    for (var i = 0; i < 18; i += 2) {
      (l, r) = _encrypt(l, r, _standardOrder);
      _p[i] = l;
      _p[i + 1] = r;
    }
    for (var i = 0; i < 1024; i += 2) {
      (l, r) = _encrypt(l, r, _standardOrder);
      _s[i] = l;
      _s[i + 1] = r;
    }
    _decOrder = [17, 16, for (var i = 15; i >= 2; i--) _order[i]];
  }

  static const _standardOrder = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
  static const _telltaleOrder = [0, 3, 4, 1, 2, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];

  final bool telltale;
  final List<int> _order;
  late final List<int> _decOrder;
  final _p = Uint32List(18);
  final _s = Uint32List(1024);

  int _f(int x) =>
      (((_s[x >>> 24] + _s[256 + ((x >>> 16) & 0xFF)]) ^ _s[512 + ((x >>> 8) & 0xFF)]) + _s[768 + (x & 0xFF)]) &
      0xFFFFFFFF;

  (int, int) _encrypt(int l, int r, List<int> order) {
    for (var i = 0; i < 16; i += 2) {
      l ^= _p[order[i]];
      r ^= _f(l);
      r ^= _p[order[i + 1]];
      l ^= _f(r);
    }
    return (r ^ _p[17], l ^ _p[16]);
  }

  (int, int) encryptWords(int l, int r) => _encrypt(l, r, _order);

  (int, int) decryptWords(int l, int r) {
    final d = _decOrder;
    for (var i = 0; i < 16; i += 2) {
      l ^= _p[d[i]];
      r ^= _f(l);
      r ^= _p[d[i + 1]];
      l ^= _f(r);
    }
    return (r ^ _p[_order[0]], l ^ _p[_order[1]]);
  }

  Uint8List encrypt(Uint8List data) => _ecb(data, encryptWords);
  Uint8List decrypt(Uint8List data) => _ecb(data, decryptWords);

  Uint8List _ecb(Uint8List data, (int, int) Function(int, int) op) {
    final out = Uint8List.fromList(data);
    final bd = ByteData.sublistView(out);
    for (var o = 0; o + 8 <= out.length; o += 8) {
      final (a, b) = op(bd.getUint32(o, Endian.little), bd.getUint32(o + 4, Endian.little));
      bd.setUint32(o, a, Endian.little);
      bd.setUint32(o + 4, b, Endian.little);
    }
    return out;
  }
}
```
Export `src/crypto/blowfish.dart` (not the tables).

- [ ] **Step 5: Run, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add Blowfish with Telltale modified variant and generated pi tables"`

---

### Task 6: Game profiles, install discovery, and ECTT on real data

**Files:**
- Create: `lib/src/game/profile.dart`, `lib/src/io/game_install.dart`
- Test: `test/game/profile_test.dart`, `test/game/install_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `Blowfish`, `FileByteSource`, `openContainer`, `Tta4Archive`.
- Produces:
  - `enum GameId { mcsm1, mcsm2 }`
  - `GameProfile`: `id`, `season` ('s1'/'s2'), `title`, `exeName`, `Uint8List get key`, `Blowfish newCipher()`; `static const s1, s2`; `static const all`
  - `GameInstall`:
    - `GameInstall.open(String dir)` (throws `ArgumentError` if neither exe is present)
    - `dir`, `profile`, `cipher`, `archivesDir`
    - `List<String> archivePaths()`, `List<String> luaPaths()`, `List<String> resdescPaths()` (all sorted full paths)
    - `Uint8List readExecutable()`, `Tta4Archive openArchive(String path)`
  - `String baseName(String path)` (exported from `game_install.dart`)

- [ ] **Step 1: Failing tests**

`test/game/profile_test.dart`:
```dart
import 'dart:io';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('keys are 55 bytes and differ only at 9, 21, 33, 45', () {
    final a = GameProfile.s1.key, b = GameProfile.s2.key;
    expect(a.length, 55);
    expect(b.length, 55);
    final diff = [for (var i = 0; i < 55; i++) if (a[i] != b[i]) i];
    expect(diff, [9, 21, 33, 45]);
  });

  group('GameInstall.open', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('inst'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('detects S2 by executable and lists archives/lua sorted', () {
      File('${dir.path}/Minecraft2.exe').writeAsBytesSync([0]);
      Directory('${dir.path}/Archives').createSync();
      for (final n in ['b.ttarch2', 'a.ttarch2', '_resdesc_50_X.lua', '_rescdesc_50_version_1.lua', 'n.txt']) {
        File('${dir.path}/Archives/$n').writeAsBytesSync([0]);
      }
      final inst = GameInstall.open(dir.path);
      expect(inst.profile, same(GameProfile.s2));
      expect(inst.archivePaths().map(baseName), ['a.ttarch2', 'b.ttarch2']);
      expect(inst.resdescPaths().map(baseName), ['_resdesc_50_X.lua']);
      expect(inst.luaPaths(), hasLength(2));
    });

    test('rejects a directory without a known executable', () {
      expect(() => GameInstall.open(dir.path), throwsArgumentError);
    });
  });
}
```
`test/game/install_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    group(season, () {
      test('profile detected', () {
        expect(GameInstall.open(dir!).profile.season, season);
      });

      test('every archive (incl. ECTT) opens, TTA4 parses, integrity holds', () {
        final inst = GameInstall.open(dir!);
        for (final p in inst.archivePaths()) {
          final a = inst.openArchive(p);
          expect(a.checkIntegrity(), isEmpty, reason: p);
          a.close();
        }
      });

      test('wrong season key is a TelltaleFormatError', () {
        final inst = GameInstall.open(dir!);
        final other = (season == 's1' ? GameProfile.s2 : GameProfile.s1).newCipher();
        final ectt = inst.archivePaths().firstWhere((p) {
          final f = FileByteSource.open(p);
          final k = containerKindOf(f);
          f.close();
          return k == ContainerKind.ectt;
        });
        expect(() => Tta4Archive.parse(openContainer(FileByteSource.open(ectt), decrypt: other.decrypt)),
            throwsA(isA<TelltaleFormatError>()));
      });
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`lib/src/game/profile.dart`:
```dart
import 'dart:typed_data';

import '../crypto/blowfish.dart';

enum GameId { mcsm1, mcsm2 }

/// Static facts per season. Keys: docs/formats/ttarch2.md (ttarchext indices 58/63).
class GameProfile {
  const GameProfile._(
      {required this.id, required this.season, required this.title, required this.exeName, required String keyHex})
      : _keyHex = keyHex;

  final GameId id;
  final String season;
  final String title;
  final String exeName;
  final String _keyHex;

  static const s1 = GameProfile._(
      id: GameId.mcsm1,
      season: 's1',
      title: 'Minecraft: Story Mode',
      exeName: 'GameApp.exe',
      keyHex: '8CD29B9987DE94A9E69DA5947FCEC1BCCC9C8EDDB1A6669FB28ADDBA9CDEC29AD376627FAECCA7D1D8E6D9D2AB63829F92CC9498D3E4A0');
  static const s2 = GameProfile._(
      id: GameId.mcsm2,
      season: 's2',
      title: 'Minecraft: Story Mode - Season Two',
      exeName: 'Minecraft2.exe',
      keyHex: '8CD29B9987DE94A9E69EA5947FCEC1BCCC9C8EDDB1A7669FB28ADDBA9CDEC29AD377627FAECCA7D1D8E6D9D2AB64829F92CC9498D3E4A0');
  static const all = [s1, s2];

  Uint8List get key => Uint8List.fromList(
      [for (var i = 0; i < _keyHex.length; i += 2) int.parse(_keyHex.substring(i, i + 2), radix: 16)]);

  Blowfish newCipher() => Blowfish(key, telltale: true);
}
```
`lib/src/io/game_install.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import '../archive/tta4.dart';
import '../container/container.dart';
import '../crypto/blowfish.dart';
import '../game/profile.dart';
import 'file_byte_source.dart';

String baseName(String path) => path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);

/// An original game install directory (contains the exe and `Archives/`).
class GameInstall {
  GameInstall._(this.dir, this.profile, this._exePath) : cipher = profile.newCipher();

  factory GameInstall.open(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) throw ArgumentError.value(dir, 'dir', 'does not exist');
    final files = {for (final e in d.listSync().whereType<File>()) baseName(e.path).toLowerCase(): e.path};
    for (final p in GameProfile.all) {
      final exe = files[p.exeName.toLowerCase()];
      if (exe != null) return GameInstall._(dir, p, exe);
    }
    throw ArgumentError.value(dir, 'dir', 'not a Minecraft: Story Mode S1/S2 install (no GameApp.exe / Minecraft2.exe)');
  }

  final String dir;
  final GameProfile profile;
  final Blowfish cipher;
  final String _exePath;

  String get archivesDir => '$dir${Platform.pathSeparator}Archives';

  List<String> _list(bool Function(String lowerName) keep) {
    final d = Directory(archivesDir);
    if (!d.existsSync()) return const [];
    return d.listSync().whereType<File>().map((f) => f.path).where((p) => keep(baseName(p).toLowerCase())).toList()
      ..sort();
  }

  List<String> archivePaths() => _list((n) => n.endsWith('.ttarch2'));
  List<String> luaPaths() => _list((n) => n.endsWith('.lua'));
  List<String> resdescPaths() => _list((n) => n.endsWith('.lua') && n.startsWith('_resdesc_'));

  Uint8List readExecutable() => File(_exePath).readAsBytesSync();

  Tta4Archive openArchive(String path) =>
      Tta4Archive.parse(openContainer(FileByteSource.open(path), decrypt: cipher.decrypt));
}
```
Export both.

- [ ] **Step 4: Run the unit tests (PASS), then the gamedata test:** `dart test test/game/install_gamedata_test.dart`. Expect PASS on all 175 + 221 archives.
- [ ] **Step 5: Gates and commit:** `git commit -m "Add game profiles and install discovery; ECTT archives open on real data"`

---

### Task 7: Encrypted Lua decoding

**Files:**
- Create: `lib/src/lua/lua_file.dart`
- Test: `test/lua/lua_file_test.dart`, `test/lua/lua_file_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `Blowfish`, `TelltaleFormatError`, `GameInstall` (gamedata test).
- Produces:
  - `enum LuaEncryption { none, len, leo }`, `enum LuaForm { source, bytecode }`
  - `class DecodedLua { Uint8List bytes; LuaForm form; LuaEncryption encryption; }`
  - `DecodedLua decodeLua(Uint8List file, Blowfish cipher, {String source = '?'})`
  - `const lua52Header = [0x1B,0x4C,0x75,0x61,0x52,0x00,0x01,0x04,0x04,0x04,0x04,0x00,0x19,0x93,0x0D,0x0A,0x1A,0x0A]`

- [ ] **Step 1: Failing tests** `test/lua/lua_file_test.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final cipher = Blowfish(List.generate(55, (i) => i + 1), telltale: true);
  Uint8List cat(List<int> a, List<int> b) => Uint8List.fromList([...a, ...b]);
  final bytecode = Uint8List.fromList([...lua52Header, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
  final source = Uint8List.fromList(utf8.encode('local set = {}\r\nset.name = "Boot"\r\n'));

  test('LEn: decrypt body, restore \\x1bLua header, same size', () {
    final file = cat([0x1B, 0x4C, 0x45, 0x6E], cipher.encrypt(Uint8List.sublistView(bytecode, 4)));
    final d = decodeLua(file, cipher);
    expect(d.encryption, LuaEncryption.len);
    expect(d.form, LuaForm.bytecode);
    expect(d.bytes, bytecode);
  });

  test('LEo: decrypt body, drop magic', () {
    final file = cat([0x1B, 0x4C, 0x45, 0x6F], cipher.encrypt(source));
    final d = decodeLua(file, cipher);
    expect(d.encryption, LuaEncryption.leo);
    expect(d.form, LuaForm.source);
    expect(utf8.decode(d.bytes), utf8.decode(source));
  });

  test('plain source and plain bytecode pass through', () {
    expect(decodeLua(source, cipher).form, LuaForm.source);
    expect(decodeLua(bytecode, cipher).form, LuaForm.bytecode);
  });

  test('garbage LEo is a format error', () {
    // Encrypted zeros decrypt back to zeros: NUL bytes are neither bytecode nor text.
    final file = cat([0x1B, 0x4C, 0x45, 0x6F], cipher.encrypt(Uint8List(64)));
    expect(() => decodeLua(file, cipher, source: 'x.lua'),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'x.lua')));
  });

  test('LEn that does not decrypt to Lua 5.2 is a format error', () {
    final file = cat([0x1B, 0x4C, 0x45, 0x6E], Uint8List(32));
    expect(() => decodeLua(file, cipher), throwsA(isA<TelltaleFormatError>()));
  });
}
```
`test/lua/lua_file_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'dart:io';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    group(season, () {
      test('every loose Archives/*.lua decodes; resdescs are source except the gender patch', () {
        final inst = GameInstall.open(dir!);
        for (final p in inst.luaPaths()) {
          final d = decodeLua(File(p).readAsBytesSync(), inst.cipher, source: p);
          final expectBytecode = baseName(p).toLowerCase() == '_resdesc_50_project_loc_gender_patch.lua';
          expect(d.form, expectBytecode ? LuaForm.bytecode : LuaForm.source, reason: p);
        }
      });

      test('every script in the Engine_Lua archive is Lua 5.2 float bytecode', () {
        final inst = GameInstall.open(dir!);
        final path = inst.archivePaths().firstWhere((p) => p.endsWith('_Engine_Lua_data.ttarch2'));
        final a = inst.openArchive(path);
        final luas = a.entries.where((e) => e.name.toLowerCase().endsWith('.lua')).toList();
        expect(luas, isNotEmpty);
        for (final e in luas) {
          final d = decodeLua(a.open(e).read(0, e.size), inst.cipher, source: e.name);
          expect(d.encryption, LuaEncryption.len, reason: e.name);
          expect(d.bytes.sublist(0, lua52Header.length), lua52Header, reason: e.name);
        }
        a.close();
      });
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `lib/src/lua/lua_file.dart`

```dart
import 'dart:typed_data';

import '../crypto/blowfish.dart';
import '../errors.dart';

enum LuaEncryption { none, len, leo }

enum LuaForm { source, bytecode }

/// Header of every in-archive MCSM script after decryption: Lua 5.2, format 0, little-endian,
/// int/size_t/Instruction 4 bytes, lua_Number a 4-byte float (docs/formats/lua-and-resdesc.md).
const lua52Header = [0x1B, 0x4C, 0x75, 0x61, 0x52, 0x00, 0x01, 0x04, 0x04, 0x04, 0x04, 0x00, 0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A];

class DecodedLua {
  const DecodedLua(this.bytes, this.form, this.encryption);
  final Uint8List bytes;
  final LuaForm form;
  final LuaEncryption encryption;
}

bool _startsWith(Uint8List b, List<int> p) {
  if (b.length < p.length) return false;
  for (var i = 0; i < p.length; i++) {
    if (b[i] != p[i]) return false;
  }
  return true;
}

const _sigLua = [0x1B, 0x4C, 0x75, 0x61];
const _sigLEn = [0x1B, 0x4C, 0x45, 0x6E];
const _sigLEo = [0x1B, 0x4C, 0x45, 0x6F];

/// Decrypts Telltale Lua (`\x1bLEn` / `\x1bLEo`) or passes plain chunks/source through.
DecodedLua decodeLua(Uint8List file, Blowfish cipher, {String source = '?'}) {
  if (_startsWith(file, _sigLEn)) {
    final out = Uint8List(file.length)
      ..setAll(0, _sigLua)
      ..setAll(4, cipher.decrypt(Uint8List.sublistView(file, 4)));
    if (out.length < 5 || out[4] != 0x52) {
      throw TelltaleFormatError('LEn script did not decrypt to Lua 5.2 bytecode (wrong key?)', source: source, offset: 0);
    }
    return DecodedLua(out, LuaForm.bytecode, LuaEncryption.len);
  }
  if (_startsWith(file, _sigLEo)) {
    return _classify(cipher.decrypt(Uint8List.sublistView(file, 4)), LuaEncryption.leo, source);
  }
  return _classify(file, LuaEncryption.none, source);
}

DecodedLua _classify(Uint8List bytes, LuaEncryption enc, String source) {
  if (_startsWith(bytes, _sigLua)) return DecodedLua(bytes, LuaForm.bytecode, enc);
  final n = bytes.length < 4096 ? bytes.length : 4096;
  for (var i = 0; i < n; i++) {
    final c = bytes[i];
    if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
      throw TelltaleFormatError('Lua decoded to neither bytecode nor text (byte 0x${c.toRadixString(16)} at $i)',
          source: source, offset: i);
    }
  }
  return DecodedLua(bytes, LuaForm.source, enc);
}
```
Export it.

- [ ] **Step 4: Run the unit and gamedata tests, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add Telltale Lua decryption (LEn/LEo) with real-data checks"`

---

### Task 8: Lua 5.2 binary chunk loader and straight-line evaluator

**Files:**
- Create: `lib/src/lua/lua52.dart`, `lib/src/lua/lua_eval.dart`, `lib/src/testing/lua_writer.dart`
- Test: `test/lua/lua52_test.dart`, `test/lua/lua52_gamedata_test.dart`
- Modify: `lib/telltale.dart`, `lib/testing.dart`

**Interfaces:**
- Consumes: `TelltaleFormatError`, `decodeLua`, `GameInstall` (gamedata).
- Produces:
  - `LuaChunkHeader { version, format, intSize, sizeTSize, instructionSize, numberSize, integralNumbers }`
  - `LuaProto { lineDefined, lastLineDefined, numParams, isVararg, maxStackSize, List<int> code, List<Object?> constants, List<LuaProto> protos, List<LuaUpvalDesc> upvalues, String? sourceName, List<int> lineInfo, List<LuaLocal> locals, List<String> upvalueNames }`
  - `LuaChunk.parse(Uint8List, {String source})` → `LuaChunk { header, main }`
  - `class LuaTable { Object? operator [](Object? k); void operator []=(Object? k, Object? v); List<Object?> toList(); Map<Object, Object?> get fields; }`
  - `typedef LuaNative = List<Object?> Function(List<Object?> args)`
  - `void runStraightLine(LuaProto f, LuaTable env, {String source, int maxSteps})`
  - Testing:
    - `int iABC(int op, int a, int b, int c)`, `int iABx(int op, int a, int bx)`
    - `Uint8List buildLua52Chunk({required List<int> code, required List<Object?> constants, int numberSize = 4, int maxStack = 8})`

Lua 5.2 chunk layout (`lundump.c` 5.2 order):
1. Header (18 bytes).
2. Main function:
   - `int linedefined`, `int lastlinedefined`, `u8 numparams`, `u8 is_vararg`, `u8 maxstacksize`
   - code: `int n` + n×u32
   - constants: `int n`, then each constant is `u8 type` (0 nil, 1 bool + u8, 3 number, 4 string) followed by its value; then protos: `int n` + n×function
   - upvalues: `int n` + n×(`u8 instack`, `u8 idx`)
   - debug: `string source`, `int n` + n×int lineinfo, `int n` + n×(`string`, `int`, `int`) locals, `int n` + n×string upvalue names
   - A string is `size_t len` (counting its trailing NUL; 0 means none) followed by `len` bytes.

Instruction fields: `op = i & 0x3F; A = (i>>6) & 0xFF; C = (i>>14) & 0x1FF; B = (i>>23) & 0x1FF; Bx = i>>14; sBx = Bx - 131071; Ax = i>>6`. `RK(x)` is constant `x & 0xFF` when `x & 0x100` is set, otherwise a register.

5.2 opcodes:

| | | | | | | | | | |
|---|---|---|---|---|---|---|---|---|---|
| 0 MOVE | 1 LOADK | 2 LOADKX | 3 LOADBOOL | 4 LOADNIL | 5 GETUPVAL | 6 GETTABUP | 7 GETTABLE | 8 SETTABUP | 9 SETUPVAL |
| 10 SETTABLE | 11 NEWTABLE | 12 SELF | 13 ADD | 14 SUB | 15 MUL | 16 DIV | 17 MOD | 18 POW | 19 UNM |
| 20 NOT | 21 LEN | 22 CONCAT | 23 JMP | 24 EQ | 25 LT | 26 LE | 27 TEST | 28 TESTSET | 29 CALL |
| 30 TAILCALL | 31 RETURN | 32 FORLOOP | 33 FORPREP | 34 TFORCALL | 35 TFORLOOP | 36 SETLIST | 37 CLOSURE | 38 VARARG | 39 EXTRAARG |

`LFIELDS_PER_FLUSH` = 50.

- [ ] **Step 1: Write the test writer** `lib/src/testing/lua_writer.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';

int iABC(int op, int a, int b, int c) => op | (a << 6) | (c << 14) | (b << 23);
int iABx(int op, int a, int bx) => op | (a << 6) | (bx << 14);

/// Minimal Lua 5.2 binary chunk: one main function, vararg, one upvalue (_ENV).
Uint8List buildLua52Chunk(
    {required List<int> code, required List<Object?> constants, int numberSize = 4, int maxStack = 8}) {
  final b = BytesBuilder();
  void u8(int v) => b.addByte(v);
  void i32(int v) => b.add(Uint8List(4)..buffer.asByteData().setInt32(0, v, Endian.little));
  void str(String? s) {
    if (s == null) return i32(0);
    final bytes = utf8.encode(s);
    i32(bytes.length + 1);
    b
      ..add(bytes)
      ..addByte(0);
  }

  b.add([0x1B, 0x4C, 0x75, 0x61, 0x52, 0x00, 0x01, 0x04, 0x04, 0x04, numberSize, 0x00, 0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A]);
  i32(0);
  i32(0);
  u8(0);
  u8(1);
  u8(maxStack);
  i32(code.length);
  for (final c in code) {
    b.add(Uint8List(4)..buffer.asByteData().setUint32(0, c, Endian.little));
  }
  i32(constants.length);
  for (final k in constants) {
    switch (k) {
      case null:
        u8(0);
      case bool v:
        u8(1);
        u8(v ? 1 : 0);
      case num v:
        u8(3);
        final bd = ByteData(numberSize);
        numberSize == 4 ? bd.setFloat32(0, v.toDouble(), Endian.little) : bd.setFloat64(0, v.toDouble(), Endian.little);
        b.add(bd.buffer.asUint8List());
      case String v:
        u8(4);
        str(v);
      default:
        throw ArgumentError('constant $k');
    }
  }
  i32(0); // protos
  i32(1); // upvalues
  u8(1);
  u8(0);
  str('=test');
  i32(0); // lineinfo
  i32(0); // locals
  i32(1); // upvalue names
  str('_ENV');
  return b.toBytes();
}
```
Export it from `lib/testing.dart`.

- [ ] **Step 2: Failing tests** `test/lua/lua52_test.dart`

```dart
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

// Opcodes used below.
const move = 0, loadk = 1, gettabup = 6, settable = 10, newtable = 11, concat = 22, call = 29, ret = 31, setlist = 36;
int k(int i) => 0x100 | i;

void main() {
  // local set = {}; set.name = "X"; set.priority = 350
  // set.gameDataArchives = { _currentDirectory .. "a.ttarch2" }; RegisterSetDescription(set)
  final constants = <Object?>['name', 'X', 'priority', 350, '_currentDirectory', 'a.ttarch2', 'gameDataArchives',
    'RegisterSetDescription'];
  final code = [
    iABC(newtable, 0, 0, 0),
    iABC(settable, 0, k(0), k(1)),
    iABC(settable, 0, k(2), k(3)),
    iABC(newtable, 1, 1, 0),
    iABC(gettabup, 2, 0, k(4)),
    iABx(loadk, 3, 5),
    iABC(concat, 2, 2, 3),
    iABC(setlist, 1, 1, 1),
    iABC(settable, 0, k(6), 1),
    iABC(gettabup, 1, 0, k(7)),
    iABC(move, 2, 0, 0),
    iABC(call, 1, 2, 1),
    iABC(ret, 0, 1, 0),
  ];

  test('parses header and prototype', () {
    final c = LuaChunk.parse(buildLua52Chunk(code: code, constants: constants));
    expect(c.header.version, 0x52);
    expect(c.header.numberSize, 4);
    expect(c.main.code, code);
    expect(c.main.constants[3], 350.0);
    expect(c.main.upvalueNames, ['_ENV']);
  });

  test('8-byte numbers are supported too', () {
    final c = LuaChunk.parse(buildLua52Chunk(code: code, constants: constants, numberSize: 8));
    expect(c.main.constants[3], 350.0);
  });

  test('straight-line evaluator builds and registers the table', () {
    final registered = <LuaTable>[];
    final env = LuaTable()
      ..['_currentDirectory'] = 'C:/game/'
      ..['RegisterSetDescription'] = (List<Object?> args) {
        registered.add(args.single as LuaTable);
        return const <Object?>[];
      };
    runStraightLine(LuaChunk.parse(buildLua52Chunk(code: code, constants: constants)).main, env);
    final set = registered.single;
    expect(set['name'], 'X');
    expect(set['priority'], 350.0);
    expect((set['gameDataArchives'] as LuaTable).toList(), ['C:/game/a.ttarch2']);
  });

  test('unsupported opcode is a format error', () {
    final c = LuaChunk.parse(buildLua52Chunk(code: [iABC(32, 0, 0, 0)], constants: const []));
    expect(() => runStraightLine(c.main, LuaTable()), throwsA(isA<TelltaleFormatError>()));
  });

  test('truncated chunk is a format error', () {
    final bytes = buildLua52Chunk(code: code, constants: constants);
    expect(() => LuaChunk.parse(bytes.sublist(0, 40)), throwsA(isA<TelltaleFormatError>()));
  });

  test('table keys normalise integral floats to ints', () {
    final t = LuaTable()..[1.0] = 'a';
    expect(t[1], 'a');
    expect(t.toList(), ['a']);
  });
}
```
`test/lua/lua52_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'dart:io';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  test('s2 bytecode resdesc evaluates to the gender patch set', () {
    final inst = GameInstall.open(dir!);
    final p = inst.resdescPaths().firstWhere((p) => p.toLowerCase().endsWith('_project_loc_gender_patch.lua'));
    final d = decodeLua(File(p).readAsBytesSync(), inst.cipher, source: p);
    final registered = <LuaTable>[];
    final env = LuaTable()
      ..['_currentDirectory'] = ''
      ..['RegisterSetDescription'] = (List<Object?> a) {
        registered.add(a.single as LuaTable);
        return const <Object?>[];
      };
    runStraightLine(LuaChunk.parse(d.bytes, source: p).main, env, source: p);
    final set = registered.single;
    expect(set['name'], 'Project_patchLocGender');
    expect(set['logicalDestination'], '<Project>');
    expect(set['version'], 'patch');
    expect((set['gameDataArchives'] as LuaTable).toList(), ['mc2_patch_loc_male_enc.ttarch2']);
    expect(set['priority'], isA<double>());
  }, skip: dir == null ? 'no s2 install' : false);

  for (final season in ['s1', 's2']) {
    final sdir = gameDir(season);
    test('$season: every Engine_Lua script loads as a 5.2 chunk', () {
      final inst = GameInstall.open(sdir!);
      final a = inst.openArchive(inst.archivePaths().firstWhere((p) => p.endsWith('_Engine_Lua_data.ttarch2')));
      for (final e in a.entries.where((e) => e.name.toLowerCase().endsWith('.lua'))) {
        final d = decodeLua(a.open(e).read(0, e.size), inst.cipher, source: e.name);
        final c = LuaChunk.parse(d.bytes, source: e.name);
        expect(c.main.code, isNotEmpty, reason: e.name);
      }
      a.close();
    }, skip: sdir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement** `lib/src/lua/lua52.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';

/// Lua 5.2 binary chunks as shipped by MCSM (4-byte float lua_Number). The loader
/// follows the 5.2 lundump layout; see docs/formats/lua-and-resdesc.md.
class LuaChunkHeader {
  const LuaChunkHeader(this.version, this.format, this.intSize, this.sizeTSize, this.instructionSize,
      this.numberSize, this.integralNumbers);
  final int version, format, intSize, sizeTSize, instructionSize, numberSize;
  final bool integralNumbers;
}

class LuaUpvalDesc {
  const LuaUpvalDesc(this.inStack, this.index);
  final bool inStack;
  final int index;
}

class LuaLocal {
  const LuaLocal(this.name, this.startPc, this.endPc);
  final String name;
  final int startPc, endPc;
}

class LuaProto {
  LuaProto({
    required this.lineDefined,
    required this.lastLineDefined,
    required this.numParams,
    required this.isVararg,
    required this.maxStackSize,
    required this.code,
    required this.constants,
    required this.protos,
    required this.upvalues,
    required this.sourceName,
    required this.lineInfo,
    required this.locals,
    required this.upvalueNames,
  });
  final int lineDefined, lastLineDefined, numParams, maxStackSize;
  final bool isVararg;
  final List<int> code;

  /// null, bool, double (or int for integral-number chunks), String.
  final List<Object?> constants;
  final List<LuaProto> protos;
  final List<LuaUpvalDesc> upvalues;
  final String? sourceName;
  final List<int> lineInfo;
  final List<LuaLocal> locals;
  final List<String> upvalueNames;
}

class LuaChunk {
  LuaChunk._(this.header, this.main);
  final LuaChunkHeader header;
  final LuaProto main;

  static LuaChunk parse(Uint8List bytes, {String source = '?'}) {
    final r = _Reader(bytes, source);
    const sig = [0x1B, 0x4C, 0x75, 0x61];
    for (var i = 0; i < 4; i++) {
      if (r.u8() != sig[i]) throw TelltaleFormatError('not a Lua binary chunk', source: source, offset: 0);
    }
    final version = r.u8();
    if (version != 0x52) {
      throw TelltaleFormatError('unsupported Lua version 0x${version.toRadixString(16)}', source: source, offset: 4);
    }
    final format = r.u8();
    final little = r.u8() == 1;
    final h = LuaChunkHeader(version, format, r.u8(), r.u8(), r.u8(), r.u8(), r.u8() != 0);
    if (format != 0 || !little || h.instructionSize != 4 || ![4, 8].contains(h.intSize) ||
        ![4, 8].contains(h.sizeTSize) || ![4, 8].contains(h.numberSize)) {
      throw TelltaleFormatError('unsupported Lua chunk layout', source: source, offset: 5);
    }
    const tail = [0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A];
    for (final t in tail) {
      if (r.u8() != t) throw TelltaleFormatError('corrupt Lua header tail', source: source, offset: r.pos - 1);
    }
    r
      ..intSize = h.intSize
      ..sizeTSize = h.sizeTSize
      ..numberSize = h.numberSize
      ..integral = h.integralNumbers;
    return LuaChunk._(h, _function(r, null));
  }

  static LuaProto _function(_Reader r, String? parentSource) {
    final lineDefined = r.int_();
    final lastLine = r.int_();
    final numParams = r.u8();
    final isVararg = r.u8() != 0;
    final maxStack = r.u8();
    final code = [for (var i = 0, n = r.count(4); i < n; i++) r.uint(4)];
    final constants = <Object?>[
      for (var i = 0, n = r.count(1); i < n; i++)
        switch (r.u8()) {
          0 => null,
          1 => r.u8() != 0,
          3 => r.number(),
          4 => r.string(),
          final t => throw TelltaleFormatError('bad Lua constant type $t', source: r.source, offset: r.pos - 1),
        }
    ];
    final protos = [for (var i = 0, n = r.count(1); i < n; i++) _function(r, parentSource)];
    final upvalues = [for (var i = 0, n = r.count(2); i < n; i++) LuaUpvalDesc(r.u8() != 0, r.u8())];
    final src = r.string() ?? parentSource;
    final lineInfo = [for (var i = 0, n = r.count(r.intSize); i < n; i++) r.int_()];
    final locals = [for (var i = 0, n = r.count(1); i < n; i++) LuaLocal(r.string() ?? '', r.int_(), r.int_())];
    final upNames = [for (var i = 0, n = r.count(1); i < n; i++) r.string() ?? ''];
    return LuaProto(
      lineDefined: lineDefined,
      lastLineDefined: lastLine,
      numParams: numParams,
      isVararg: isVararg,
      maxStackSize: maxStack,
      code: code,
      constants: constants,
      protos: protos,
      upvalues: upvalues,
      sourceName: src,
      lineInfo: lineInfo,
      locals: locals,
      upvalueNames: upNames,
    );
  }
}

class _Reader {
  _Reader(this.b, this.source) : bd = ByteData.sublistView(b);
  final Uint8List b;
  final ByteData bd;
  final String source;
  int pos = 0;
  int intSize = 4, sizeTSize = 4, numberSize = 4;
  bool integral = false;

  void need(int n) {
    if (n < 0 || pos + n > b.length) throw TelltaleFormatError('truncated Lua chunk', source: source, offset: pos);
  }

  int u8() {
    need(1);
    return b[pos++];
  }

  int uint(int size) {
    need(size);
    final v = size == 4 ? bd.getUint32(pos, Endian.little) : bd.getUint64(pos, Endian.little);
    pos += size;
    return v;
  }

  int int_() {
    need(intSize);
    final v = intSize == 4 ? bd.getInt32(pos, Endian.little) : bd.getInt64(pos, Endian.little);
    pos += intSize;
    return v;
  }

  /// A count followed by items of at least [minItemSize] bytes each; rejects absurd counts.
  int count(int minItemSize) {
    final n = int_();
    if (n < 0 || n * minItemSize > b.length - pos) {
      throw TelltaleFormatError('bad Lua count $n', source: source, offset: pos - intSize);
    }
    return n;
  }

  Object number() {
    need(numberSize);
    final Object v;
    if (integral) {
      v = numberSize == 4 ? bd.getInt32(pos, Endian.little) : bd.getInt64(pos, Endian.little);
    } else {
      v = numberSize == 4 ? bd.getFloat32(pos, Endian.little) : bd.getFloat64(pos, Endian.little);
    }
    pos += numberSize;
    return v;
  }

  String? string() {
    final n = uint(sizeTSize);
    if (n == 0) return null;
    need(n);
    final raw = b.sublist(pos, pos + n - 1);
    pos += n;
    try {
      return utf8.decode(raw);
    } on FormatException {
      return latin1.decode(raw);
    }
  }
}
```
`lib/src/lua/lua_eval.dart`:
```dart
import '../errors.dart';
import 'lua52.dart';

typedef LuaNative = List<Object?> Function(List<Object?> args);

/// A Lua table. Keys are normalised (integral doubles become ints).
class LuaTable {
  final Map<Object, Object?> fields = {};

  static Object _key(Object? k) {
    if (k == null) throw ArgumentError('table index is nil');
    if (k is double && k.isFinite && k == k.truncateToDouble()) return k.toInt();
    return k;
  }

  Object? operator [](Object? k) => fields[_key(k)];

  void operator []=(Object? k, Object? v) {
    final key = _key(k);
    if (v == null) {
      fields.remove(key);
    } else {
      fields[key] = v;
    }
  }

  /// The array part 1..n (stops at the first gap).
  List<Object?> toList() => [for (var i = 1; fields.containsKey(i); i++) fields[i]];
}

String _toStr(Object? v, String source) => switch (v) {
      String s => s,
      double d when d.isFinite && d == d.truncateToDouble() => d.toInt().toString(),
      num n => n.toString(),
      _ => throw TelltaleFormatError('attempt to concatenate a ${v.runtimeType}', source: source),
    };

/// Runs straight-line setup code (no loops or closures), e.g. resource descriptors.
/// Upvalue 0 is `_ENV` = [env]. Anything else raises [TelltaleFormatError].
void runStraightLine(LuaProto f, LuaTable env, {String source = '?', int maxSteps = 100000}) {
  final regs = List<Object?>.filled(f.maxStackSize + 16, null);
  Object? rk(int x) => (x & 0x100) != 0 ? f.constants[x & 0xFF] : regs[x];
  Never fail(String msg, int pc) => throw TelltaleFormatError('$msg (pc $pc)', source: source);
  LuaTable table(Object? v, int pc) => v is LuaTable ? v : fail('attempt to index a ${v.runtimeType}', pc);
  LuaTable upval(int i, int pc) => i == 0 ? env : fail('upvalue $i unsupported', pc);

  var pc = 0;
  for (var steps = 0; steps < maxSteps; steps++) {
    if (pc >= f.code.length) return;
    final i = f.code[pc++];
    final op = i & 0x3F, a = (i >> 6) & 0xFF, c = (i >> 14) & 0x1FF, b = (i >> 23) & 0x1FF, bx = i >> 14;
    switch (op) {
      case 0: // MOVE
        regs[a] = regs[b];
      case 1: // LOADK
        regs[a] = f.constants[bx];
      case 2: // LOADKX
        regs[a] = f.constants[f.code[pc++] >> 6];
      case 3: // LOADBOOL
        regs[a] = b != 0;
        if (c != 0) pc++;
      case 4: // LOADNIL
        for (var j = 0; j <= b; j++) {
          regs[a + j] = null;
        }
      case 5: // GETUPVAL
        regs[a] = upval(b, pc);
      case 6: // GETTABUP
        regs[a] = upval(b, pc)[rk(c)];
      case 7: // GETTABLE
        regs[a] = table(regs[b], pc)[rk(c)];
      case 8: // SETTABUP
        upval(a, pc)[rk(b)] = rk(c);
      case 10: // SETTABLE
        table(regs[a], pc)[rk(b)] = rk(c);
      case 11: // NEWTABLE
        regs[a] = LuaTable();
      case 22: // CONCAT
        regs[a] = [for (var j = b; j <= c; j++) _toStr(regs[j], source)].join();
      case 23: // JMP
        pc += bx - 131071;
      case 29: // CALL
        final fn = regs[a];
        if (fn is! LuaNative) fail('attempt to call a ${fn.runtimeType}', pc);
        if (b == 0 || c == 0) fail('variable-count CALL unsupported', pc);
        final res = fn([for (var j = 1; j < b; j++) regs[a + j]]);
        for (var j = 0; j < c - 1; j++) {
          regs[a + j] = j < res.length ? res[j] : null;
        }
      case 31: // RETURN
        return;
      case 36: // SETLIST
        if (b == 0) fail('variable-count SETLIST unsupported', pc);
        final block = c != 0 ? c : f.code[pc++] >> 6;
        final t = table(regs[a], pc);
        for (var j = 1; j <= b; j++) {
          t[(block - 1) * 50 + j] = regs[a + j];
        }
      default:
        fail('opcode $op not supported by the straight-line evaluator', pc);
    }
  }
  throw TelltaleFormatError('step limit exceeded', source: source);
}
```
Export both from `lib/telltale.dart`.

- [ ] **Step 5: Run the unit and gamedata tests, expect PASS.** If an Engine_Lua script fails to load, the loader's layout is wrong. Fix the loader rather than skipping the script.
- [ ] **Step 6: Gates and commit:** `git commit -m "Add Lua 5.2 chunk loader (float numbers) and straight-line evaluator"`

---

### Task 9: Resource descriptors (source parser and archive sets)

**Files:**
- Create: `lib/src/vfs/resdesc.dart`
- Test: `test/vfs/resdesc_test.dart`, `test/vfs/resdesc_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `LuaTable`, `runStraightLine`, `LuaChunk`, `decodeLua`, `Blowfish`, `baseName`.
- Produces:
  - `enum EnableMode { constant, bootable, localization }`
  - `class ArchiveSet { String name, logicalName, logicalDestination; int priority; EnableMode enableMode; String version; int descriptionPriority; int gameDataPriority; List<String> archives; String descriptor; }`, plus `factory ArchiveSet.fromTable(LuaTable, {required String descriptor})`
  - `List<LuaTable> evalResdescSource(String src, {String source})`
  - `List<ArchiveSet> readResdesc(Uint8List file, Blowfish cipher, {required String descriptor})`

`_currentDirectory` evaluates to `''`, so archive names stay basenames; `ArchiveSet.archives` holds basenames.

- [ ] **Step 1: Failing tests** `test/vfs/resdesc_test.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

const boot = '''
local set = {}
set.name = "Boot"
set.setName = "Boot"
set.logicalName = "<Boot>"
set.logicalDestination = "<>"
set.priority = 10
set.localDir = _currentDirectory
set.enableMode = "bootable"
set.version = "trunk"
set.descriptionPriority = 0
set.gameDataPriority = 0
set.localDirIncludeOnly = nil
set.localDirIncludeBase = true
set.localDirExclude = 
{
    "_dev/"
}
set.gameDataArchives = 
{
    _currentDirectory .. "MCSM_pc_Boot_data.ttarch2",
    _currentDirectory .. "MCSM_pc_Boot_ms.ttarch2",
}
-- comment
RegisterSetDescription(set)
''';

void main() {
  final cipher = Blowfish(List.generate(55, (i) => i + 7), telltale: true);

  test('source descriptor becomes an ArchiveSet', () {
    final sets = readResdesc(Uint8List.fromList(utf8.encode(boot.replaceAll('\n', '\r\n'))), cipher,
        descriptor: '_resdesc_50_Boot.lua');
    final s = sets.single;
    expect(s.name, 'Boot');
    expect(s.logicalName, '<Boot>');
    expect(s.logicalDestination, '<>');
    expect(s.priority, 10);
    expect(s.enableMode, EnableMode.bootable);
    expect(s.archives, ['MCSM_pc_Boot_data.ttarch2', 'MCSM_pc_Boot_ms.ttarch2']);
    expect(s.descriptor, '_resdesc_50_Boot.lua');
  });

  test('negative priorities and LEo-encrypted descriptors', () {
    final src = boot.replaceFirst('set.priority = 10', 'set.priority = -8888');
    final file = Uint8List.fromList([0x1B, 0x4C, 0x45, 0x6F, ...cipher.encrypt(Uint8List.fromList(utf8.encode(src)))]);
    expect(readResdesc(file, cipher, descriptor: 'x').single.priority, -8888);
  });

  test('unknown statement is a format error with the descriptor name', () {
    expect(() => evalResdescSource('local set = {}\nfor i=1,2 do end', source: 'bad.lua'),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'bad.lua')));
  });

  test('missing gameDataArchives is a format error', () {
    expect(
        () => readResdesc(Uint8List.fromList(utf8.encode(boot.replaceAll(RegExp(r'set\.gameDataArchives[^}]*}'), ''))),
            cipher, descriptor: 'd'),
        throwsA(isA<TelltaleFormatError>()));
  });
}
```
`test/vfs/resdesc_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'dart:io';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every descriptor yields one set; archives on disk are all referenced', () {
      final inst = GameInstall.open(dir!);
      final sets = [
        for (final p in inst.resdescPaths())
          ...readResdesc(File(p).readAsBytesSync(), inst.cipher, descriptor: baseName(p))
      ];
      expect(sets, hasLength(inst.resdescPaths().length));
      final referenced = {for (final s in sets) ...s.archives.map((a) => a.toLowerCase())};
      final onDisk = inst.archivePaths().map((p) => baseName(p).toLowerCase()).toSet();
      // Record reality: print the differences; they feed the catalog's unregistered/missing lists.
      print('$season unreferenced on disk: ${onDisk.difference(referenced)}');
      print('$season referenced but missing: ${referenced.difference(onDisk)}');
      expect(onDisk.difference(referenced).length, lessThan(onDisk.length ~/ 10));
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `lib/src/vfs/resdesc.dart`

```dart
import 'dart:convert';
import 'dart:typed_data';

import '../crypto/blowfish.dart';
import '../errors.dart';
import '../lua/lua52.dart';
import '../lua/lua_eval.dart';
import '../lua/lua_file.dart';

enum EnableMode { constant, bootable, localization }

/// One `RegisterSetDescription` call (docs/formats/lua-and-resdesc.md).
class ArchiveSet {
  const ArchiveSet({
    required this.name,
    required this.logicalName,
    required this.logicalDestination,
    required this.priority,
    required this.enableMode,
    required this.version,
    required this.descriptionPriority,
    required this.gameDataPriority,
    required this.archives,
    required this.descriptor,
  });

  factory ArchiveSet.fromTable(LuaTable t, {required String descriptor}) {
    Never bad(String what) => throw TelltaleFormatError('resdesc $what', source: descriptor);
    String str(String k, [String? orElse]) => switch (t[k]) {
          String s => s,
          null when orElse != null => orElse,
          _ => bad('field "$k" missing or not a string'),
        };
    int number(String k, [int? orElse]) => switch (t[k]) {
          num n => n.toInt(),
          null when orElse != null => orElse,
          _ => bad('field "$k" missing or not a number'),
        };
    final archives = t['gameDataArchives'];
    if (archives is! LuaTable) bad('field "gameDataArchives" missing');
    final mode = EnableMode.values.where((m) => m.name == str('enableMode')).firstOrNull ??
        bad('unknown enableMode "${str('enableMode')}"');
    return ArchiveSet(
      name: str('name'),
      logicalName: str('logicalName'),
      logicalDestination: str('logicalDestination', '<>'),
      priority: number('priority'),
      enableMode: mode,
      version: str('version', ''),
      descriptionPriority: number('descriptionPriority', 0),
      gameDataPriority: number('gameDataPriority', 0),
      archives: [
        for (final a in archives.toList())
          if (a is String) a.substring(a.lastIndexOf(RegExp(r'[/\\]')) + 1) else bad('archive entry not a string')
      ],
      descriptor: descriptor,
    );
  }

  final String name, logicalName, logicalDestination, version, descriptor;
  final int priority, descriptionPriority, gameDataPriority;
  final EnableMode enableMode;
  final List<String> archives;
}

final _token = RegExp(r'''\s+|--[^\n]*|"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|(-?\d+(?:\.\d+)?)|([A-Za-z_][A-Za-z0-9_]*)|(\.\.|[=.{}(),;])''');

String _unescape(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m[1]!) {
      'n' => '\n',
      't' => '\t',
      'r' => '\r',
      final c => c,
    });

/// Evaluates the restricted Lua of `_resdesc_*.lua` source files and returns the
/// tables passed to `RegisterSetDescription`.
List<LuaTable> evalResdescSource(String src, {String source = '?'}) {
  final toks = <(String kind, Object value, int line)>[];
  var pos = 0, line = 1;
  while (pos < src.length) {
    final m = _token.matchAsPrefix(src, pos);
    if (m == null) throw TelltaleFormatError('unexpected character on line $line', source: source, offset: pos);
    final text = m[0]!;
    if (m[1] != null || m[2] != null) {
      toks.add(('str', _unescape(m[1] ?? m[2]!), line));
    } else if (m[3] != null) {
      toks.add(('num', m[3]!.contains('.') ? double.parse(m[3]!) : int.parse(m[3]!), line));
    } else if (m[4] != null) {
      toks.add(('name', m[4]!, line));
    } else if (m[5] != null) {
      toks.add(('sym', m[5]!, line));
    }
    line += '\n'.allMatches(text).length;
    pos = m.end;
  }

  var i = 0;
  Never fail(String msg) =>
      throw TelltaleFormatError('$msg on line ${i < toks.length ? toks[i].$3 : line}', source: source);
  bool isSym(String s) => i < toks.length && toks[i].$1 == 'sym' && toks[i].$2 == s;
  void expectSym(String s) => isSym(s) ? i++ : fail('expected "$s"');
  String name() => i < toks.length && toks[i].$1 == 'name' ? toks[i++].$2 as String : fail('expected a name');

  final vars = <String, Object?>{'_currentDirectory': ''};
  final registered = <LuaTable>[];
  String show(Object? v) => v is double && v == v.truncateToDouble() ? '${v.toInt()}' : '$v';
  late final Object? Function() expr;

  Object? term() {
    if (i >= toks.length) fail('unexpected end');
    final (kind, value, _) = toks[i];
    if (kind == 'str' || kind == 'num') {
      i++;
      return value;
    }
    if (isSym('{')) {
      i++;
      final t = LuaTable();
      var n = 0;
      while (!isSym('}')) {
        t[++n] = expr();
        if (!isSym('}')) expectSym(',');
      }
      i++;
      return t;
    }
    final id = name();
    return switch (id) {
      'true' => true,
      'false' => false,
      'nil' => null,
      _ when vars.containsKey(id) => vars[id],
      _ => fail('unknown variable "$id"'),
    };
  }

  expr = () {
    var v = term();
    while (isSym('..')) {
      i++;
      v = '${show(v)}${show(term())}';
    }
    return v;
  };

  while (i < toks.length) {
    if (isSym(';')) {
      i++;
      continue;
    }
    final id = name();
    if (id == 'local') {
      final v = name();
      expectSym('=');
      vars[v] = expr();
    } else if (isSym('.')) {
      i++;
      final field = name();
      expectSym('=');
      final target = vars[id];
      if (target is! LuaTable) fail('"$id" is not a table');
      target[field] = expr();
    } else if (isSym('(')) {
      i++;
      final arg = vars[name()];
      expectSym(')');
      if (id != 'RegisterSetDescription' || arg is! LuaTable) fail('unsupported call "$id"');
      registered.add(arg);
    } else {
      fail('unsupported statement starting with "$id"');
    }
  }
  return registered;
}
```
Then `readResdesc`:
```dart
List<ArchiveSet> readResdesc(Uint8List file, Blowfish cipher, {required String descriptor}) {
  final d = decodeLua(file, cipher, source: descriptor);
  final List<LuaTable> tables;
  if (d.form == LuaForm.source) {
    tables = evalResdescSource(utf8.decode(d.bytes, allowMalformed: true), source: descriptor);
  } else {
    tables = [];
    final env = LuaTable()
      ..['_currentDirectory'] = ''
      ..['RegisterSetDescription'] = (List<Object?> args) {
        final t = args.isEmpty ? null : args.first;
        if (t is! LuaTable) throw TelltaleFormatError('RegisterSetDescription without a table', source: descriptor);
        tables.add(t);
        return const <Object?>[];
      };
    runStraightLine(LuaChunk.parse(d.bytes, source: descriptor).main, env, source: descriptor);
  }
  return [for (final t in tables) ArchiveSet.fromTable(t, descriptor: descriptor)];
}
```
Export `src/vfs/resdesc.dart`.

- [ ] **Step 4: Run the unit and gamedata tests, expect PASS.** Record the printed unreferenced/missing lists in `docs/formats/lua-and-resdesc.md` under "Not yet known".
- [ ] **Step 5: Gates and commit:** `git commit -m "Parse resource descriptors (source and bytecode) into archive sets"`

---

### Task 10: Search order and GameVfs

**Files:**
- Create: `lib/src/vfs/search_order.dart`, `lib/src/vfs/game_vfs.dart`, `lib/src/testing/fake_install.dart`
- Test: `test/vfs/search_order_test.dart`, `test/vfs/game_vfs_test.dart`, `test/vfs/game_vfs_gamedata_test.dart`
- Modify: `lib/telltale.dart`, `lib/testing.dart`

**Interfaces:**
- Consumes: `ArchiveSet`, `EnableMode`, `readResdesc`, `GameInstall`, `Tta4Archive`, `Tta4Entry`, `crc64OfName`, `wrapNctt`, `buildTta4`.
- Produces:
  - `List<(ArchiveSet, String)> resolveSearchOrder(List<ArchiveSet> sets, {Set<String>? enabledSets})`: highest precedence first. `null` means every set is enabled.
  - `List<ArchiveSet> dedupeSets(List<ArchiveSet> inRegistrationOrder)`: higher `descriptionPriority` wins; on a tie the first is kept.
  - `class MountedArchive { String path; String fileName; ArchiveSet? set; Tta4Archive archive; int rank; }`
  - `class FileCopy { MountedArchive mount; Tta4Entry entry; String get name; ByteSource open(); }`
  - `class GameVfs`:
    - `static GameVfs mount(GameInstall, {Set<String>? enabledSets})`
    - `List<ArchiveSet> sets`, `List<MountedArchive> mounts` (rank order)
    - `List<String> missingArchives`, `List<String> unmountedArchives`
    - `FileCopy? resolve(String)`, `List<FileCopy> copies(String)`, `Iterable<List<FileCopy>> allCopies()`, `void close()`
  - Testing: `GameInstall buildFakeInstall(String dir, {GameProfile profile = GameProfile.s1, required Map<String, Map<String, Uint8List>> archives, required Map<String, String> resdescs})`. It writes the exe stub, NCTT archives and plain-source `.lua` files, then returns `GameInstall.open(dir)`.

Semantics are in `docs/formats/lua-and-resdesc.md` ("Engine semantics"):
- Each set's game data always maps its archives into `<Name>` at `gameDataPriority`, in list order.
- A set's main mapping (`<Name>` into `logicalDestination` at `priority`) exists only if the set is `constant` or enabled.
- `"<>"` is the root. A search walks from the root, taking children in descending priority; ties keep insertion order.
- Archives on disk that no set references are appended last, with `set == null`.

- [ ] **Step 1: Write the fake install builder** `lib/src/testing/fake_install.dart`

```dart
import 'dart:io';
import 'dart:typed_data';

import '../game/profile.dart';
import '../io/game_install.dart';
import 'archive_writer.dart';

/// A synthetic install: exe stub, NCTT archives, plain-source resource descriptors.
GameInstall buildFakeInstall(String dir,
    {GameProfile profile = GameProfile.s1,
    required Map<String, Map<String, Uint8List>> archives,
    required Map<String, String> resdescs}) {
  Directory('$dir/Archives').createSync(recursive: true);
  File('$dir/${profile.exeName}').writeAsBytesSync(const [0x4D, 0x5A]);
  archives.forEach((name, files) => File('$dir/Archives/$name').writeAsBytesSync(wrapNctt(buildTta4(files))));
  resdescs.forEach((name, src) => File('$dir/Archives/$name').writeAsStringSync(src));
  return GameInstall.open(dir);
}

/// Source text of one resource descriptor, in the shipped files' shape.
String resdescSource(
    {required String name,
    required int priority,
    required String mode,
    String destination = '<>',
    int descriptionPriority = 0,
    required List<String> archives}) {
  return [
    'local set = {}',
    'set.name = "$name"',
    'set.logicalName = "<$name>"',
    'set.logicalDestination = "$destination"',
    'set.priority = $priority',
    'set.enableMode = "$mode"',
    'set.version = "trunk"',
    'set.descriptionPriority = $descriptionPriority',
    'set.gameDataPriority = 0',
    'set.gameDataArchives = {',
    for (final a in archives) '    _currentDirectory .. "$a",',
    '}',
    'RegisterSetDescription(set)',
  ].join('\r\n');
}
```
Export both functions from `lib/testing.dart`.

- [ ] **Step 2: Failing tests**

`test/vfs/search_order_test.dart`:
```dart
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

ArchiveSet s(String name, int priority, EnableMode mode, List<String> archives,
        {String dest = '<>', int dp = 0}) =>
    ArchiveSet(
        name: name,
        logicalName: '<$name>',
        logicalDestination: dest,
        priority: priority,
        enableMode: mode,
        version: 'trunk',
        descriptionPriority: dp,
        gameDataPriority: 0,
        archives: archives,
        descriptor: '$name.lua');

void main() {
  final sets = [
    s('Project', -8888, EnableMode.constant, ['project.ttarch2']),
    s('Boot', 10, EnableMode.bootable, ['boot_a.ttarch2', 'boot_b.ttarch2']),
    s('PatchBoot', 350, EnableMode.constant, ['patch.ttarch2'], dest: '<Boot>'),
    s('Ep1', 101, EnableMode.bootable, ['ep1.ttarch2']),
    s('Voice1', 130, EnableMode.localization, ['voice1.ttarch2'], dest: '<Ep1>'),
  ];
  List<String> names(Set<String>? enabled) =>
      resolveSearchOrder(sets, enabledSets: enabled).map((e) => e.$2).toList();

  test('everything enabled: highest priority location first, patches above base data', () {
    expect(names(null), ['voice1.ttarch2', 'ep1.ttarch2', 'patch.ttarch2', 'boot_a.ttarch2', 'boot_b.ttarch2',
      'project.ttarch2']);
  });

  test('only constant sets: bootable and localization chains are not searched', () {
    expect(names({}), ['project.ttarch2']);
  });

  test('enabling Boot brings its constant patch with it', () {
    expect(names({'Boot'}), ['patch.ttarch2', 'boot_a.ttarch2', 'boot_b.ttarch2', 'project.ttarch2']);
  });

  test('dedupeSets: higher descriptionPriority wins, tie keeps first', () {
    final a = s('X', 1, EnableMode.constant, ['a']);
    final b = s('X', 2, EnableMode.constant, ['b'], dp: 5);
    final c = s('X', 3, EnableMode.constant, ['c'], dp: 5);
    expect(dedupeSets([a, b, c]).single.archives, ['b']);
  });

  test('unreachable cycle is ignored', () {
    final cyc = [s('A', 1, EnableMode.constant, [], dest: '<B>'), s('B', 1, EnableMode.constant, [], dest: '<A>')];
    expect(resolveSearchOrder(cyc), isEmpty);
  });

  test('a cycle reachable from the root throws', () {
    final cyc = [
      s('A', 1, EnableMode.constant, [], dest: '<>'),
      s('B', 1, EnableMode.constant, [], dest: '<A>'),
      ArchiveSet(name: 'A2', logicalName: '<A>', logicalDestination: '<B>', priority: 1,
          enableMode: EnableMode.constant, version: '', descriptionPriority: 0, gameDataPriority: 0,
          archives: const [], descriptor: 'x'),
    ];
    expect(() => resolveSearchOrder(cyc), throwsA(isA<TelltaleFormatError>()));
  });
}
```

`test/vfs/game_vfs_test.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  late GameInstall inst;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vfs');
    inst = buildFakeInstall(dir.path, archives: {
      'project.ttarch2': {'b.prop': b('project'), 'only_project.lua': b('p')},
      'boot.ttarch2': {'a.prop': b('boot')},
      'patch.ttarch2': {'a.prop': b('patched')},
      'ep1.ttarch2': {'b.prop': b('ep1'), 'v.wav': b('ep1-voice')},
      'voice1.ttarch2': {'v.wav': b('voice1')},
      'orphan.ttarch2': {'o.txt': b('orphan')},
    }, resdescs: {
      '_resdesc_50_Project.lua': resdescSource(name: 'Project', priority: -8888, mode: 'constant', archives: ['project.ttarch2']),
      '_resdesc_50_Boot.lua': resdescSource(name: 'Boot', priority: 10, mode: 'bootable', archives: ['boot.ttarch2']),
      '_resdesc_50_PatchBoot.lua': resdescSource(name: 'PatchBoot', priority: 350, mode: 'constant', destination: '<Boot>', archives: ['patch.ttarch2']),
      '_resdesc_50_Ep1.lua': resdescSource(name: 'Ep1', priority: 101, mode: 'bootable', archives: ['ep1.ttarch2', 'gone.ttarch2']),
      '_resdesc_50_Voice1.lua': resdescSource(name: 'Voice1', priority: 130, mode: 'localization', destination: '<Ep1>', archives: ['voice1.ttarch2']),
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String read(GameVfs v, String name) {
    final c = v.resolve(name)!;
    return String.fromCharCodes(c.open().read(0, c.entry.size));
  }

  group('GameVfs precedence', () {
    test('all enabled: patch beats base, episode beats project, voice beats episode', () {
      final v = GameVfs.mount(inst);
      expect(read(v, 'A.PROP'), 'patched');
      expect(read(v, 'b.prop'), 'ep1');
      expect(read(v, 'v.wav'), 'voice1');
      expect(v.copies('a.prop').map((c) => c.mount.fileName), ['patch.ttarch2', 'boot.ttarch2']);
      v.close();
    });

    test('unreferenced archive is mounted last with no set', () {
      final v = GameVfs.mount(inst);
      expect(read(v, 'o.txt'), 'orphan');
      expect(v.resolve('o.txt')!.mount.set, isNull);
      expect(v.mounts.last.fileName, 'orphan.ttarch2');
      v.close();
    });

    test('missing archive is reported, not fatal', () {
      final v = GameVfs.mount(inst);
      expect(v.missingArchives, ['gone.ttarch2']);
      v.close();
    });

    test('only constant sets enabled', () {
      final v = GameVfs.mount(inst, enabledSets: {});
      expect(v.resolve('a.prop'), isNull);
      expect(read(v, 'b.prop'), 'project');
      expect(v.unmountedArchives, containsAll(['boot.ttarch2', 'patch.ttarch2', 'ep1.ttarch2', 'voice1.ttarch2']));
      v.close();
    });
  });
}
```
`test/vfs/game_vfs_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: mounts everything and resolves a known file', () {
      final v = GameVfs.mount(GameInstall.open(dir!));
      expect(v.mounts.length, greaterThan(100));
      expect(v.missingArchives, isEmpty);
      final anyLua = v.allCopies().firstWhere((c) => c.first.name.toLowerCase().endsWith('.lua')).first;
      expect(v.resolve(anyLua.name.toUpperCase())?.entry.nameCrc, anyLua.entry.nameCrc);
      v.close();
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement**

`lib/src/vfs/search_order.dart`:
```dart
import '../errors.dart';
import 'resdesc.dart';

/// Keeps one set per name: higher descriptionPriority wins; on a tie the first registration.
List<ArchiveSet> dedupeSets(List<ArchiveSet> inRegistrationOrder) {
  final byName = <String, ArchiveSet>{};
  for (final s in inRegistrationOrder) {
    final prev = byName[s.name];
    if (prev == null || s.descriptionPriority > prev.descriptionPriority) byName[s.name] = s;
  }
  return [for (final s in inRegistrationOrder) if (identical(byName[s.name], s)) s];
}

class _Child {
  _Child.archive(this.priority, this.seq, this.set, this.archive) : location = null;
  _Child.location(this.priority, this.seq, this.set, this.location) : archive = null;
  final int priority, seq;
  final ArchiveSet set;
  final String? archive, location;
}

/// Archive search order from the root location `<>`, highest precedence first
/// (docs/formats/lua-and-resdesc.md, "Engine semantics").
List<(ArchiveSet, String)> resolveSearchOrder(List<ArchiveSet> sets, {Set<String>? enabledSets}) {
  bool enabled(ArchiveSet s) =>
      s.enableMode == EnableMode.constant || enabledSets == null || enabledSets.contains(s.name);
  final children = <String, List<_Child>>{};
  var seq = 0;
  for (final s in sets) {
    for (final a in s.archives) {
      children.putIfAbsent(s.logicalName, () => []).add(_Child.archive(s.gameDataPriority, seq++, s, a));
    }
    if (enabled(s)) {
      children.putIfAbsent(s.logicalDestination, () => []).add(_Child.location(s.priority, seq++, s, s.logicalName));
    }
  }
  final out = <(ArchiveSet, String)>[];
  final visiting = <String>{};
  void walk(String loc) {
    if (!visiting.add(loc)) {
      throw TelltaleFormatError('cycle in logical locations at $loc', source: 'resource descriptors');
    }
    final cs = [...?children[loc]]
      ..sort((a, b) {
        final p = b.priority.compareTo(a.priority);
        return p != 0 ? p : a.seq.compareTo(b.seq);
      });
    for (final c in cs) {
      if (c.archive != null) {
        out.add((c.set, c.archive!));
      } else {
        walk(c.location!);
      }
    }
    visiting.remove(loc);
  }

  walk('<>');
  return out;
}
```
`lib/src/vfs/game_vfs.dart`:
```dart
import 'dart:io';

import '../archive/tta4.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';
import '../io/game_install.dart';
import 'resdesc.dart';
import 'search_order.dart';

class MountedArchive {
  MountedArchive(this.path, this.set, this.archive, this.rank);
  final String path;
  final ArchiveSet? set;
  final Tta4Archive archive;

  /// Position in the search order; 0 = highest precedence.
  final int rank;
  String get fileName => baseName(path);
}

class FileCopy {
  FileCopy(this.mount, this.entry);
  final MountedArchive mount;
  final Tta4Entry entry;
  String get name => entry.name;
  ByteSource open() => mount.archive.open(entry);
}

/// One season's archives mounted in the game's search order.
class GameVfs {
  GameVfs._(this.sets, this.mounts, this.missingArchives, this.unmountedArchives, this._index);

  static GameVfs mount(GameInstall install, {Set<String>? enabledSets}) {
    final sets = dedupeSets([
      for (final p in install.resdescPaths())
        ...readResdesc(File(p).readAsBytesSync(), install.cipher, descriptor: baseName(p))
    ]);
    final onDisk = {for (final p in install.archivePaths()) baseName(p).toLowerCase(): p};
    final referenced = {for (final s in sets) ...s.archives.map((a) => a.toLowerCase())};
    final order = resolveSearchOrder(sets, enabledSets: enabledSets);
    final mounts = <MountedArchive>[];
    final missing = <String>[];
    final mountedNames = <String>{};
    for (final (set, archive) in order) {
      final path = onDisk[archive.toLowerCase()];
      if (path == null) {
        missing.add(archive);
        continue;
      }
      if (!mountedNames.add(archive.toLowerCase())) continue;
      mounts.add(MountedArchive(path, set, install.openArchive(path), mounts.length));
    }
    for (final entry in onDisk.entries) {
      if (!referenced.contains(entry.key)) {
        mounts.add(MountedArchive(entry.value, null, install.openArchive(entry.value), mounts.length));
        mountedNames.add(entry.key);
      }
    }
    final unmounted = [for (final e in onDisk.entries) if (!mountedNames.contains(e.key)) baseName(e.value)];
    final index = <int, List<FileCopy>>{};
    for (final m in mounts) {
      for (final e in m.archive.entries) {
        index.putIfAbsent(e.nameCrc, () => []).add(FileCopy(m, e));
      }
    }
    return GameVfs._(sets, List.unmodifiable(mounts), missing, unmounted, index);
  }

  final List<ArchiveSet> sets;
  final List<MountedArchive> mounts;
  final List<String> missingArchives;
  final List<String> unmountedArchives;
  final Map<int, List<FileCopy>> _index;

  List<FileCopy> copies(String name) => _index[crc64OfName(name)] ?? const [];
  FileCopy? resolve(String name) => copies(name).firstOrNull;
  Iterable<List<FileCopy>> allCopies() => _index.values;

  void close() {
    for (final m in mounts) {
      m.archive.close();
    }
  }
}
```
Export `search_order.dart` and `game_vfs.dart`.

- [ ] **Step 5: Run the unit and gamedata tests, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add archive search order and GameVfs with override resolution"`

---

### Task 11: Content sniffing

**Files:**
- Create: `lib/src/sniff/sniff.dart`
- Test: `test/sniff/sniff_test.dart`, `test/sniff/sniff_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Produces:
  - `String sniff(Uint8List head)`, where `head` is the first ≤64 bytes. It returns one of:
    - `empty`
    - `meta:MSV5|MSV6|MSV4|MBIN|MTRE|MBES|MCOM`
    - `fsb5:<codec>`
    - `fmod-bank`, `riff:<form>`
    - `lua:LEn|LEo|bytecode`
    - `ttarch2:NCTT|ZCTT|ECTT`
    - `t3fxpreloadpack`, `sfk`, `xml`, `text`, `unknown`
  - `const sniffHeadLength = 64`

FSB5 codec names (index = mode at offset 24): none, pcm8, pcm16, pcm24, pcm32, pcmfloat, gcadpcm, imaadpcm, vag, hevag, xma, mpeg, celt, at9, xwma, vorbis, fadpcm.

- [ ] **Step 1: Failing tests** `test/sniff/sniff_test.dart`

```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

Uint8List h(List<int> b) => Uint8List.fromList(b);
Uint8List s(String text) => Uint8List.fromList(text.codeUnits);

void main() {
  test('meta streams by reversed magic', () {
    expect(sniff(s('5VSM....')), 'meta:MSV5');
    expect(sniff(s('6VSM....')), 'meta:MSV6');
    expect(sniff(s('NIBM....')), 'meta:MBIN');
  });
  test('FSB5 with codec', () {
    final b = Uint8List(28)..setAll(0, 'FSB5'.codeUnits);
    b.buffer.asByteData().setUint32(24, 11, Endian.little);
    expect(sniff(b), 'fsb5:mpeg');
    b.buffer.asByteData().setUint32(24, 15, Endian.little);
    expect(sniff(b), 'fsb5:vorbis');
  });
  test('FMOD bank and plain RIFF', () {
    expect(sniff(s('RIFF\x10\x00\x00\x00FEV FMT ')), 'fmod-bank');
    expect(sniff(s('RIFF\x10\x00\x00\x00WAVEfmt ')), 'riff:WAVE');
  });
  test('lua forms', () {
    expect(sniff(h([0x1B, 0x4C, 0x45, 0x6E, 0])), 'lua:LEn');
    expect(sniff(h([0x1B, 0x4C, 0x45, 0x6F, 0])), 'lua:LEo');
    expect(sniff(h([0x1B, 0x4C, 0x75, 0x61, 0x52])), 'lua:bytecode');
  });
  test('nested containers and misc magics', () {
    expect(sniff(s('ZCTT....')), 'ttarch2:ZCTT');
    expect(sniff(h([0xD1, 0x0A, 0xE1, 0x87, 0])), 't3fxpreloadpack');
    expect(sniff(s('SFPK....')), 'sfk');
  });
  test('text, xml, empty, unknown', () {
    expect(sniff(s('<?xml version="1.0"?>')), 'xml');
    expect(sniff(s('hello world\r\n')), 'text');
    expect(sniff(Uint8List(0)), 'empty');
    expect(sniff(h([0, 1, 2, 3, 4, 5])), 'unknown');
  });
}
```
`test/sniff/sniff_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final (season, codec, meta) in [('s1', 'fsb5:mpeg', 'meta:MSV5'), ('s2', 'fsb5:vorbis', 'meta:MSV6')]) {
    final dir = gameDir(season);
    test('$season: voice .wav are $codec; .anm are $meta', () {
      final v = GameVfs.mount(GameInstall.open(dir!));
      var wav = 0, anm = 0;
      for (final copies in v.allCopies()) {
        final c = copies.first;
        final n = c.name.toLowerCase();
        if (wav < 200 && n.endsWith('.wav')) {
          expect(sniff(c.open().read(0, sniffHeadLength.clamp(0, c.entry.size))), codec, reason: n);
          wav++;
        } else if (anm < 200 && n.endsWith('.anm')) {
          expect(sniff(c.open().read(0, sniffHeadLength.clamp(0, c.entry.size))), meta, reason: n);
          anm++;
        }
      }
      expect(wav, 200);
      expect(anm, 200);
      v.close();
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `lib/src/sniff/sniff.dart`

```dart
import 'dart:typed_data';

/// How many leading bytes [sniff] looks at.
const sniffHeadLength = 64;

const _fsb5Codecs = [
  'none', 'pcm8', 'pcm16', 'pcm24', 'pcm32', 'pcmfloat', 'gcadpcm', 'imaadpcm', 'vag', 'hevag', 'xma', 'mpeg',
  'celt', 'at9', 'xwma', 'vorbis', 'fadpcm'
];
const _metaMagics = {'MSV5', 'MSV6', 'MSV4', 'MBIN', 'MTRE', 'MBES', 'MCOM'};

/// Identifies content from its first bytes, independent of the file extension.
/// Kinds are documented in docs/formats/metastream-and-files.md.
String sniff(Uint8List head) {
  if (head.isEmpty) return 'empty';
  String ascii(int from, int len) =>
      head.length >= from + len ? String.fromCharCodes(head.sublist(from, from + len)) : '';
  final m4 = ascii(0, 4);
  final reversed = m4.split('').reversed.join();
  if (_metaMagics.contains(reversed)) return 'meta:$reversed';
  if (m4 == 'FSB5') {
    if (head.length < 28) return 'fsb5:?';
    final mode = ByteData.sublistView(head).getUint32(24, Endian.little);
    return 'fsb5:${mode < _fsb5Codecs.length ? _fsb5Codecs[mode] : 'mode$mode'}';
  }
  if (m4 == 'RIFF' && head.length >= 12) {
    final form = ascii(8, 4);
    return form == 'FEV ' ? 'fmod-bank' : 'riff:${form.trim()}';
  }
  if (head.length >= 4 && head[0] == 0x1B && head[1] == 0x4C) {
    if (head[2] == 0x45 && head[3] == 0x6E) return 'lua:LEn';
    if (head[2] == 0x45 && head[3] == 0x6F) return 'lua:LEo';
    if (head[2] == 0x75 && head[3] == 0x61) return 'lua:bytecode';
  }
  if (m4 == 'NCTT' || m4 == 'ZCTT' || m4 == 'ECTT') return 'ttarch2:$m4';
  if (head.length >= 4 && head[0] == 0xD1 && head[1] == 0x0A && head[2] == 0xE1 && head[3] == 0x87) {
    return 't3fxpreloadpack';
  }
  if (m4 == 'SFPK') return 'sfk';
  var printable = true;
  for (final c in head) {
    if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
      printable = false;
      break;
    }
  }
  if (printable) {
    final t = String.fromCharCodes(head).trimLeft();
    return t.startsWith('<?xml') || t.startsWith('<') ? 'xml' : 'text';
  }
  return 'unknown';
}
```
Export it.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add content sniffing (meta, FSB5 codec, FMOD bank, Lua, containers)"`

---

### Task 12: Meta headers and the RTTI-derived symbol table

**Files:**
- Create: `lib/src/meta/meta_header.dart`, `lib/src/meta/symbols.dart`
- Test: `test/meta/meta_header_test.dart`, `test/meta/symbols_test.dart`, `test/meta/symbols_gamedata_test.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `ByteSource`, `ByteReader`, `crc64OfName`, `TelltaleFormatError`.
- Produces:
  - `class MetaClassRef { int typeCrc; int versionCrc; }`
  - `class MetaHeader`:
    - `String version` ('MSV5'/'MSV6')
    - `int defaultSize, debugSize, asyncSize` (bit 31 masked off)
    - `List<bool> compressed` (3 entries), `List<MetaClassRef> classes`
    - `int get headerSize` (20 + 12n)
  - `MetaHeader parseMetaHeader(ByteSource file)`: throws when it isn't MSV5/MSV6 or the sizes don't sum to `file.length`
  - `String? demangleRtti(String decorated)`, e.g. `.?AV?$Handle@VD3DMesh@@@@` → `class Handle<class D3DMesh>`; null if unsupported
  - `String normalizeTypeName(String undecorated)`: Telltale's internal form
  - `class SymbolTable`:
    - `void add(String name)`, `void addAll(Iterable<String>)`
    - `String? lookup(int crc)`, `int get length`
    - `static SymbolTable fromExecutable(Uint8List exe)`
    - `static const primitives`

- [ ] **Step 1: Failing tests**

`test/meta/meta_header_test.dart`:
```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

Uint8List meta(String magic, List<(int, int)> classes, int def, int dbg, int asy) {
  final b = BytesBuilder()..add(magic.split('').reversed.join().codeUnits);
  void u32(int v) => b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u64(int v) => b.add(Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little));
  u32(def);
  u32(dbg);
  u32(asy);
  u32(classes.length);
  for (final (t, v) in classes) {
    u64(t);
    u32(v);
  }
  b.add(Uint8List(def + dbg + asy));
  return b.toBytes();
}

void main() {
  test('parses MSV5 class table and sections', () {
    final h = parseMetaHeader(MemoryByteSource(meta('MSV5', [(crc64OfName('D3DMesh'), 0x1234)], 10, 2, 5)));
    expect(h.version, 'MSV5');
    expect(h.classes.single.typeCrc, crc64OfName('D3DMesh'));
    expect(h.classes.single.versionCrc, 0x1234);
    expect((h.defaultSize, h.debugSize, h.asyncSize), (10, 2, 5));
    expect(h.headerSize, 32);
  });
  test('MSV6 has the same layout', () {
    expect(parseMetaHeader(MemoryByteSource(meta('MSV6', [], 0, 0, 0))).version, 'MSV6');
  });
  test('sizes not summing to file length is a format error', () {
    final bytes = meta('MSV5', [], 10, 0, 0);
    expect(() => parseMetaHeader(MemoryByteSource(Uint8List.sublistView(bytes, 0, bytes.length - 1))),
        throwsA(isA<TelltaleFormatError>()));
  });
  test('other versions are a format error', () {
    expect(() => parseMetaHeader(MemoryByteSource(meta('MBIN', [], 0, 0, 0))), throwsA(isA<TelltaleFormatError>()));
  });
}
```
`test/meta/symbols_test.dart`:
```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  group('demangleRtti', () {
    final cases = {
      '.?AVD3DMesh@@': 'class D3DMesh',
      '.?AUT3MeshBatch@@': 'struct T3MeshBatch',
      '.?AV?\$Handle@VD3DMesh@@@@': 'class Handle<class D3DMesh>',
      '.?AV?\$DCArray@H@@': 'class DCArray<int>',
      '.?AVSample@?\$KeyframedValue@M@@': 'class KeyframedValue<float>::Sample',
      '.?AW4Mode@Foo@@': 'enum Foo::Mode',
      '.?AV?\$SArray@H\$02@@': 'class SArray<int,3>',
      '.?AV?\$Map@VString@@V1@U?\$less@VString@@@std@@@@':
          'class Map<class String,class String,struct std::less<class String>>',
      '.?AV?\$DCArray@_N@@': 'class DCArray<bool>',
      '.?AV?\$DCArray@PEAVFoo@@@@': 'class DCArray<class Foo *>',
    };
    cases.forEach((input, expected) => test(input, () => expect(demangleRtti(input), expected)));
    test('unsupported returns null', () => expect(demangleRtti('.?AV?\$X@\$\$A6AXXZ@@'), isNull));
  });

  test('normalizeTypeName', () {
    expect(normalizeTypeName('class Handle<class D3DMesh>'), 'Handle<D3DMesh>');
    expect(normalizeTypeName('class Map<class String,class String,struct std::less<class String>>'),
        'Map<String,String,less<String>>');
    expect(normalizeTypeName('unsigned __int64'), 'unsigned__int64');
  });

  test('fromExecutable harvests RTTI names and plain strings', () {
    final exe = Uint8List.fromList([
      ...'xx.?AV?\$Handle@VD3DMesh@@@@'.codeUnits, 0,
      ...'..PropertySet'.codeUnits, 0,
    ]);
    final t = SymbolTable.fromExecutable(exe);
    expect(t.lookup(crc64OfName('Handle<D3DMesh>')), 'Handle<D3DMesh>');
    expect(t.lookup(crc64OfName('PropertySet')), 'PropertySet');
    expect(t.lookup(crc64OfName('int')), 'int');
  });
}
```
`test/meta/symbols_gamedata_test.dart`:
```dart
@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: symbol table from the exe resolves class tables of sampled meta files', () {
      final inst = GameInstall.open(dir!);
      final symbols = SymbolTable.fromExecutable(inst.readExecutable());
      final v = GameVfs.mount(inst);
      final unresolved = <int>{}, seen = <int>{};
      var files = 0;
      for (final copies in v.allCopies()) {
        if (files >= 3000) break;
        final c = copies.first;
        final head = c.open().read(0, sniffHeadLength.clamp(0, c.entry.size));
        if (!sniff(head).startsWith('meta:MSV')) continue;
        files++;
        for (final ref in parseMetaHeader(c.open()).classes) {
          if (seen.add(ref.typeCrc) && symbols.lookup(ref.typeCrc) == null) unresolved.add(ref.typeCrc);
        }
      }
      print('$season: ${seen.length} class hashes, ${unresolved.length} unresolved: '
          '${unresolved.map(hex64).take(20).toList()}');
      expect(unresolved.length, lessThanOrEqualTo(seen.length ~/ 50)); // ≥ 98% resolved
      v.close();
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`lib/src/meta/meta_header.dart`:
```dart
import '../errors.dart';
import '../io/byte_source.dart';

class MetaClassRef {
  const MetaClassRef(this.typeCrc, this.versionCrc);
  final int typeCrc;
  final int versionCrc;
}

/// MSV5/MSV6 header + class table (docs/formats/metastream-and-files.md). Bodies are not parsed here.
class MetaHeader {
  const MetaHeader(this.version, this.defaultSize, this.debugSize, this.asyncSize, this.compressed, this.classes);
  final String version;
  final int defaultSize, debugSize, asyncSize;
  final List<bool> compressed;
  final List<MetaClassRef> classes;
  int get headerSize => 20 + 12 * classes.length;
}

MetaHeader parseMetaHeader(ByteSource file) {
  final src = file.name;
  if (file.length < 20) throw TelltaleFormatError('meta header truncated', source: src, offset: 0);
  final r = ByteReader(file.read(0, 20), source: src);
  final version = String.fromCharCodes(r.bytes(4)).split('').reversed.join();
  if (version != 'MSV5' && version != 'MSV6') {
    throw TelltaleFormatError('unsupported meta stream version "$version"', source: src, offset: 0);
  }
  final raw = [r.u32(), r.u32(), r.u32()];
  final sizes = [for (final s in raw) s & 0x7FFFFFFF];
  final n = r.u32();
  if (20 + 12 * n > file.length) throw TelltaleFormatError('class table ($n) runs past end', source: src, offset: 16);
  final t = ByteReader(file.read(20, 12 * n), source: src, baseOffset: 20);
  final classes = [for (var i = 0; i < n; i++) MetaClassRef(t.u64(), t.u32())];
  final total = 20 + 12 * n + sizes[0] + sizes[1] + sizes[2];
  if (total != file.length) {
    throw TelltaleFormatError('meta sections sum to $total, file is ${file.length}', source: src, offset: 4);
  }
  return MetaHeader(version, sizes[0], sizes[1], sizes[2], [for (final s in raw) s & 0x80000000 != 0], classes);
}
```
`lib/src/meta/symbols.dart`:
```dart
import 'dart:typed_data';

import '../hash/crc64.dart';

const _prim = {
  'C': 'signed char', 'D': 'char', 'E': 'unsigned char', 'F': 'short', 'G': 'unsigned short', 'H': 'int',
  'I': 'unsigned int', 'J': 'long', 'K': 'unsigned long', 'M': 'float', 'N': 'double', 'O': 'long double',
  'X': 'void',
};
const _prim2 = {'N': 'bool', 'J': '__int64', 'K': 'unsigned __int64', 'W': 'wchar_t'};

class _Unsupported implements Exception {}

/// Demangles an MSVC RTTI type descriptor name (`.?AV…@@`, `.?AU…@@`, `.?AW4…@@`) to the
/// `typeid().name()` form. Supports classes/structs/enums, nested names, templates with
/// type and integer arguments, primitives, pointers and name back-references. Returns
/// null for anything else.
String? demangleRtti(String decorated) {
  if (!decorated.startsWith('.?A') || decorated.length < 6) return null;
  try {
    final d = _Demangler(decorated, 4);
    final kind = decorated[3];
    if (kind == 'W') d.take();
    final q = d.qualifiedName();
    final prefix = switch (kind) { 'V' => 'class ', 'U' => 'struct ', 'W' => 'enum ', _ => throw _Unsupported() };
    return '$prefix$q';
  } on _Unsupported {
    return null;
  } on RangeError {
    return null;
  }
}

class _Demangler {
  _Demangler(this.t, this.i);
  final String t;
  int i;
  List<String> names = [];

  String peek() => i < t.length ? t[i] : '';
  String take() => t[i++];

  int number() {
    var neg = false;
    if (peek() == '?') {
      take();
      neg = true;
    }
    final c = take();
    int v;
    if (RegExp(r'\d').hasMatch(c)) {
      v = int.parse(c) + 1;
    } else {
      v = 0;
      var ch = c;
      while (ch != '@') {
        final code = ch.codeUnitAt(0) - 0x41;
        if (code < 0 || code > 15) throw _Unsupported();
        v = v * 16 + code;
        ch = take();
      }
    }
    return neg ? -v : v;
  }

  String simpleName() {
    final c = peek();
    if (RegExp(r'\d').hasMatch(c)) {
      take();
      final idx = int.parse(c);
      if (idx >= names.length) throw _Unsupported();
      return names[idx];
    }
    if (c == '?' && i + 1 < t.length && t[i + 1] == r'$') {
      i += 2;
      final saved = names;
      names = [];
      final end = t.indexOf('@', i);
      if (end < 0) throw _Unsupported();
      final base = t.substring(i, end);
      i = end + 1;
      names.add(base);
      final args = <String>[];
      while (peek() != '@') {
        if (peek() == '') throw _Unsupported();
        args.add(templateArg());
      }
      take();
      names = saved;
      final full = '$base<${args.join(',')}>';
      names.add(full);
      return full;
    }
    if (c == '?') throw _Unsupported();
    final end = t.indexOf('@', i);
    if (end < 0) throw _Unsupported();
    final n = t.substring(i, end);
    i = end + 1;
    names.add(n);
    return n;
  }

  String qualifiedName() {
    final parts = <String>[];
    while (peek() != '@') {
      if (peek() == '') throw _Unsupported();
      parts.add(simpleName());
    }
    take();
    return parts.reversed.join('::');
  }

  String templateArg() {
    if (peek() == r'$') {
      take();
      final k = take();
      if (k == '0') return number().toString();
      throw _Unsupported();
    }
    return type();
  }

  String type() {
    final c = take();
    if (_prim.containsKey(c)) return _prim[c]!;
    if (c == '_') return _prim2[take()] ?? (throw _Unsupported());
    if (c == 'V') return 'class ${qualifiedName()}';
    if (c == 'U') return 'struct ${qualifiedName()}';
    if (c == 'W') {
      take();
      return 'enum ${qualifiedName()}';
    }
    if (c == 'P' || c == 'Q') {
      if (peek() == 'E') take();
      take(); // cv qualifier of the pointee
      return '${type()} *${c == 'Q' ? ' const' : ''}';
    }
    if (c == 'A') {
      if (peek() == 'E') take();
      take();
      return '${type()} &';
    }
    throw _Unsupported();
  }
}

final _basicString = RegExp(r'basic_string<char,char_traits<char>,[A-Za-z]*[Aa]llocator<char>>');

/// Telltale's internal type-name form: drop `class `/`struct `/`enum `/`std::`, spaces,
/// and spell std::string as `String` (docs/formats/metastream-and-files.md).
String normalizeTypeName(String undecorated) {
  var s = undecorated;
  for (final p in const ['class ', 'struct ', 'enum ', 'std::']) {
    s = s.replaceAll(p, '');
  }
  s = s.replaceAll(' ', '');
  return s.replaceAll(_basicString, 'String');
}

/// CRC64 → type name, built from the game's own executable.
class SymbolTable {
  final Map<int, String> _names = {};

  static const primitives = [
    'int', 'float', 'bool', 'long', 'short', 'char', 'double', 'unsignedint', 'unsigned__int64', '__int64',
    'unsignedshort', 'unsignedchar', 'unsignedlong', 'signedchar', 'wchar_t', 'String', 'Symbol', 'Flags',
  ];

  void add(String name) => _names.putIfAbsent(crc64OfName(name), () => name);
  void addAll(Iterable<String> names) => names.forEach(add);
  String? lookup(int crc) => _names[crc];
  int get length => _names.length;

  static final _rtti = RegExp(r'\.\?A[VUW][\x21-\x7e]+?@@(?=\x00)');
  static final _ident = RegExp(r'[A-Za-z_][A-Za-z0-9_:<>,\* ]{2,200}');

  static SymbolTable fromExecutable(Uint8List exe) {
    final text = String.fromCharCodes(exe.map((b) => b == 0 ? 0 : (b < 0x80 ? b : 0x7F)));
    final t = SymbolTable()..addAll(primitives);
    for (final m in _rtti.allMatches(text)) {
      final d = demangleRtti(m[0]!);
      if (d != null) t.add(normalizeTypeName(d));
    }
    for (final m in _ident.allMatches(text)) {
      t.add(m[0]!);
    }
    return t;
  }
}
```
Export both files.

- [ ] **Step 4: Run all tests, expect PASS.** If the gamedata coverage is below 98%, print the unresolved hashes and extend `demangleRtti` (e.g. more argument kinds) until it reaches 98%. Never hand-add names copied from community lists.
- [ ] **Step 5: Gates and commit:** `git commit -m "Add meta header parsing and exe-derived RTTI symbol table"`

---

### Task 13: CLI scaffold and `info`, `ls`, `cat`, `extract`

**Files:**
- Create: `tools/mcsm/{pubspec.yaml,analysis_options.yaml,bin/mcsm.dart,lib/mcsm_tool.dart,lib/src/util.dart,lib/src/commands/info_command.dart,lib/src/commands/ls_command.dart,lib/src/commands/cat_command.dart,lib/src/commands/extract_command.dart}`
- Test: `tools/mcsm/test/util_test.dart`, `tools/mcsm/test/commands_test.dart`
- Modify: root `pubspec.yaml` (add `tools/mcsm` to `workspace`)

**Interfaces:**
- Consumes: `GameInstall`, `GameVfs`, `decodeLua`, `sniff`, `ContainerKind`, `containerKindOf`, `FileByteSource`, `buildFakeInstall`, `resdescSource`.
- Produces:
  - `CommandRunner<int> buildRunner({required StringSink out, required void Function(List<int>) writeBytes})`
  - `RegExp globToRegExp(String glob)`
  - `Future<List<R>> runPool<T, R>(List<T> items, int jobs, Future<R> Function(T) task)`
  - `String? defaultOutDir()` (from `$MCSM_DATA`)
  - `String safeFileName(String name)`

- [ ] **Step 1: Scaffold**

`tools/mcsm/pubspec.yaml`:
```yaml
name: mcsm_tool
description: Command-line tools for the MCSM port (inspect, verify, catalog Telltale data).
publish_to: none
environment:
  sdk: ^3.10.0
resolution: workspace
executables:
  mcsm: mcsm
dependencies:
  telltale:
    path: ../../packages/telltale
```
Add `- tools/mcsm` to the root `workspace:`. Run `cd tools/mcsm && dart pub add args && dart pub add --dev test lints`. Copy `analysis_options.yaml` into it.

- [ ] **Step 2: Failing tests**

`tools/mcsm/test/util_test.dart`:
```dart
import 'package:mcsm_tool/src/util.dart';
import 'package:test/test.dart';

void main() {
  test('globToRegExp', () {
    final r = globToRegExp('*.D3DTX');
    expect(r.hasMatch('obj_x.d3dtx'), isTrue);
    expect(r.hasMatch('obj_x.d3dtx.bak'), isFalse);
    expect(globToRegExp('a?c.lua').hasMatch('abc.lua'), isTrue);
    expect(globToRegExp('a.b').hasMatch('axb'), isFalse);
  });
  test('safeFileName replaces exFAT-invalid characters', () {
    expect(safeFileName('a:b*c?.txt'), 'a_b_c_.txt');
    expect(safeFileName('fine.prop'), 'fine.prop');
  });
  test('runPool preserves order and runs everything', () async {
    final out = await runPool([3, 1, 2], 2, (int x) async {
      await Future<void>.delayed(Duration(milliseconds: x));
      return x * 10;
    });
    expect(out, [30, 10, 20]);
  });
}
```
`tools/mcsm/test/commands_test.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  late StringBuffer out;
  late BytesBuilder bytes;
  Future<int?> run(List<String> args) => buildRunner(out: out, writeBytes: bytes.add).run(args);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cli');
    out = StringBuffer();
    bytes = BytesBuilder();
    buildFakeInstall('${dir.path}/game', archives: {
      'base.ttarch2': {'a.prop': b('base-a'), 'x.d3dtx': b('tex')},
      'patch.ttarch2': {'a.prop': b('patch-a')},
    }, resdescs: {
      '_resdesc_50_Base.lua': resdescSource(name: 'Base', priority: 0, mode: 'constant', archives: ['base.ttarch2']),
      '_resdesc_50_Patch.lua': resdescSource(name: 'Patch', priority: 5, mode: 'constant', archives: ['patch.ttarch2']),
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('info summarises the install', () async {
    expect(await run(['info', '${dir.path}/game']), 0);
    expect(out.toString(), contains('season: s1'));
    expect(out.toString(), contains('archives: 2'));
    expect(out.toString(), contains('sets: 2'));
  });

  test('ls lists winners, filtered by glob, with --long details', () async {
    await run(['ls', '${dir.path}/game', '--glob', '*.prop', '--long']);
    expect(out.toString().trim().split('\n'), [contains('a.prop')]);
    expect(out.toString(), contains('patch.ttarch2'));
  });

  test('cat writes the winning bytes', () async {
    expect(await run(['cat', '${dir.path}/game', 'A.PROP']), 0);
    expect(String.fromCharCodes(bytes.toBytes()), 'patch-a');
  });

  test('cat of a missing file exits 1', () async {
    expect(await run(['cat', '${dir.path}/game', 'nope.prop']), 1);
  });

  test('extract writes winners (or all copies) under --out', () async {
    await run(['extract', '${dir.path}/game', '--out', '${dir.path}/out']);
    expect(File('${dir.path}/out/a.prop').readAsStringSync(), 'patch-a');
    expect(File('${dir.path}/out/x.d3dtx').readAsStringSync(), 'tex');
    await run(['extract', '${dir.path}/game', '--out', '${dir.path}/all', '--all-copies']);
    expect(File('${dir.path}/all/base.ttarch2/a.prop').readAsStringSync(), 'base-a');
    expect(File('${dir.path}/all/patch.ttarch2/a.prop').readAsStringSync(), 'patch-a');
  });
}
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement**

`tools/mcsm/lib/src/util.dart`:
```dart
import 'dart:io';

RegExp globToRegExp(String glob) {
  final b = StringBuffer('^');
  for (final ch in glob.split('')) {
    b.write(switch (ch) { '*' => '.*', '?' => '.', _ => RegExp.escape(ch) });
  }
  b.write(r'$');
  return RegExp(b.toString(), caseSensitive: false);
}

/// Runs [task] over [items] with at most [jobs] in flight; results keep input order.
Future<List<R>> runPool<T, R>(List<T> items, int jobs, Future<R> Function(T) task) async {
  final results = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      results[i] = await task(items[i]);
    }
  }

  await Future.wait([for (var j = 0; j < jobs; j++) worker()]);
  return results.cast<R>();
}

String? defaultOutDir() => Platform.environment['MCSM_DATA'];

/// exFAT forbids these in file names.
String safeFileName(String name) => name.replaceAll(RegExp(r'[\x00-\x1f"*/:<>?\\|]'), '_');
```
`tools/mcsm/lib/mcsm_tool.dart`:
```dart
import 'package:args/command_runner.dart';

import 'src/commands/cat_command.dart';
import 'src/commands/extract_command.dart';
import 'src/commands/info_command.dart';
import 'src/commands/ls_command.dart';

CommandRunner<int> buildRunner({required StringSink out, required void Function(List<int>) writeBytes}) =>
    CommandRunner<int>('mcsm', 'Inspect, verify and catalog Minecraft: Story Mode (Telltale) data.')
      ..addCommand(InfoCommand(out))
      ..addCommand(LsCommand(out))
      ..addCommand(CatCommand(out, writeBytes))
      ..addCommand(ExtractCommand(out));
```
`tools/mcsm/bin/mcsm.dart`:
```dart
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  try {
    exitCode = await buildRunner(out: stdout, writeBytes: stdout.add).run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  } on TelltaleFormatError catch (e) {
    stderr.writeln(e);
    exitCode = 65;
  } on ArgumentError catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  }
  await stdout.flush();
}
```
`tools/mcsm/lib/src/commands/info_command.dart`:
```dart
import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

/// Shared helper: the positional install-dir argument.
String installArg(Command<int> c) {
  final rest = c.argResults!.rest;
  if (rest.isEmpty) throw UsageException('missing <install-dir>', c.usage);
  return rest.first;
}

class InfoCommand extends Command<int> {
  InfoCommand(this.out);
  final StringSink out;
  @override
  final name = 'info';
  @override
  final description = 'Summarise an install: season, archives, sets, files.';

  @override
  Future<int> run() async {
    final inst = GameInstall.open(installArg(this));
    final kinds = <ContainerKind, int>{};
    for (final p in inst.archivePaths()) {
      final f = FileByteSource.open(p);
      kinds.update(containerKindOf(f), (n) => n + 1, ifAbsent: () => 1);
      f.close();
    }
    final v = GameVfs.mount(inst);
    var copies = 0;
    var names = 0;
    for (final c in v.allCopies()) {
      names++;
      copies += c.length;
    }
    out
      ..writeln('season: ${inst.profile.season} (${inst.profile.title})')
      ..writeln('archives: ${inst.archivePaths().length} '
          '(${kinds.entries.map((e) => '${e.key.name} ${e.value}').join(', ')})')
      ..writeln('sets: ${v.sets.length}')
      ..writeln('files: $names unique, $copies copies')
      ..writeln('unregistered archives: ${v.mounts.where((m) => m.set == null).map((m) => m.fileName).toList()}')
      ..writeln('missing archives: ${v.missingArchives}');
    v.close();
    return 0;
  }
}
```
`tools/mcsm/lib/src/commands/ls_command.dart`:
```dart
import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'info_command.dart';

class LsCommand extends Command<int> {
  LsCommand(this.out) {
    argParser
      ..addOption('glob', help: 'Filter names (case-insensitive, * and ?).')
      ..addFlag('long', abbr: 'l', help: 'Show size, archive and set.')
      ..addFlag('all-copies', help: 'List every copy, not just the winner.');
  }
  final StringSink out;
  @override
  final name = 'ls';
  @override
  final description = 'List files (winning copies by default).';

  @override
  Future<int> run() async {
    final v = GameVfs.mount(GameInstall.open(installArg(this)));
    final glob = argResults!['glob'] as String?;
    final re = glob == null ? null : globToRegExp(glob);
    final all = argResults!['all-copies'] as bool;
    final long = argResults!['long'] as bool;
    final rows = <FileCopy>[
      for (final copies in v.allCopies())
        if (re == null || re.hasMatch(copies.first.name)) ...(all ? copies : [copies.first])
    ]..sort((a, b) {
        final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return n != 0 ? n : a.mount.rank.compareTo(b.mount.rank);
      });
    for (final c in rows) {
      out.writeln(long
          ? '${c.name}\t${c.entry.size}\t${c.mount.fileName}\t${c.mount.set?.name ?? '-'}'
          : c.name);
    }
    v.close();
    return 0;
  }
}
```
`tools/mcsm/lib/src/commands/cat_command.dart`:
```dart
import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import 'info_command.dart';

class CatCommand extends Command<int> {
  CatCommand(this.out, this.writeBytes) {
    argParser.addFlag('decrypt-lua', help: 'Decrypt Telltale Lua before writing.');
  }
  final StringSink out;
  final void Function(List<int>) writeBytes;
  @override
  final name = 'cat';
  @override
  final description = 'Write one file (winning copy) to stdout.';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2) throw UsageException('usage: mcsm cat <install-dir> <name>', usage);
    final inst = GameInstall.open(installArg(this));
    final v = GameVfs.mount(inst);
    try {
      final c = v.resolve(rest[1]);
      if (c == null) {
        out.writeln('not found: ${rest[1]}');
        return 1;
      }
      var data = c.open().read(0, c.entry.size);
      if (argResults!['decrypt-lua'] as bool && sniff(data).startsWith('lua:')) {
        data = decodeLua(data, inst.cipher, source: c.name).bytes;
      }
      writeBytes(data);
      return 0;
    } finally {
      v.close();
    }
  }
}
```
`tools/mcsm/lib/src/commands/extract_command.dart`:
```dart
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'info_command.dart';

class ExtractCommand extends Command<int> {
  ExtractCommand(this.out) {
    argParser
      ..addOption('out', help: 'Output directory (default: \$MCSM_DATA/extracted/<season>).')
      ..addOption('glob', help: 'Only names matching this glob.')
      ..addFlag('all-copies', help: 'Write every copy under <out>/<archive>/<name>.')
      ..addFlag('decrypt-lua', help: 'Decrypt Telltale Lua.');
  }
  final StringSink out;
  @override
  final name = 'extract';
  @override
  final description = 'Extract files to disk (winners by default).';

  @override
  Future<int> run() async {
    final inst = GameInstall.open(installArg(this));
    final base = argResults!['out'] as String? ??
        (defaultOutDir() == null ? null : '${defaultOutDir()}/extracted/${inst.profile.season}');
    if (base == null) throw UsageException('--out is required when \$MCSM_DATA is not set', usage);
    final glob = argResults!['glob'] as String?;
    final re = glob == null ? null : globToRegExp(glob);
    final all = argResults!['all-copies'] as bool;
    final decrypt = argResults!['decrypt-lua'] as bool;
    final v = GameVfs.mount(inst);
    var written = 0, renamed = 0;
    for (final copies in v.allCopies()) {
      if (re != null && !re.hasMatch(copies.first.name)) continue;
      for (final c in all ? copies : [copies.first]) {
        final safe = safeFileName(c.name);
        if (safe != c.name) renamed++;
        final path = all ? '$base/${c.mount.fileName}/$safe' : '$base/$safe';
        var data = c.open().read(0, c.entry.size);
        if (decrypt && sniff(data).startsWith('lua:')) data = decodeLua(data, inst.cipher, source: c.name).bytes;
        File(path)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(data);
        written++;
      }
    }
    v.close();
    out.writeln('extracted $written files to $base${renamed > 0 ? ' ($renamed names sanitised)' : ''}');
    return 0;
  }
}
```

- [ ] **Step 5: Run `dart test` in `tools/mcsm`, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add mcsm CLI with info, ls, cat and extract"`

---

### Task 14: `mcsm verify`

**Files:**
- Create: `tools/mcsm/lib/src/verify.dart`, `tools/mcsm/lib/src/commands/verify_command.dart`
- Test: `tools/mcsm/test/verify_test.dart`
- Modify: `tools/mcsm/lib/mcsm_tool.dart`

**Interfaces:**
- Consumes: everything in `telltale`; `runPool`.
- Produces:
  - `class ArchiveReport { String archive; String kind; int chunks; int entries; List<String> problems; Map<String,int> kinds; bool get ok; }`
  - `ArchiveReport verifyArchiveAt(String installDir, String archivePath)`
  - `List<String> verifyLooseLua(String installDir)`
  - `VerifyCommand` (`--jobs`)

Checks per archive:
1. `verifyAllChunks()`.
2. `checkIntegrity()`.
3. For each entry, in data-offset order: sniff it. For `lua:*`, run `decodeLua` (and `LuaChunk.parse` if it's bytecode). For `meta:MSV5/6`, run `parseMetaHeader`. For a nested `ttarch2:*`, run `openContainer(...).verifyAllChunks()`.

Loose files: every `Archives/*.lua` decodes, and every resdesc parses.

- [ ] **Step 1: Failing test** `tools/mcsm/test/verify_test.dart`

```dart
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/verify.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('verify');
    buildFakeInstall('${dir.path}/game', archives: {
      'good.ttarch2': {'a.prop': b('fine'), 'm.anm': Uint8List.fromList([0x35, 0x56, 0x53, 0x4D, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])},
      'bad.ttarch2': {'broken.anm': Uint8List.fromList([0x35, 0x56, 0x53, 0x4D, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])},
    }, resdescs: {
      '_resdesc_50_All.lua': resdescSource(name: 'All', priority: 0, mode: 'constant', archives: ['good.ttarch2', 'bad.ttarch2']),
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('good archive passes; corrupt meta entry is reported', () {
    final good = verifyArchiveAt('${dir.path}/game', '${dir.path}/game/Archives/good.ttarch2');
    expect(good.ok, isTrue, reason: good.problems.join('\n'));
    expect(good.kinds['meta:MSV5'], 1);
    final bad = verifyArchiveAt('${dir.path}/game', '${dir.path}/game/Archives/bad.ttarch2');
    expect(bad.problems.single, contains('broken.anm'));
  });

  test('verify reports a corrupt entry and exits 1', () async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run(['verify', '${dir.path}/game', '--jobs', '2']);
    expect(code, 1);
    expect(out.toString(), contains('FAIL'));
    expect(out.toString(), contains('bad.ttarch2'));
    expect(out.toString(), contains('PASS'));
  });
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement**

`tools/mcsm/lib/src/verify.dart`:
```dart
import 'dart:io';

import 'package:telltale/telltale.dart';

class ArchiveReport {
  ArchiveReport(this.archive, this.kind, this.chunks, this.entries, this.problems, this.kinds);
  final String archive, kind;
  final int chunks, entries;
  final List<String> problems;
  final Map<String, int> kinds;
  bool get ok => problems.isEmpty;
}

/// Full self-check of one archive (runs inside an isolate; returns plain data).
ArchiveReport verifyArchiveAt(String installDir, String archivePath) {
  final inst = GameInstall.open(installDir);
  final problems = <String>[];
  final kinds = <String, int>{};
  var kind = '?', chunks = 0, entries = 0;
  ContainerStream? c;
  try {
    c = openContainer(FileByteSource.open(archivePath), decrypt: inst.cipher.decrypt);
    kind = c.kind.name;
    chunks = c.chunkCount;
    c.verifyAllChunks();
    final a = Tta4Archive.parse(c);
    entries = a.entries.length;
    problems.addAll(a.checkIntegrity());
    final byOffset = [...a.entries]..sort((x, y) => x.offset.compareTo(y.offset));
    for (final e in byOffset) {
      try {
        final src = a.open(e);
        final k = sniff(src.read(0, e.size < sniffHeadLength ? e.size : sniffHeadLength));
        kinds.update(k, (n) => n + 1, ifAbsent: () => 1);
        if (k.startsWith('lua:')) {
          final d = decodeLua(src.read(0, e.size), inst.cipher, source: e.name);
          if (d.form == LuaForm.bytecode) LuaChunk.parse(d.bytes, source: e.name);
        } else if (k == 'meta:MSV5' || k == 'meta:MSV6') {
          parseMetaHeader(src);
        } else if (k.startsWith('ttarch2:')) {
          openContainer(src, decrypt: inst.cipher.decrypt).verifyAllChunks();
        }
      } on TelltaleFormatError catch (err) {
        problems.add('${e.name}: ${err.message}');
      }
    }
  } on TelltaleFormatError catch (err) {
    problems.add(err.toString());
  } finally {
    c?.close();
  }
  return ArchiveReport(baseName(archivePath), kind, chunks, entries, problems, kinds);
}

/// Loose `Archives/*.lua`: every file decodes, every resource descriptor parses.
List<String> verifyLooseLua(String installDir) {
  final inst = GameInstall.open(installDir);
  final problems = <String>[];
  for (final p in inst.luaPaths()) {
    try {
      final bytes = File(p).readAsBytesSync();
      decodeLua(bytes, inst.cipher, source: baseName(p));
      if (baseName(p).toLowerCase().startsWith('_resdesc_')) {
        readResdesc(bytes, inst.cipher, descriptor: baseName(p));
      }
    } on TelltaleFormatError catch (e) {
      problems.add('${baseName(p)}: ${e.message}');
    }
  }
  return problems;
}
```
`tools/mcsm/lib/src/commands/verify_command.dart`:
```dart
import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import '../verify.dart';
import 'info_command.dart';

class VerifyCommand extends Command<int> {
  VerifyCommand(this.out) {
    argParser.addOption('jobs', abbr: 'j', help: 'Parallel isolates.', defaultsTo: '${Platform.numberOfProcessors}');
  }
  final StringSink out;
  @override
  final name = 'verify';
  @override
  final description = 'Self-check every archive and Lua file of an install; exit 1 on any problem.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final inst = GameInstall.open(dir);
    final jobs = int.parse(argResults!['jobs'] as String);
    final archives = inst.archivePaths();
    var done = 0;
    final reports = await runPool(archives, jobs, (String p) async {
      final r = await Isolate.run(() => verifyArchiveAt(dir, p));
      stderr.write('\r${++done}/${archives.length} ${r.archive}'.padRight(80));
      return r;
    });
    stderr.writeln();
    final loose = await Isolate.run(() => verifyLooseLua(dir));
    var failed = 0;
    for (final r in reports) {
      out.writeln('${r.ok ? 'PASS' : 'FAIL'}  ${r.archive}  ${r.kind}  chunks=${r.chunks}  entries=${r.entries}');
      for (final p in r.problems.take(20)) {
        out.writeln('      $p');
      }
      if (r.problems.length > 20) out.writeln('      … ${r.problems.length - 20} more');
      if (!r.ok) failed++;
    }
    out.writeln('${loose.isEmpty ? 'PASS' : 'FAIL'}  loose lua (${inst.luaPaths().length} files)');
    for (final p in loose) {
      out.writeln('      $p');
    }
    final entries = reports.fold<int>(0, (n, r) => n + r.entries);
    out.writeln('${inst.profile.season}: ${archives.length} archives, $entries entries, '
        '${failed + (loose.isEmpty ? 0 : 1)} failures');
    return failed == 0 && loose.isEmpty ? 0 : 1;
  }
}
```
Register it in `buildRunner`: `..addCommand(VerifyCommand(out))`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add mcsm verify with per-archive isolate fan-out"`

---

### Task 15: `mcsm catalog`

**Files:**
- Create: `tools/mcsm/lib/src/catalog.dart`, `tools/mcsm/lib/src/commands/catalog_command.dart`
- Test: `tools/mcsm/test/catalog_test.dart`
- Modify: `tools/mcsm/lib/mcsm_tool.dart`

**Interfaces:**
- Consumes: `GameInstall`, `GameVfs`, `sniff`, `parseMetaHeader`, `SymbolTable`, `hex64`, `runPool`.
- Produces:
  - `class ScannedFile { String name; int size; int crc; int preload; String kind; List<(int,int)> classes; String? error; }`
  - `List<ScannedFile> scanArchiveAt(String installDir, String archivePath)`
  - `Future<CatalogResult> buildCatalog(String installDir, {int jobs})`, where `CatalogResult` has `List<Map<String,Object?>> records` and `Map<String,Object?> summary`
  - `String summaryMarkdown(Map<String,Object?> summary)`
  - `CatalogCommand` (`--out`, `--jobs`), which writes `<out>/catalog/<season>/{files.jsonl,summary.json,summary.md}`

Record fields:
- `name`, `ext`, `archive`, `set`
- `rank`: search-order index; null when the archive isn't mounted
- `winner`, `size`, `crc64` (hex), `preload`, `kind`
- `classes`: `[{type, typeCrc, versionCrc}]` with `type` null if unresolved
- `error`

Sorted by `(name.toLowerCase(), rank ?? 1<<30, archive)`.

The summary holds:
- season, title, archive counts by container kind, set list, `unregisteredArchives`, `missingArchives`, `unmountedArchives`
- `byExt` / `byKind` / `byRootClass`: `{count, bytes, winners}`
- `typeVersions`: type name (or hex) → sorted list of version CRCs (hex)
- `unresolvedTypes`: hex → count
- `shadowing`: `{namesWithCopies, namesWhereSizesDiffer}`
- `errors`: list

- [ ] **Step 1: Failing test** `tools/mcsm/test/catalog_test.dart`

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/catalog.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);
Uint8List meta(int typeCrc) {
  final d = ByteData(32);
  'MSV5'.split('').reversed.toList().asMap().forEach((i, c) => d.setUint8(i, c.codeUnitAt(0)));
  d.setUint32(16, 1, Endian.little);
  d.setUint64(20, typeCrc, Endian.little);
  d.setUint32(28, 0xABCD, Endian.little);
  return d.buffer.asUint8List();
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('cat');
    final inst = buildFakeInstall('${dir.path}/game', archives: {
      'base.ttarch2': {'a.prop': b('base-a'), 'm.anm': meta(crc64OfName('Animation')), 'bad.anm': b('5VSM')},
      'patch.ttarch2': {'a.prop': b('patch-aa')},
    }, resdescs: {
      '_resdesc_50_Base.lua': resdescSource(name: 'Base', priority: 0, mode: 'constant', archives: ['base.ttarch2']),
      '_resdesc_50_Patch.lua': resdescSource(name: 'Patch', priority: 5, mode: 'constant', archives: ['patch.ttarch2']),
    });
    // The exe is the symbol source: give it the type name.
    File('${inst.dir}/GameApp.exe').writeAsBytesSync([0, ...'Animation'.codeUnits, 0]);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('records: winners, shadowing, classes resolved from the exe', () async {
    final r = await buildCatalog('${dir.path}/game', jobs: 2);
    final a = r.records.where((x) => x['name'] == 'a.prop').toList();
    expect(a.map((x) => (x['archive'], x['winner'])), [('patch.ttarch2', true), ('base.ttarch2', false)]);
    final m = r.records.singleWhere((x) => x['name'] == 'm.anm');
    expect(m['kind'], 'meta:MSV5');
    expect((m['classes'] as List).single, {'type': 'Animation', 'typeCrc': hex64(crc64OfName('Animation')), 'versionCrc': '0000abcd'});
    expect((r.summary['shadowing'] as Map)['namesWhereSizesDiffer'], 1);
  });

  test('bad file recorded, run continues', () async {
    final r = await buildCatalog('${dir.path}/game', jobs: 1);
    final bad = r.records.singleWhere((x) => x['name'] == 'bad.anm');
    expect(bad['error'], isNotNull);
    expect(r.records.length, 4);
    expect(r.summary['errors'], hasLength(1));
  });

  test('catalog command writes deterministic files', () async {
    Future<String> runOnce(String outDir) async {
      await buildRunner(out: StringBuffer(), writeBytes: (_) {})
          .run(['catalog', '${dir.path}/game', '--out', outDir, '--jobs', '2']);
      return File('$outDir/catalog/s1/files.jsonl').readAsStringSync() +
          File('$outDir/catalog/s1/summary.json').readAsStringSync();
    }

    final first = await runOnce('${dir.path}/o1');
    expect(await runOnce('${dir.path}/o2'), first);
    expect(File('${dir.path}/o1/catalog/s1/summary.md').readAsStringSync(), contains('# Catalog: s1'));
    expect(LineSplitter.split(File('${dir.path}/o1/catalog/s1/files.jsonl').readAsStringSync()), hasLength(4));
  });
}
```

- [ ] **Step 2: Run, expect a compile failure**
- [ ] **Step 3: Implement** `tools/mcsm/lib/src/catalog.dart`

```dart
import 'dart:isolate';

import 'package:telltale/telltale.dart';

import 'util.dart';

class ScannedFile {
  ScannedFile(this.name, this.size, this.crc, this.preload, this.kind, this.classes, this.error);
  final String name;
  final int size, crc, preload;
  final String kind;
  final List<(int, int)> classes;
  final String? error;
}

/// Sniffs every entry of one archive (isolate-friendly; returns plain data).
List<ScannedFile> scanArchiveAt(String installDir, String archivePath) {
  final inst = GameInstall.open(installDir);
  final a = inst.openArchive(archivePath);
  try {
    return [
      for (final e in [...a.entries]..sort((x, y) => x.offset.compareTo(y.offset))) _scan(a, e),
    ];
  } finally {
    a.close();
  }
}

ScannedFile _scan(Tta4Archive a, Tta4Entry e) {
  var kind = '?';
  try {
    final src = a.open(e);
    kind = sniff(src.read(0, e.size < sniffHeadLength ? e.size : sniffHeadLength));
    final classes = kind == 'meta:MSV5' || kind == 'meta:MSV6'
        ? [for (final c in parseMetaHeader(src).classes) (c.typeCrc, c.versionCrc)]
        : const <(int, int)>[];
    return ScannedFile(e.name, e.size, e.nameCrc, e.preloadSize, kind, classes, null);
  } on TelltaleFormatError catch (err) {
    return ScannedFile(e.name, e.size, e.nameCrc, e.preloadSize, kind, const [], err.message);
  }
}

class CatalogResult {
  CatalogResult(this.records, this.summary);
  final List<Map<String, Object?>> records;
  final Map<String, Object?> summary;
}

String _ext(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

Future<CatalogResult> buildCatalog(String installDir, {int jobs = 4}) async {
  final inst = GameInstall.open(installDir);
  final symbols = SymbolTable.fromExecutable(inst.readExecutable());
  final vfs = GameVfs.mount(inst);
  final mountByFile = {for (final m in vfs.mounts) m.fileName.toLowerCase(): m};
  final archives = inst.archivePaths();
  final scanned = await runPool(archives, jobs, (String p) => Isolate.run(() => scanArchiveAt(installDir, p)));

  final records = <Map<String, Object?>>[];
  for (var i = 0; i < archives.length; i++) {
    final fileName = baseName(archives[i]);
    final mount = mountByFile[fileName.toLowerCase()];
    for (final f in scanned[i]) {
      final winner = mount != null && identical(vfs.resolve(f.name)?.mount, mount);
      records.add({
        'name': f.name,
        'ext': _ext(f.name),
        'archive': fileName,
        'set': mount?.set?.name,
        'rank': mount?.rank,
        'winner': winner,
        'size': f.size,
        'crc64': hex64(f.crc),
        'preload': f.preload,
        'kind': f.kind,
        if (f.classes.isNotEmpty)
          'classes': [
            for (final (t, v) in f.classes)
              {'type': symbols.lookup(t), 'typeCrc': hex64(t), 'versionCrc': v.toRadixString(16).padLeft(8, '0')}
          ],
        if (f.error != null) 'error': f.error,
      });
    }
  }
  records.sort((a, b) {
    final n = (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
    if (n != 0) return n;
    final r = ((a['rank'] as int?) ?? 1 << 30).compareTo((b['rank'] as int?) ?? 1 << 30);
    return r != 0 ? r : (a['archive'] as String).compareTo(b['archive'] as String);
  });

  final summary = _summarise(inst, vfs, records);
  vfs.close();
  return CatalogResult(records, summary);
}

Map<String, Object?> _summarise(GameInstall inst, GameVfs vfs, List<Map<String, Object?>> records) {
  Map<String, Map<String, int>> group(String Function(Map<String, Object?>) key) {
    final out = <String, Map<String, int>>{};
    for (final r in records) {
      final g = out.putIfAbsent(key(r), () => {'count': 0, 'bytes': 0, 'winners': 0});
      g['count'] = g['count']! + 1;
      g['bytes'] = g['bytes']! + (r['size'] as int);
      if (r['winner'] == true) g['winners'] = g['winners']! + 1;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  final typeVersions = <String, Set<String>>{};
  final unresolved = <String, int>{};
  for (final r in records) {
    for (final c in (r['classes'] as List?) ?? const []) {
      final m = c as Map;
      final name = (m['type'] as String?) ?? '#${m['typeCrc']}';
      typeVersions.putIfAbsent(name, () => {}).add(m['versionCrc'] as String);
      if (m['type'] == null) unresolved.update(m['typeCrc'] as String, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final sizesByName = <String, Set<int>>{};
  for (final r in records) {
    sizesByName.putIfAbsent((r['name'] as String).toLowerCase(), () => {}).add(r['size'] as int);
  }
  final copiesByName = <String, int>{};
  for (final r in records) {
    copiesByName.update((r['name'] as String).toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
  }
  return {
    'season': inst.profile.season,
    'title': inst.profile.title,
    'archives': records.map((r) => r['archive']).toSet().length,
    'files': copiesByName.length,
    'copies': records.length,
    'sets': [
      for (final s in vfs.sets)
        {
          'name': s.name,
          'mode': s.enableMode.name,
          'priority': s.priority,
          'destination': s.logicalDestination,
          'version': s.version,
          'archives': s.archives,
          'descriptor': s.descriptor,
        }
    ],
    'unregisteredArchives': [for (final m in vfs.mounts) if (m.set == null) m.fileName],
    'missingArchives': vfs.missingArchives,
    'unmountedArchives': vfs.unmountedArchives,
    'byExt': group((r) => r['ext'] as String),
    'byKind': group((r) => r['kind'] as String),
    'byRootClass': group((r) {
      final cs = r['classes'] as List?;
      if (cs == null || cs.isEmpty) return '-';
      final m = cs.first as Map;
      return (m['type'] as String?) ?? '#${m['typeCrc']}';
    }),
    'typeVersions': {
      for (final k in typeVersions.keys.toList()..sort()) k: (typeVersions[k]!.toList()..sort())
    },
    'unresolvedTypes': Map.fromEntries(unresolved.entries.toList()..sort((a, b) => a.key.compareTo(b.key))),
    'shadowing': {
      'namesWithCopies': copiesByName.values.where((n) => n > 1).length,
      'namesWhereSizesDiffer': sizesByName.values.where((s) => s.length > 1).length,
    },
    'errors': [
      for (final r in records)
        if (r['error'] != null) '${r['archive']}:${r['name']}: ${r['error']}'
    ],
  };
}

String summaryMarkdown(Map<String, Object?> s) {
  final b = StringBuffer()
    ..writeln('# Catalog: ${s['season']}')
    ..writeln()
    ..writeln('${s['title']}. ${s['archives']} archives, ${s['files']} unique files, ${s['copies']} copies.')
    ..writeln()
    ..writeln('Unregistered archives: ${s['unregisteredArchives']}  ')
    ..writeln('Missing archives: ${s['missingArchives']}  ')
    ..writeln('Unmounted archives: ${s['unmountedArchives']}')
    ..writeln();
  void table(String title, String key) {
    b
      ..writeln('## $title')
      ..writeln()
      ..writeln('| key | count | winners | MB |')
      ..writeln('|---|---:|---:|---:|');
    final m = (s[key] as Map).cast<String, Map>();
    final rows = m.entries.toList()..sort((a, b) => (b.value['count'] as int).compareTo(a.value['count'] as int));
    for (final e in rows) {
      b.writeln('| ${e.key} | ${e.value['count']} | ${e.value['winners']} | '
          '${((e.value['bytes'] as int) / 1e6).toStringAsFixed(1)} |');
    }
    b.writeln();
  }

  table('By extension', 'byExt');
  table('By content kind', 'byKind');
  table('By root class', 'byRootClass');
  final unresolved = s['unresolvedTypes'] as Map;
  final errors = s['errors'] as List;
  b
    ..writeln('## Symbols')
    ..writeln()
    ..writeln('${(s['typeVersions'] as Map).length} types seen, ${unresolved.length} unresolved hashes.')
    ..writeln()
    ..writeln('## Shadowing')
    ..writeln()
    ..writeln('${(s['shadowing'] as Map)['namesWithCopies']} names have several copies; '
        '${(s['shadowing'] as Map)['namesWhereSizesDiffer']} of them differ in size.')
    ..writeln()
    ..writeln('## Errors (${errors.length})')
    ..writeln();
  for (final e in errors.take(200)) {
    b.writeln('- $e');
  }
  return b.toString();
}
```
`tools/mcsm/lib/src/commands/catalog_command.dart`:
```dart
import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../catalog.dart';
import '../util.dart';
import 'info_command.dart';

class CatalogCommand extends Command<int> {
  CatalogCommand(this.out) {
    argParser
      ..addOption('out', help: 'Output root (default: \$MCSM_DATA).')
      ..addOption('jobs', abbr: 'j', defaultsTo: '${Platform.numberOfProcessors}');
  }
  final StringSink out;
  @override
  final name = 'catalog';
  @override
  final description = 'Write files.jsonl + summary.json/.md for an install.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final root = argResults!['out'] as String? ?? defaultOutDir();
    if (root == null) throw UsageException('--out is required when \$MCSM_DATA is not set', usage);
    final season = GameInstall.open(dir).profile.season;
    final r = await buildCatalog(dir, jobs: int.parse(argResults!['jobs'] as String));
    final target = Directory('$root/catalog/$season')..createSync(recursive: true);
    final jsonl = StringBuffer();
    for (final rec in r.records) {
      jsonl.writeln(jsonEncode(rec));
    }
    File('${target.path}/files.jsonl').writeAsStringSync(jsonl.toString());
    File('${target.path}/summary.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r.summary));
    File('${target.path}/summary.md').writeAsStringSync(summaryMarkdown(r.summary));
    out.writeln('catalog: ${r.records.length} records -> ${target.path}');
    return 0;
  }
}
```
Register it: `..addCommand(CatalogCommand(out))`.

- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add mcsm catalog (records, summary json/md, deterministic)"`

---

### Task 16: Run on the real installs, record results, final review

**Files:**
- Modify: `docs/formats/*.md` (new facts), `docs/memory/*` + `CLAUDE.md` (index), `docs/superpowers/specs/...` (status)
- Create: `docs/reports/2026-10-10-unpacker-run.md` (numbers only, no game content)

- [ ] **Step 1: Full test suite including gamedata:** `cd packages/telltale && dart test` and `cd tools/mcsm && dart test`. Expect all PASS.
- [ ] **Step 2: Verify both seasons:**
```bash
export MCSM_DATA=/Volumes/external/mcsm-data
cd tools/mcsm
dart run bin/mcsm.dart verify ../../s1 > $MCSM_DATA/verify-s1.txt; echo "exit $?"
dart run bin/mcsm.dart verify ../../s2 > $MCSM_DATA/verify-s2.txt; echo "exit $?"
```
Expect exit 0 for both (success criterion 1). On failure, debug systematically (superpowers:systematic-debugging). Fix the reader, never the check.
- [ ] **Step 3: Catalog both seasons:** `dart run bin/mcsm.dart catalog ../../s1` and the same for `../../s2`. Then check the `summary.md` files:
  - known kinds ≥ 99% (criterion 4);
  - unresolved types listed;
  - unregistered/missing archives recorded.
- [ ] **Step 4: Write `docs/reports/2026-10-10-unpacker-run.md`** with timings, counts per kind/ext/root class, unresolved type count, shadowing numbers, and any surprises. Fold new format facts into `docs/formats/` and record key outcomes in `docs/memory/` (indexed in `CLAUDE.md`).
- [ ] **Step 5: Whole-branch review** with superpowers:requesting-code-review (one fresh reviewer). Address findings with superpowers:receiving-code-review.
- [ ] **Step 6: Commit:** `git commit -m "Record unpacker run results on both seasons"`
