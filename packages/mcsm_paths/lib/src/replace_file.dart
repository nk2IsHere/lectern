import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'packed_layer.dart';

/// Called with the path of each file that [replaceFile] is about to replace.
/// Tests set it to check that no handle of the process holds that file.
void Function(String to)? beforeReplace;

/// Renames the file [from] over the file [to], which may exist. A reader
/// that holds [to] open keeps reading the old file, as on macOS and Linux.
///
/// On Windows a file that a handle holds open is replaced only when that
/// handle shares delete access, as the archive library's handles do, and
/// only on a volume with POSIX renames, such as NTFS. A rename that Windows
/// refuses for a moment, such as during a virus scan of the new file, is
/// tried again for two seconds. A tool closes its own handles of [to]
/// first, for volumes without POSIX renames.
void replaceFile(String from, String to) {
  beforeReplace?.call(to);
  if (!Platform.isWindows) {
    File(from).renameSync(to);
    return;
  }
  _retried(to, () {
    try {
      // MoveFileExW with MOVEFILE_REPLACE_EXISTING.
      File(from).renameSync(to);
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode != _accessDenied || !_renamePosix(from, to)) {
        rethrow;
      }
    }
  });
}

/// Renames the folder [from] to [to], which must not exist. This isolate's
/// archives in [from] are closed first. Windows does not rename a folder
/// while a file in it is open, and a refused rename is tried again for two
/// seconds.
void renameFolder(String from, String to) {
  PackedLayer.closeFolder(from);
  if (!Platform.isWindows) {
    Directory(from).renameSync(to);
    return;
  }
  _retried(from, () => Directory(from).renameSync(to));
}

/// Runs [rename] and again while Windows refuses it with access denied or
/// a sharing or lock violation, for two seconds at most.
void _retried(String path, void Function() rename) {
  final clock = Stopwatch()..start();
  var wait = 10;
  while (true) {
    try {
      rename();
      return;
    } on FileSystemException catch (e) {
      final code = e.osError?.errorCode;
      if (code != _accessDenied &&
          code != _sharingViolation &&
          code != _lockViolation) {
        rethrow;
      }
      if (clock.elapsedMilliseconds > 2000) {
        throw FileSystemException(
          'Cannot rename it. Another program holds it or a file in it open. '
          'Close that program and run the step again',
          path,
          e.osError,
        );
      }
      sleep(Duration(milliseconds: wait));
      wait = wait * 2 > 250 ? 250 : wait * 2;
    }
  }
}

const _accessDenied = 5, _sharingViolation = 32, _lockViolation = 33;

/// Renames [from] over [to] with POSIX semantics: the name [to] moves to
/// the new file while open handles of the old file keep it. Returns false
/// when Windows refuses, such as on a volume without POSIX renames.
bool _renamePosix(String from, String to) {
  final dst = _native(to);
  final source = _native(from).toNativeUtf16();
  // FILE_RENAME_INFO on 64-bit Windows holds the flags at 0, the root
  // folder's handle at 8, the name's length in bytes at 16 and the name at
  // 20.
  final nameBytes = dst.length * 2;
  final size = 20 + nameBytes + 2;
  final info = calloc<Uint8>(size);
  try {
    final h = _createFile(
      source,
      _delete,
      _shareAll,
      nullptr,
      _openExisting,
      _backupSemantics | _openReparsePoint,
      nullptr,
    );
    if (h.address == -1) return false;
    try {
      info.cast<Uint32>().value = _replaceIfExists | _posixSemantics;
      (info + 16).cast<Uint32>().value = nameBytes;
      (info + 20).cast<Uint16>().asTypedList(dst.length + 1).setAll(0, [
        ...dst.codeUnits,
        0,
      ]);
      return _setFileInformationByHandle(h, _fileRenameInfoEx, info, size) != 0;
    } finally {
      _closeHandle(h);
    }
  } finally {
    calloc.free(info);
    malloc.free(source);
  }
}

/// [path] as an absolute path with backslashes.
String _native(String path) => File(path).absolute.path.replaceAll('/', r'\');

const _delete = 0x00010000;
const _shareAll = 7;
const _openExisting = 3;
const _backupSemantics = 0x02000000, _openReparsePoint = 0x00200000;
const _replaceIfExists = 1, _posixSemantics = 2;
const _fileRenameInfoEx = 22;

final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _createFile = _kernel32
    .lookupFunction<
      Pointer<Void> Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Void>,
        Uint32,
        Uint32,
        Pointer<Void>,
      ),
      Pointer<Void> Function(
        Pointer<Utf16>,
        int,
        int,
        Pointer<Void>,
        int,
        int,
        Pointer<Void>,
      )
    >('CreateFileW');

final _setFileInformationByHandle = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Int32, Pointer<Uint8>, Uint32),
      int Function(Pointer<Void>, int, Pointer<Uint8>, int)
    >('SetFileInformationByHandle');

final _closeHandle = _kernel32
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'CloseHandle',
    );
