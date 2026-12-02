import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

/// [f]'s bytes as a read-only mapping of the file (macOS, Linux). The
/// pages are the file's, shared by every isolate and process that maps it
/// and clean: the system drops them under pressure and reads them again. A
/// 45 MB manifest that the sim, the UI's and the build's replicas each keep
/// to read agents from is in memory once and outside the Dart heap. A
/// stored entry of an archive is mapped from the page below its data. Each
/// file is mapped once per isolate, again once written again, and stays
/// mapped. A file written in place while mapped would change under its
/// readers, and a live slice is not written into. Windows, a compressed
/// entry or a mapping that fails reads the file into the heap.
Uint8List mappedFile(GameFile f) {
  final at = f.storedRange;
  if (at == null) return f.bytes();
  final stat = File(at.path).statSync();
  // A file written again (a test's, a reslice's) is mapped again.
  final key =
      '${File(at.path).absolute.path}|${at.offset}|${at.length}|${stat.size}|'
      '${stat.modified.microsecondsSinceEpoch}';
  final had = _mapped[key];
  if (had != null) return had;
  final bytes =
      (Platform.isMacOS || Platform.isLinux
          ? _map(at.path, at.offset, at.length)
          : null) ??
      f.bytes();
  return _mapped[key] = bytes;
}

final _mapped = <String, Uint8List>{};

final _libc = DynamicLibrary.process();
final _open = _libc
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, Int32),
      int Function(Pointer<Uint8>, int)
    >('open');
final _close = _libc.lookupFunction<Int32 Function(Int32), int Function(int)>(
  'close',
);
final _mmap = _libc
    .lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>, Size, Int32, Int32, Int32, Int64),
      Pointer<Uint8> Function(Pointer<Void>, int, int, int, int, int)
    >('mmap');
final _malloc = _libc
    .lookupFunction<
      Pointer<Uint8> Function(Size),
      Pointer<Uint8> Function(int)
    >('malloc');
final _free = _libc
    .lookupFunction<
      Void Function(Pointer<Uint8>),
      void Function(Pointer<Uint8>)
    >('free');

// PROT_READ and MAP_PRIVATE, the same on macOS and Linux.
const _protRead = 1, _mapPrivate = 2;

// A multiple of the page size on macOS (16 KB) and on Linux (4 to 64 KB).
const _pageStep = 1 << 16;

Uint8List? _map(String path, int offset, int length) {
  if (length == 0) return null;
  final name = utf8.encode(path);
  final c = _malloc(name.length + 1);
  c.asTypedList(name.length + 1)
    ..setAll(0, name)
    ..[name.length] = 0;
  final fd = _open(c, 0); // O_RDONLY
  _free(c);
  if (fd < 0) return null;
  final start = offset - offset % _pageStep;
  final skip = offset - start;
  final p = _mmap(nullptr, skip + length, _protRead, _mapPrivate, fd, start);
  _close(fd); // the mapping keeps the file
  if (p.address == -1 || p == nullptr) return null;
  return (p + skip).asTypedList(length);
}
