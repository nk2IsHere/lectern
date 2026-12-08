import 'dart:io';

import 'registry_windows.dart';

/// The operating systems whose stores the search knows.
enum SetupOs { macos, windows, linux }

/// The values of the registry that the search reads on Windows.
abstract interface class RegistryReader {
  /// The string [name] of [key], such as `HKLM\SOFTWARE\Valve\Steam`, or null.
  String? value(String key, String name);

  /// The names of the subkeys of [key], empty when it is missing.
  List<String> subkeys(String key);
}

/// A registry without keys, the registry of macOS and Linux.
final class NoRegistry implements RegistryReader {
  const NoRegistry();

  @override
  String? value(String key, String name) => null;

  @override
  List<String> subkeys(String key) => const [];
}

/// The computer that the search looks at, with its OS, the home folder, the
/// environment, the registry and the folders of a Windows install. Tests give
/// each a folder of a synthetic tree.
final class SetupHost {
  const SetupHost({
    required this.os,
    required this.home,
    this.env = const {},
    this.registry = const NoRegistry(),
    this.checkout,
    this.systemDrive = 'C:',
    this.programFiles = 'C:/Program Files',
    this.programFilesX86 = 'C:/Program Files (x86)',
    this.applications = '/Applications',
  });

  /// The host this process runs on. [checkout] is the mcsm repository that
  /// holds an install in the folder of each season's id, when the player
  /// runs from one.
  factory SetupHost.current({String? checkout}) {
    final env = Platform.environment;
    final os = Platform.isWindows
        ? SetupOs.windows
        : Platform.isMacOS
        ? SetupOs.macos
        : SetupOs.linux;
    String fwd(String p) => p.replaceAll(r'\', '/');
    return SetupHost(
      os: os,
      home: fwd(
        (os == SetupOs.windows ? env['USERPROFILE'] : env['HOME']) ?? '',
      ),
      env: env,
      registry: os == SetupOs.windows
          ? const WindowsRegistry()
          : const NoRegistry(),
      checkout: checkout == null ? null : fwd(checkout),
      systemDrive: env['SystemDrive'] ?? 'C:',
      programFiles: fwd(env['ProgramFiles'] ?? 'C:/Program Files'),
      programFilesX86: fwd(
        env['ProgramFiles(x86)'] ?? 'C:/Program Files (x86)',
      ),
    );
  }

  final SetupOs os;

  /// The home folder of the account, with forward slashes.
  final String home;
  final Map<String, String> env;
  final RegistryReader registry;
  final String? checkout;

  /// Windows' system drive, such as `C:`.
  final String systemDrive;
  final String programFiles;
  final String programFilesX86;

  /// The folder of macOS's apps.
  final String applications;
}
