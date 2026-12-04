import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// How [linkFile] made a file.
enum LinkKind { clone, hard, copy }

/// Makes [dst] a file with [src]'s content without copying its bytes where
/// the volume allows: an APFS clone on macOS (copy on write: a write into
/// either never reaches the other), a hard link on Linux and Windows (one
/// file under two names: neither may be written in place), else a copy.
/// [dst] must not exist; its folder must. With [writable], [dst] is a file
/// of its own wherever no clone is made (a copy, not a hard link), so a
/// tool may write into it in place. A copy keeps [src]'s modification time
/// as a clone and a link do, which the cooked records' freshness reads.
LinkKind linkFile(String src, String dst, {bool writable = false}) {
  // A copy would write over an existing file, where a link fails: refuse
  // either way (on a volume that ignores case, two spellings are one file).
  if (FileSystemEntity.typeSync(dst) != FileSystemEntityType.notFound) {
    throw FileSystemException('exists', dst);
  }
  if (_tryLink(src, dst, writable) case final k?) return k;
  File(src).copySync(dst);
  File(dst).setLastModifiedSync(File(src).lastModifiedSync());
  return LinkKind.copy;
}

LinkKind? _tryLink(String src, String dst, bool writable) {
  if (Platform.isMacOS) {
    return _withPaths(src, dst, (a, b) => _clonefile(a, b, 0) == 0)
        ? LinkKind.clone
        : null;
  }
  if (writable) return null;
  if (Platform.isLinux) {
    return _withPaths(src, dst, (a, b) => _link(a, b) == 0)
        ? LinkKind.hard
        : null;
  }
  if (Platform.isWindows) {
    final a = src.toNativeUtf16(), b = dst.toNativeUtf16();
    try {
      return _createHardLink(b, a, nullptr) != 0 ? LinkKind.hard : null;
    } finally {
      malloc
        ..free(a)
        ..free(b);
    }
  }
  return null;
}

bool _withPaths(
  String src,
  String dst,
  bool Function(Pointer<Utf8>, Pointer<Utf8>) f,
) {
  final a = src.toNativeUtf8(), b = dst.toNativeUtf8();
  try {
    return f(a, b);
  } finally {
    malloc
      ..free(a)
      ..free(b);
  }
}

final _libc = DynamicLibrary.process();

// macOS: int clonefile(const char *src, const char *dst, uint32_t flags).
final _clonefile = _libc
    .lookupFunction<
      Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32),
      int Function(Pointer<Utf8>, Pointer<Utf8>, int)
    >('clonefile');

// POSIX: int link(const char *existing, const char *new).
final _link = _libc
    .lookupFunction<
      Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
      int Function(Pointer<Utf8>, Pointer<Utf8>)
    >('link');

// Windows: BOOL CreateHardLinkW(LPCWSTR new, LPCWSTR existing, LPSECURITY_ATTRIBUTES).
final _createHardLink = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>),
      int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)
    >('CreateHardLinkW');
