// The installed bundle of a release on each OS, the release's asset that
// replaces it and the steps that make a downloaded asset a bundle ready to
// move in.
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show slashed;

/// Returns the bundle that holds the running player from its [executable]
/// on [os], this OS by default. It is the `.app` on macOS, the AppImage in
/// `$APPIMAGE` or the folder of the executable on Linux and the folder of
/// the executable on Windows.
String installedBundle({
  String? executable,
  String? os,
  Map<String, String>? environment,
}) {
  final exe = slashed(executable ?? Platform.resolvedExecutable);
  final dir = exe.substring(0, exe.lastIndexOf('/').clamp(0, exe.length));
  switch (os ?? Platform.operatingSystem) {
    case 'macos':
      final at = exe.lastIndexOf('.app/Contents/');
      return at < 0 ? dir : exe.substring(0, at + 4);
    case 'linux':
      final image = (environment ?? Platform.environment)['APPIMAGE'];
      return image != null && image.isNotEmpty ? image : dir;
    default:
      return dir;
  }
}

/// Returns the key of the release's asset that replaces [bundle] on [os]
/// with the CPU [cpu], this OS and the CPU of the running program by
/// default. The keys are `macos-universal`, `windows-<cpu>`, `linux-<cpu>`
/// for an AppImage and `linux-<cpu>-tarball` for a folder, where `<cpu>` is
/// `x64` or `arm64`.
String assetKey(String bundle, {String? os, String? cpu}) {
  final c = cpu ?? runningCpu();
  return switch (os ?? Platform.operatingSystem) {
    'macos' => 'macos-universal',
    'windows' => 'windows-$c',
    _ when bundle.endsWith('.AppImage') => 'linux-$c',
    _ => 'linux-$c-tarball',
  };
}

/// Returns the CPU of the running program, `arm64` or `x64`. An x64 program
/// that Windows or macOS emulates on an arm64 computer gives `x64`.
String runningCpu() => switch (Abi.current()) {
  Abi.macosArm64 || Abi.windowsArm64 || Abi.linuxArm64 => 'arm64',
  _ => 'x64',
};

/// Returns the reason [bundle] cannot be replaced, or null where it can.
/// macOS may run a copy from a random read-only folder or from a disk image,
/// and a folder may lack write access.
String? whyNotReplaceable(String bundle) {
  if (bundle.contains('/AppTranslocation/')) return 'translocated';
  if (Platform.isMacOS && bundle.startsWith('/Volumes/')) return 'disk image';
  final parent = File(bundle).parent.path;
  final probe = File('$parent/.lectern-write-check-$pid');
  try {
    probe.writeAsStringSync('');
    probe.deleteSync();
  } on FileSystemException {
    return 'read-only';
  }
  return null;
}

/// Returns the path that starts the bundle at [bundle] once it is in place.
/// It is the `.app` itself on macOS, the AppImage or the executable [name]
/// in the folder.
String startPath(String bundle, {required String name, String? os}) =>
    (os ?? Platform.operatingSystem) == 'macos' || bundle.endsWith('.AppImage')
    ? bundle
    : '$bundle/$name';

/// Copies the tools folder [tools] of a release into [into], without
/// impellerc and its shader library, for the swap to run from outside both
/// bundles. Returns the path of the copied `mcsm`.
String copyHelper(String tools, String into) {
  final out = Directory(into);
  if (out.existsSync()) out.deleteSync(recursive: true);
  _copyTree(Directory(tools), out, skip: {'bin/impellerc', 'bin/shader_lib'});
  final exe = Platform.isWindows ? 'mcsm.exe' : 'mcsm';
  return '${slashed(into)}/bin/$exe';
}

void _copyTree(Directory from, Directory to, {Set<String> skip = const {}}) {
  final base = slashed(from.path).length + 1;
  to.createSync(recursive: true);
  for (final e in from.listSync(recursive: true, followLinks: false)) {
    final rel = slashed(e.path).substring(base);
    if (skip.any((s) => rel == s || rel.startsWith('$s/') || rel == '$s.exe')) {
      continue;
    }
    final target = '${to.path}/$rel';
    if (e is Link) {
      Link(target).createSync(e.targetSync(), recursive: true);
    } else if (e is Directory) {
      Directory(target).createSync(recursive: true);
    } else if (e is File) {
      File(target).parent.createSync(recursive: true);
      e.copySync(target);
      if (!Platform.isWindows) {
        final mode = e.statSync().mode & 0x1ff;
        Process.runSync('chmod', [mode.toRadixString(8), target]);
      }
    }
  }
}

/// The ways an asset does not become a bundle.
final class UnpackError implements Exception {
  const UnpackError(this.detail);

  final String detail;

  @override
  String toString() => 'unpack: $detail';
}

/// Makes the downloaded [asset] a bundle in the folder [into]. The bundle is
/// the `.app` of a `.dmg`, the folder of a `.zip` or `.tar.gz` or the
/// AppImage itself. Returns the bundle's path. The quarantine attribute of
/// macOS is removed from the bundle, whose file the signed release vouches.
Future<String> unpackAsset(String asset, String into) async {
  final out = Directory(into);
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  final String bundle;
  if (asset.endsWith('.dmg')) {
    bundle = await _fromDiskImage(asset, out.path);
  } else if (asset.endsWith('.zip') || asset.endsWith('.tar.gz')) {
    final args = asset.endsWith('.zip')
        ? (Platform.isWindows || Platform.isMacOS
              ? ('tar', ['-xf', asset, '-C', out.path])
              : ('unzip', ['-q', asset, '-d', out.path]))
        : ('tar', ['-xzf', asset, '-C', out.path]);
    await _run(args.$1, args.$2);
    final top = out.listSync().whereType<Directory>().toList();
    if (top.length != 1) {
      throw UnpackError('$asset holds ${top.length} folders, not one');
    }
    bundle = slashed(top.single.path);
  } else if (asset.endsWith('.AppImage')) {
    bundle = '${slashed(out.path)}/${slashed(asset).split('/').last}';
    File(asset).copySync(bundle);
    await _run('chmod', ['755', bundle]);
  } else {
    throw UnpackError('$asset is not a .dmg, .zip, .tar.gz or .AppImage');
  }
  if (Platform.isMacOS) {
    await Process.run('xattr', ['-dr', 'com.apple.quarantine', bundle]);
  }
  return bundle;
}

Future<String> _fromDiskImage(String dmg, String into) async {
  final mount = Directory.systemTemp.createTempSync('lectern-dmg-');
  try {
    await _run('hdiutil', [
      'attach',
      '-nobrowse',
      '-readonly',
      '-noautoopen',
      '-mountpoint',
      mount.path,
      dmg,
    ]);
    try {
      final apps = mount
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.endsWith('.app'))
          .toList();
      if (apps.length != 1) {
        throw UnpackError('$dmg holds ${apps.length} apps, not one');
      }
      final name = slashed(apps.single.path).split('/').last;
      await _run('ditto', [apps.single.path, '$into/$name']);
      return '${slashed(into)}/$name';
    } finally {
      await Process.run('hdiutil', ['detach', '-quiet', mount.path]);
    }
  } finally {
    // A mount point that did not detach keeps the image's files.
    try {
      mount.deleteSync();
    } on FileSystemException {
      // The folder stays in the temporary folder.
    }
  }
}

Future<void> _run(String exe, List<String> args) async {
  final r = await Process.run(exe, args);
  if (r.exitCode != 0) {
    throw UnpackError(
      '$exe ${args.join(' ')} ended with ${r.exitCode}: '
      '${'${r.stderr}'.trim()}',
    );
  }
}
