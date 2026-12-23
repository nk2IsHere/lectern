// The free space of a disk, for the checks before large writes.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The bytes free to this user on the disk that holds [path], or null when
/// the system does not say. A path that does not exist yet is taken by its
/// nearest existing folder.
Future<int?> freeDiskBytes(String path) async {
  var dir = Directory(path).absolute;
  while (!dir.existsSync() && dir.parent.path != dir.path) {
    dir = dir.parent;
  }
  if (Platform.isWindows) return _windowsFree(dir.path);
  try {
    final r = await Process.run('df', ['-Pk', dir.path]);
    if (r.exitCode != 0) return null;
    final lines = (r.stdout as String).trim().split('\n');
    // The POSIX form gives the device, the size, the used and the
    // available 1024-byte blocks, the capacity and the mount point.
    final cols = lines.last.trim().split(RegExp(r'\s+'));
    final kb = cols.length >= 4 ? int.tryParse(cols[3]) : null;
    return kb == null ? null : kb * 1024;
  } on ProcessException {
    return null;
  }
}

int? _windowsFree(String path) {
  final name = path.toNativeUtf16();
  final free = calloc<Uint64>();
  try {
    final ok = _freeSpace(name, free, nullptr, nullptr);
    return ok == 0 ? null : free.value;
  } finally {
    calloc.free(name);
    calloc.free(free);
  }
}

final _freeSpace = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetDiskFreeSpaceExW');
