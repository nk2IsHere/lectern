import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// [f]'s bytes as a read-only mapping of the file (macOS, Linux): the
/// pages are the file's, shared by every isolate and process that maps it
/// and clean (the system drops them under pressure and reads them again),
/// so a 45 MB manifest that the sim, the UI's and the build's replicas
/// each keep to read agents from is in memory once and outside the Dart
/// heap. Each file is mapped once per isolate (again once written again)
/// and stays mapped; a file written in place while mapped would change
/// under its readers (a live slice is never written into: a new one
/// replaces it whole). Windows, or a mapping that fails, reads the file
/// into the heap as before.
Uint8List mappedFile(File f) {
  final path = f.absolute.path;
  final stat = f.statSync();
  // A file written again (a test's, a reslice's) is mapped again.
  final key = '$path|${stat.size}|${stat.modified.microsecondsSinceEpoch}';
  final had = _mapped[key];
  if (had != null) return had;
  final bytes =
      (Platform.isMacOS || Platform.isLinux ? _map(path, stat.size) : null) ??
      f.readAsBytesSync();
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

Uint8List? _map(String path, int length) {
  if (length == 0) return null;
  final name = utf8.encode(path);
  final c = _malloc(name.length + 1);
  c.asTypedList(name.length + 1)
    ..setAll(0, name)
    ..[name.length] = 0;
  final fd = _open(c, 0); // O_RDONLY
  _free(c);
  if (fd < 0) return null;
  final p = _mmap(nullptr, length, _protRead, _mapPrivate, fd, 0);
  _close(fd); // the mapping keeps the file
  if (p.address == -1 || p == nullptr) return null;
  return p.asTypedList(length);
}
