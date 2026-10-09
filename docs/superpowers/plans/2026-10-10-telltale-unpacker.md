# Telltale Unpacker & Catalog Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pure-Dart `telltale` library and an `mcsm` CLI that read, verify and catalog every `.ttarch2` archive and encrypted Lua file of Minecraft: Story Mode S1 and S2, without extracting the archives.

**Architecture:** Strictly layered. Byte sources sit at the bottom. On top of them is the container (NCTT/ZCTT/ECTT chunk stream with on-demand decrypt and inflate). Then come the TTA4 archive table, the VFS (archive priority from resdesc), the typed readers (Lua, serialized-object headers, sniffing), and finally the CLI. Every layer is tested with synthetic data built by a test-only writer. Tests tagged `gamedata` check invariants against the real installs in `s1/` and `s2/`.

**Tech Stack:** Dart 3.13 (pub workspace, `sdk: ^3.10.0`), `package:test`, `package:lints`, `package:args` (CLI only). Inflate uses `dart:io` `ZLibDecoder(raw: true)`, injected through a function type so the core stays free of I/O.

**Spec:** `docs/superpowers/specs/2026-10-10-telltale-unpacker-design.md`

## Global Constraints

- The `telltale` package must not import `package:flutter`, `dart:ui` or `dart:ffi`. Only files under `lib/src/io/` may import `dart:io`.
- Never commit game bytes. Tests use synthetic fixtures or read `s1/` / `s2/` at test time (tag `gamedata`, skipped when the files are absent).
- Never write output to the internal disk except under the repo. Data output goes under `/Volumes/external/mcsm-data/` (env `MCSM_DATA`).
- Names hash as CRC-64/ECMA-182 (poly `0x42F0E1EBA9EA3693`, init 0, no reflection, no xorout) of the ASCII-lowercased name.
- The CRC-64 code needs native 64-bit ints, so the library is Dart VM–only for now. That's acceptable because it is pipeline tooling.
- Copy no code from community tools. Facts (keys, layouts) are allowed, and comments cite where they came from.
- Gates before each commit: `dart analyze` clean, `dart format --set-exit-if-changed .` clean, and `dart test` passing for the touched package.

## Review Focus

1. **Reads that cross a chunk boundary.** A file whose bytes span two or more 64 KiB chunks must come back byte-exact. Covered by the container test `read spanning three chunks`.
2. **The last chunk is shorter than 64 KiB.** The logical length must be exact, and reading past it must throw `RangeError`, not return padding. Covered by the container test `last chunk short`.
3. **Hash/name mismatch or a name with uppercase.** Lookup must succeed regardless of case, and `checkIntegrity` must report a stored hash that doesn't match. Covered by the archive tests `lookup is case-insensitive` and `integrity reports bad hash`.
4. **Corrupt or truncated archive.** Out-of-range offsets must raise `TelltaleFormatError` with the archive name, never `RangeError` from deep inside a parser. Covered by the archive test `truncated table throws TelltaleFormatError`.
5. **Tolerant catalog over a broken file.** One unreadable file must not abort the catalog: the record carries `error` and the run continues. Covered by the catalog test `bad file recorded, run continues`.

---

## File Structure

