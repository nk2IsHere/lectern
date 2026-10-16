/// Builds a package's Rust crate from its Dart build hook (the project's rule
/// for native code: docs/memory/decision-native-rust.md). A hook calls
/// [buildCargoLibrary] with the crate's directory; cargo builds the crate's
/// `cdylib` for the hook's target, and the library ships as a bundled code
/// asset that `@Native` declarations with [assetName] resolve against.
///
/// ```dart
/// void main(List<String> args) async {
///   await build(args, (input, output) async {
///     await buildCargoLibrary(input, output,
///         crate: 'native/mixer', library: 'mcsm_mixer',
///         assetName: 'src/mixer/native.dart');
///   });
/// }
/// ```
///
/// Cargo is found through `$CARGO`, `PATH`, then `~/.cargo/bin` (rustup's
/// default). Each target needs its Rust standard library installed
/// (`rustup target add <triple>`; macOS app builds are universal, so both
/// `aarch64-apple-darwin` and `x86_64-apple-darwin`). Windows builds use
/// the MSVC toolchain (Visual Studio's C++ build tools); Linux builds need
/// a C compiler and, for the audio library, ALSA's headers
/// (`libasound2-dev`).
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// Builds [crate] (a directory of the hook's package holding `Cargo.toml`)
/// in release mode and adds its dynamic library [library] (the crate's
/// `[lib] name`) as the code asset `package:<package>/<assetName>`.
///
/// [extraSources]: package-relative files or directories outside the crate
/// that its build reads (vendored C its `build.rs` compiles); a change to
/// any reruns the hook, as a change to the crate's own sources does.
Future<void> buildCargoLibrary(
  BuildInput input,
  BuildOutputBuilder output, {
  required String crate,
  required String library,
  required String assetName,
  List<String> extraSources = const [],
}) async {
  if (!input.config.buildCodeAssets) return;
  final code = input.config.code;
  final triple = rustTriple(code.targetOS, code.targetArchitecture);
  final crateDir = input.packageRoot.resolve(
    crate.endsWith('/') ? crate : '$crate/',
  );
  // One cargo target dir per target triple, shared by every config of this
  // package that builds it (cargo rebuilds incrementally). Not one for all
  // triples: Flutter's universal macOS build runs the arm64 and x86_64
  // hooks at the same time, and two cargo processes with different
  // --target race on the shared host artifacts (a proc-macro one of them
  // was still writing: "can't find crate for `rustversion`").
  final targetDir = input.outputDirectoryShared.resolve('cargo/$triple/');
  final cargo = _findCargo();
  // A clean environment: an Xcode build's own variables (SDKROOT, LD,
  // ARCHS, deployment targets…) broke rustc's link; rustup needs HOME (or
  // its own homes) and the linker /usr/bin. Windows keeps what rustc and
  // the cc crate use to find Visual Studio's linker and compiler; Linux
  // keeps the caller's PATH (its C compiler) and pkg-config's paths.
  final parent = Platform.environment;
  final cargoDir = File(cargo).parent.path;
  final env = <String, String>{
    'PATH': switch (Platform.operatingSystem) {
      'macos' => '$cargoDir:/usr/bin:/bin:/usr/sbin:/sbin',
      'windows' => '$cargoDir;${parent['PATH'] ?? ''}',
      _ => '$cargoDir:${parent['PATH'] ?? '/usr/bin:/bin'}',
    },
    for (final k in [
      'HOME',
      'TMPDIR',
      'RUSTUP_HOME',
      'CARGO_HOME',
      'RUSTUP_TOOLCHAIN',
      'SYSTEMROOT',
      'TEMP',
      'TMP',
      if (Platform.isWindows) ...[
        'USERPROFILE',
        'LOCALAPPDATA',
        'APPDATA',
        'ProgramData',
        'ProgramFiles',
        'ProgramFiles(x86)',
        'ProgramW6432',
        'windir',
        'SystemDrive',
        'ComSpec',
        'PATHEXT',
        'NUMBER_OF_PROCESSORS',
        'PROCESSOR_ARCHITECTURE',
      ],
      if (Platform.isLinux) ...['PKG_CONFIG_PATH', 'PKG_CONFIG_SYSROOT_DIR'],
    ])
      if (parent[k] case final v?) k: v,
    // The app's minimum for rustc and for the C a crate's build.rs
    // compiles (the cc crate reads it; without it cc targeted the SDK's
    // own version).
    if (code.targetOS == OS.macOS)
      'MACOSX_DEPLOYMENT_TARGET': '${code.macOS.targetVersion}.0',
  };

  final fileName = code.targetOS.libraryFileName(
    library,
    DynamicLoadingBundled(),
  );
  final result = await Process.run(
    cargo,
    [
      'rustc',
      '--release',
      '--lib',
      '--target',
      triple,
      '--manifest-path',
      crateDir.resolve('Cargo.toml').toFilePath(),
      '--target-dir',
      targetDir.toFilePath(),
      if (code.targetOS == OS.macOS) ...[
        '--',
        // No strip pass: Xcode 27's strip (which the release profile's
        // default strip=debuginfo runs) leaves the LINKEDIT string pool
        // 4-byte aligned whenever the indirect symbol table has an odd
        // count, and dyld refuses the dylib ("mis-aligned LINKEDIT string
        // pool", 2026-10-16). There is no debug info to strip (debug =
        // false).
        '-C',
        'strip=none',
        // Loaded from the app's frameworks, not from cargo's target dir; room
        // for Flutter to rewrite the install name.
        '-C',
        'link-arg=-Wl,-install_name,@rpath/$fileName',
        '-C',
        'link-arg=-Wl,-headerpad_max_install_names',
      ],
    ],
    environment: env,
    includeParentEnvironment: false,
  );
  if (result.exitCode != 0) {
    throw ProcessException(
      cargo,
      ['rustc', '--target', triple],
      'cargo failed for $crate ($triple):\n${result.stdout}\n${result.stderr}',
      result.exitCode,
    );
  }
  final built = File.fromUri(targetDir.resolve('$triple/release/$fileName'));
  // A per-config copy: assets of different configs never share a file.
  final shipped = File.fromUri(input.outputDirectory.resolve(fileName));
  built.copySync(shipped.path);
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: assetName,
      linkMode: DynamicLoadingBundled(),
      file: shipped.uri,
    ),
  );
  output.dependencies.addAll(_sources(crateDir));
  for (final extra in extraSources) {
    final uri = input.packageRoot.resolve(extra);
    final dir = Directory.fromUri(uri);
    if (dir.existsSync()) {
      output.dependencies.addAll([
        for (final f in dir.listSync(recursive: true))
          if (f is File) f.uri,
      ]);
    } else {
      output.dependencies.add(uri);
    }
  }
}