```
pubspec.yaml                               workspace root (no code)
analysis_options.yaml                      shared lints
packages/telltale/
  pubspec.yaml, analysis_options.yaml
  lib/telltale.dart                        public exports
  lib/src/errors.dart                      TelltaleFormatError
  lib/src/hash/crc64.dart                  crc64(), crc64OfName()
  lib/src/io/byte_source.dart              ByteSource, MemoryByteSource, SliceSource, ByteReader
  lib/src/io/file_byte_source.dart         FileByteSource (dart:io)
  lib/src/io/inflate.dart                  rawInflate (dart:io ZLibDecoder raw)
  lib/src/container/container.dart         ContainerKind, ChunkDecryptor, openContainer()
  lib/src/archive/tta4.dart                Tta4Entry, Tta4Archive
  lib/src/crypto/blowfish_tables.dart      generated pi constants (P + 4 S-boxes)
  lib/src/crypto/blowfish.dart             Blowfish (standard + Telltale variant)
  lib/src/game/profile.dart                GameId, GameProfile (keys, detect, openArchive)
  lib/src/lua/lua_file.dart                LuaForm, decodeLua()
  lib/src/sniff/sniff.dart                 FileKind, sniff()
  lib/src/meta/meta_header.dart            MetaHeader, parseMetaHeader()
  lib/src/meta/symbols.dart                SymbolTable (seed + exe harvest)
  lib/src/vfs/resdesc.dart                 ArchiveSet, parseResdesc()
  lib/src/vfs/game_vfs.dart                GameVfs, FileCopy
  test/support/archive_writer.dart         synthetic NCTT/ZCTT/ECTT + TTA4 builder
  test/support/gamedata.dart               locate s1/s2 for gamedata tests
  test/...                                 one test file per lib file
tools/mcsm/
  pubspec.yaml, analysis_options.yaml
  bin/mcsm.dart                            CommandRunner entry
  lib/src/commands/{info,ls,cat,extract,verify,catalog}.dart
  lib/src/catalog/catalog_builder.dart     CatalogRecord, buildCatalog(), summaries
  test/...
tool/gen_blowfish_tables.py                generator for blowfish_tables.dart (pi digits)
docs/formats/*.md                          format notes with sources
```

---

### Task 1: Workspace scaffold and CRC-64

**Files:**
- Create: `pubspec.yaml`, `analysis_options.yaml`, `packages/telltale/pubspec.yaml`, `packages/telltale/analysis_options.yaml`, `packages/telltale/lib/telltale.dart`, `packages/telltale/lib/src/hash/crc64.dart`
- Test: `packages/telltale/test/hash/crc64_test.dart`
- Modify: `.gitignore` (add `.dart_tool/`, `build/`)

**Interfaces:**
- Produces: `int crc64(List<int> bytes)`, `int crc64OfName(String name)` (ASCII-lowercases, then hashes the UTF-8 bytes).

- [ ] **Step 1: Scaffold the workspace**

`pubspec.yaml`:
```yaml
name: mcsm_workspace
publish_to: none
environment:
  sdk: ^3.10.0
workspace:
  - packages/telltale
```
`analysis_options.yaml` (root and `packages/telltale/`):
```yaml
include: package:lints/recommended.yaml
```
`packages/telltale/pubspec.yaml`:
```yaml
name: telltale
description: Reads Telltale Tool game data (ttarch2 archives, encrypted Lua, meta streams).
publish_to: none
environment:
  sdk: ^3.10.0
resolution: workspace
```
Run: `cd packages/telltale && dart pub add --dev test lints`, then `dart pub get` from the root.
Append `.dart_tool/` and `build/` to `.gitignore`.

- [ ] **Step 2: Write the failing test**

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
}
```

- [ ] **Step 3: Run it, expect a compile failure** (`crc64` undefined): `dart test test/hash/crc64_test.dart`

- [ ] **Step 4: Implement**

`lib/src/hash/crc64.dart`:
```dart
import 'dart:convert';

/// CRC-64/ECMA-182: poly 0x42F0E1EBA9EA3693, init 0, MSB-first, no xorout.
/// Telltale hashes resource names and type names with it. Needs 64-bit ints (Dart VM).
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

/// Hash of a resource name as stored in TTA4 tables: ASCII-lowercased first.
int crc64OfName(String name) {
  final bytes = utf8.encode(name);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b >= 0x41 && b <= 0x5A) bytes[i] = b + 0x20;
  }
  return crc64(bytes);
}
```
`lib/telltale.dart`:
```dart
/// Reads Telltale Tool game data.
library;

export 'src/hash/crc64.dart';
```

- [ ] **Step 5: Run tests, expect PASS:** `dart test`
- [ ] **Step 6: Gates and commit**

```bash
dart analyze && dart format --set-exit-if-changed . && dart test
git add pubspec.yaml analysis_options.yaml .gitignore packages/telltale
git commit -m "Add Dart workspace and CRC-64/ECMA-182 name hashing"
```

---

### Task 2: Errors, byte sources and the little-endian reader

**Files:**
- Create: `packages/telltale/lib/src/errors.dart`, `lib/src/io/byte_source.dart`, `lib/src/io/file_byte_source.dart`
- Test: `packages/telltale/test/io/byte_source_test.dart`
- Modify: `lib/telltale.dart` (exports)

**Interfaces:**
- Produces:
  - `class TelltaleFormatError implements Exception { TelltaleFormatError(String message, {String? source, int? offset}); final String message; final String? source; final int? offset; }`
  - `abstract interface class ByteSource { String get name; int get length; Uint8List read(int offset, int length); void close(); }`
  - `MemoryByteSource(Uint8List bytes, {String name = 'memory'})`
  - `SliceSource(ByteSource parent, int start, int length, {String? name})` (`close()` is a no-op; the parent owns the resource)
  - `FileByteSource.open(String path)`
  - `ByteReader(Uint8List bytes, {String source = '?', int baseOffset = 0})` with `int get position`, `set position`, `int get remaining`, `int u8()`, `int u16()`, `int u32()`, `int u64()`, `Uint8List bytes(int n)`. Running past the end throws `TelltaleFormatError` with `source` and absolute offset `baseOffset + position`.

- [ ] **Step 1: Write the failing tests**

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

  group('SliceSource', () {
    test('offsets into parent and bounds-checks', () {
      final s = SliceSource(MemoryByteSource(data), 10, 5);
      expect(s.length, 5);
      expect(s.read(1, 2), [11, 12]);
      expect(() => s.read(4, 2), throwsRangeError);
    });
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

  test('FileByteSource reads a real file', () {
    final dir = Directory.systemTemp.createTempSync('tt');
    final f = File('${dir.path}/a.bin')..writeAsBytesSync(data);
    final s = FileByteSource.open(f.path);
    expect(s.read(30, 2), [30, 31]);
    expect(s.name, endsWith('a.bin'));
    s.close();
    dir.deleteSync(recursive: true);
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

  /// Returns exactly [length] bytes at [offset]; throws [RangeError] if out of bounds.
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
    if (position + n > _bytes.length) {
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
import 'dart:io';
import 'dart:typed_data';

import 'byte_source.dart';

class FileByteSource implements ByteSource {
  FileByteSource._(this.name, this._file, this.length);

  factory FileByteSource.open(String path) {
    final raf = File(path).openSync();
    return FileByteSource._(path, raf, raf.lengthSync());
  }

  final RandomAccessFile _file;
  @override
  final String name;
  @override
  final int length;

  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    _file.setPositionSync(offset);
    final out = Uint8List(length);
    var got = 0;
    while (got < length) {
      final n = _file.readIntoSync(out, got, length);
      if (n == 0) throw RangeError('short read in $name at ${offset + got}');
      got += n;
    }
    return out;
  }

  @override
  void close() => _file.closeSync();
}
```
Add these to `lib/telltale.dart`:
```dart
export 'src/errors.dart';
export 'src/io/byte_source.dart';
export 'src/io/file_byte_source.dart';
```

- [ ] **Step 4: Run tests, expect PASS**
- [ ] **Step 5: Gates and commit:** `git commit -m "Add byte sources, LE reader and TelltaleFormatError"`

---

### Task 3: Container stream (NCTT / ZCTT / ECTT) with the synthetic writer

**Files:**
- Create: `lib/src/io/inflate.dart`, `lib/src/container/container.dart`, `test/support/archive_writer.dart`
- Test: `test/container/container_test.dart`, `test/container/container_gamedata_test.dart`, `test/support/gamedata.dart`
- Modify: `lib/telltale.dart`

**Interfaces:**
- Consumes: `ByteSource`, `ByteReader`, `TelltaleFormatError`, `SliceSource`.
- Produces:
  - `typedef ChunkDecryptor = Uint8List Function(Uint8List chunk);`
  - `typedef Inflater = Uint8List Function(Uint8List compressed);`
  - `Uint8List rawInflate(Uint8List compressed)`
  - `enum ContainerKind { nctt, zctt, ectt }`
  - `ContainerKind containerKindOf(ByteSource file)` (throws `TelltaleFormatError` on unknown magic)
  - `ContainerStream openContainer(ByteSource file, {ChunkDecryptor? decrypt, Inflater inflate = rawInflate, int cacheChunks = 64})`
  - `class ContainerStream implements ByteSource { ContainerKind get kind; int get chunkCount; /* 0 for nctt */ void verifyAllChunks(); }`. The last method decodes every chunk and throws on the first bad one.
  - Test support: `Uint8List wrapNctt(Uint8List stream)`, `Uint8List wrapChunked(Uint8List stream, {required ContainerKind kind, int chunkSize = 0x10000, Uint8List Function(Uint8List)? encrypt})`
  - Test support: `String? gameDir(String season)` returns the `s1`/`s2` install dir if present (env `MCSM_S1`/`MCSM_S2` override; default `../../s1` relative to the package), else null.