/// Rust's target triple for a code asset target.
String rustTriple(OS os, Architecture arch) => switch ((os, arch)) {
  (OS.macOS, Architecture.arm64) => 'aarch64-apple-darwin',
  (OS.macOS, Architecture.x64) => 'x86_64-apple-darwin',
  (OS.linux, Architecture.arm64) => 'aarch64-unknown-linux-gnu',
  (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
  (OS.windows, Architecture.arm64) => 'aarch64-pc-windows-msvc',
  (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
  _ => throw UnsupportedError('no Rust target for $os/$arch'),
};

String _findCargo() {
  final env = Platform.environment['CARGO'];
  if (env != null && File(env).existsSync()) return env;
  final exe = Platform.isWindows ? 'cargo.exe' : 'cargo';
  final sep = Platform.isWindows ? ';' : ':';
  for (final dir in (Platform.environment['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    final f = File('$dir${Platform.pathSeparator}$exe');
    if (f.existsSync()) return f.path;
  }
  final home =
      Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? '';
  final rustup = File(
    [home, '.cargo', 'bin', exe].join(Platform.pathSeparator),
  );
  if (rustup.existsSync()) return rustup.path;
  throw StateError('cargo not found (set CARGO, or install rustup)');
}

/// The crate's manifest, lock file, build script and sources: a change to any
/// reruns the hook.
List<Uri> _sources(Uri crateDir) => [
  for (final name in ['Cargo.toml', 'Cargo.lock', 'build.rs'])
    if (File.fromUri(crateDir.resolve(name)).existsSync())
      crateDir.resolve(name),
  for (final f in Directory.fromUri(
    crateDir.resolve('src/'),
  ).listSync(recursive: true))
    if (f is File && f.path.endsWith('.rs')) f.uri,
];