Facts (*confirmed* on all 396 archives): the chunk table is `magic, u32 chunkSize (=0x10000), u32 n, (n+1) x u64 absolute offsets`. `offsets[0] == 12 + 8*(n+1)`, `offsets[n] == fileLength`, and offsets strictly increase. For NCTT, `u64 at 4` + 12 == fileLength, and the stream starts at 12. ZCTT chunks are raw deflate. For ECTT, decrypt comes before inflate (*reference*; Task 6 confirms it).

- [ ] **Step 1: Write the test support writer**

`test/support/archive_writer.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
Uint8List _u64(int v) => Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little);

Uint8List wrapNctt(Uint8List stream) =>
    (BytesBuilder()..add('NCTT'.codeUnits)..add(_u64(stream.length))..add(stream)).toBytes();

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
```
`test/support/gamedata.dart`:
```dart
import 'dart:io';

/// Path to an original install (`s1`/`s2`) for gamedata tests, or null if absent.
String? gameDir(String season) {
  final env = Platform.environment['MCSM_${season.toUpperCase()}'];
  final path = env ?? '../../$season';
  return Directory('$path/Archives').existsSync() ? path : null;
}

List<File> archivesOf(String dir) =>
    Directory('$dir/Archives').listSync().whereType<File>().where((f) => f.path.endsWith('.ttarch2')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
```

- [ ] **Step 2: Write the failing tests**

`test/container/container_test.dart`:
```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/archive_writer.dart';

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

  test('ZCTT read spanning three chunks', () {
    final s = pattern(5000);
    final c = openContainer(MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024)));
    expect(c.kind, ContainerKind.zctt);
    expect(c.chunkCount, 5);
    expect(c.read(1000, 2100), s.sublist(1000, 3100));
  });

  test('last chunk short: exact length, RangeError past it', () {
    final s = pattern(2500);
    final c = openContainer(MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024)));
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

  test('unknown magic is a format error naming the source', () {
    expect(() => openContainer(MemoryByteSource(Uint8List(16), name: 'bad.ttarch2')),
        throwsA(isA<TelltaleFormatError>().having((e) => e.source, 'source', 'bad.ttarch2')));
  });

  test('a full (non-last) chunk that inflates short is a format error', () {
    final s = pattern(3000);
    final good = wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024);
    // Re-wrap claiming a 2048 chunk size: chunk 0 inflates to only 1024 bytes.
    final bad = Uint8List.fromList(good)..buffer.asByteData().setUint32(4, 2048, Endian.little);
    final c = openContainer(MemoryByteSource(bad));
    expect(() => c.read(0, 1), throwsA(isA<TelltaleFormatError>()));
  });

  test('verifyAllChunks passes on a good archive', () {
    final c = openContainer(MemoryByteSource(
        wrapChunked(pattern(4000), kind: ContainerKind.zctt, chunkSize: 1024)));
    c.verifyAllChunks();
  });
}
```

`test/container/container_gamedata_test.dart` (ZCTT/NCTT only; ECTT is added in Task 6):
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
        final kind = containerKindOf(file);
        if (kind == ContainerKind.ectt) {
          file.close();
          continue;
        }
        final c = openContainer(file);
        expect(String.fromCharCodes(c.read(0, 4)), '4ATT', reason: f.path);
        file.close();
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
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

enum ContainerKind { nctt, zctt, ectt }

ContainerKind containerKindOf(ByteSource file) {
  final magic = file.length >= 4 ? String.fromCharCodes(file.read(0, 4)) : '';
  return switch (magic) {
    'NCTT' => ContainerKind.nctt,
    'ZCTT' => ContainerKind.zctt,
    'ECTT' => ContainerKind.ectt,
    _ => throw TelltaleFormatError('unknown ttarch2 container magic "$magic"',
        source: file.name, offset: 0),
  };
}

/// Opens the logical (decoded) stream of a ttarch2 file.
ContainerStream openContainer(ByteSource file,
    {ChunkDecryptor? decrypt, Inflater inflate = rawInflate, int cacheChunks = 64}) {
  final kind = containerKindOf(file);
  if (kind == ContainerKind.nctt) {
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

  ContainerStream._chunked(this._file, this.kind, this._chunkSize, this._offsets, this._decrypt,
      this._inflate, this._cacheSize);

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
    Uint8List out;
    try {
      out = _inflate(raw);
    } on FormatException catch (e) {
      throw TelltaleFormatError('chunk $i failed to inflate: ${e.message}', source: name, offset: _offsets[i]);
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
      final take = (chunk.length - within) < (length - done) ? chunk.length - within : length - done;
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
  void close() => _cache.clear();
}
```
Note: `ContainerStream.close()` doesn't close the underlying file; whoever opened the file closes it. Add exports for `src/io/inflate.dart` and `src/container/container.dart` to `lib/telltale.dart`.

- [ ] **Step 5: Run the unit tests, expect PASS:** `dart test test/container/container_test.dart`
- [ ] **Step 6: Run the gamedata test, expect PASS:** `dart test test/container/container_gamedata_test.dart`
- [ ] **Step 7: Gates and commit:** `git commit -m "Add ttarch2 container stream (NCTT/ZCTT/ECTT) with chunk cache"`

---

### Task 4: TTA4 archive table

**Files:**
- Create: `lib/src/archive/tta4.dart`
- Modify: `test/support/archive_writer.dart` (add `buildTta4`), `lib/telltale.dart`
- Test: `test/archive/tta4_test.dart`, `test/archive/tta4_gamedata_test.dart`

**Interfaces:**
- Consumes: `ByteSource`, `SliceSource`, `ByteReader`, `crc64OfName`, `TelltaleFormatError`, `openContainer` (gamedata test only).
- Produces:
  - `class Tta4Entry { final String name; final int nameCrc; final int offset; final int size; }` (`offset` is relative to the data base)
  - `class Tta4Archive { static Tta4Archive parse(ByteSource stream); String get name; List<Tta4Entry> get entries; int get dataBase; Tta4Entry? lookup(String fileName); ByteSource open(Tta4Entry e); List<String> checkIntegrity(); }`
  - Test support: `Uint8List buildTta4(Map<String, Uint8List> files, {Map<String, int>? crcOverride})` builds a stream sorted by hash, with names in 0x10000 blocks.

Facts (*confirmed*): stream = `'4ATT'`, `u32 nameTableSize`, `u32 count`, count×28-byte entries `(u64 crc, u64 offset, u32 size, u32 unknown, u16 nameBlock, u16 nameOffset)`, then the name table. `dataBase = 12 + 28*count + nameTableSize`. Entries are sorted by crc.

- [ ] **Step 1: Add `buildTta4` to the writer**

```dart
Uint8List buildTta4(Map<String, Uint8List> files, {Map<String, int>? crcOverride}) {
  final names = files.keys.toList()
    ..sort((a, b) => (crcOverride?[a] ?? crc64OfName(a)).toUnsigned(64)
        .compareTo((crcOverride?[b] ?? crc64OfName(b)).toUnsigned(64)));
  final nameTable = BytesBuilder();
  final nameRef = <String, (int, int)>{};
  for (final n in names) {
    final bytes = [...n.codeUnits, 0];
    final pos = nameTable.length;
    final block = pos ~/ 0x10000;
    if ((pos + bytes.length) ~/ 0x10000 != block) {
      nameTable.add(Uint8List((block + 1) * 0x10000 - pos)); // pad to the next block
    }
    final p = nameTable.length;
    nameRef[n] = (p ~/ 0x10000, p % 0x10000);
    nameTable.add(bytes);
  }
  final table = nameTable.toBytes();
  final b = BytesBuilder()..add('4ATT'.codeUnits)..add(_u32(table.length))..add(_u32(names.length));
  var off = 0;
  for (final n in names) {
    final (blk, noff) = nameRef[n]!;
    b
      ..add(_u64(crcOverride?[n] ?? crc64OfName(n)))
      ..add(_u64(off))
      ..add(_u32(files[n]!.length))
      ..add(_u32(0))
      ..add(Uint8List(2)..buffer.asByteData().setUint16(0, blk, Endian.little))
      ..add(Uint8List(2)..buffer.asByteData().setUint16(0, noff, Endian.little));
    off += files[n]!.length;
  }
  b.add(table);
  for (final n in names) {
    b.add(files[n]!);
  }
  return b.toBytes();
}
```
Unsigned compare: Dart ints are signed, so sort by `toUnsigned(64)`. A Dart `int` can't represent values ≥ 2^63 as positive, and `toUnsigned(64)` returns the same bit pattern. Comparing `BigInt` would be correct but slow. Use this comparator instead: `int ucmp(int a, int b) => (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);` Use `ucmp` in both the writer and `Tta4Archive.lookup`.

- [ ] **Step 2: Write the failing tests**

`test/archive/tta4_test.dart`:
```dart
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import '../support/archive_writer.dart';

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

  test('lists every entry with names, sorted by unsigned crc', () {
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
    final bad = Tta4Archive.parse(MemoryByteSource(
        buildTta4({'x.lua': bytes('1')}, crcOverride: {'x.lua': 12345})));
    expect(bad.checkIntegrity(), [contains('x.lua')]);
  });

  test('wrong magic is a format error', () {
    expect(() => Tta4Archive.parse(MemoryByteSource(Uint8List(12))),
        throwsA(isA<TelltaleFormatError>()));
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
        file.close();
      }
    }, skip: dir == null ? 'no $season install' : false);
  }
}
```

- [ ] **Step 3: Run, expect a compile failure**
- [ ] **Step 4: Implement `lib/src/archive/tta4.dart`**

```dart
import 'dart:convert';

import '../errors.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';

/// Unsigned 64-bit comparison (Dart ints are signed).
int ucmp(int a, int b) => (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);

class Tta4Entry {
  const Tta4Entry({required this.name, required this.nameCrc, required this.offset, required this.size});
  final String name;
  final int nameCrc;

  /// Relative to [Tta4Archive.dataBase].
  final int offset;
  final int size;
}

class Tta4Archive {
  Tta4Archive._(this._stream, this.entries, this.dataBase);

  /// Parses the TTA4 table at the start of a decoded container stream.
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
      throw TelltaleFormatError('TTA4 table ($count entries) runs past end of stream',
          source: src, offset: 12);
    }
    final r = ByteReader(stream.read(12, 28 * count), source: src, baseOffset: 12);
    final names = stream.read(12 + 28 * count, nameTableSize);
    final entries = <Tta4Entry>[];
    for (var i = 0; i < count; i++) {
      final crc = r.u64();
      final offset = r.u64();
      final size = r.u32();
      r.u32(); // unknown, observed 0
      final p = r.u16() * 0x10000 + r.u16();
      var end = p;
      while (end < names.length && names[end] != 0) {
        end++;
      }
      if (p >= names.length || end >= names.length) {
        throw TelltaleFormatError('entry $i name offset $p outside name table', source: src, offset: 12 + 28 * i);
      }
      if (tableEnd + offset + size > stream.length) {
        throw TelltaleFormatError('entry $i data runs past end of stream', source: src, offset: 12 + 28 * i);
      }
      entries.add(Tta4Entry(name: latin1.decode(names.sublist(p, end)), nameCrc: crc, offset: offset, size: size));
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

  /// Hash, ordering, uniqueness and overlap checks. Empty list = healthy.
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
      if (prev.offset + prev.size > bySpan[i].offset) {
        problems.add('overlap: ${prev.name} / ${bySpan[i].name}');
      }
    }
    return problems;
  }
}
```
Export it from `lib/telltale.dart`, and import `ucmp` from `package:telltale/telltale.dart` in the writer.

- [ ] **Step 5: Run the unit and gamedata tests, expect PASS**
- [ ] **Step 6: Gates and commit:** `git commit -m "Add TTA4 archive table parsing, lookup and integrity checks"`

---

<!-- Tasks 5+ (Blowfish/ECTT, game profile, Lua, sniffing, meta headers + symbols, resdesc/VFS, CLI) are appended after the reference facts are confirmed. -->
