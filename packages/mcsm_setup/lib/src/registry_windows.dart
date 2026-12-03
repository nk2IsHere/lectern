import 'package:win32_registry/win32_registry.dart';

import 'host.dart';

/// The registry of this Windows computer, read only.
final class WindowsRegistry implements RegistryReader {
  const WindowsRegistry();

  @override
  String? value(String key, String name) =>
      _open<String?>(key, (k) => k.getStringValue(name));

  @override
  List<String> subkeys(String key) =>
      _open(key, (k) => k.subkeyNames.toList()) ?? const [];

  static T? _open<T>(String key, T Function(RegistryKey) read) {
    final at = key.indexOf(r'\');
    final hive = switch (key.substring(0, at < 0 ? key.length : at)) {
      'HKLM' => RegistryHive.localMachine,
      'HKCU' => RegistryHive.currentUser,
      _ => throw ArgumentError.value(key, 'key', 'not under HKLM or HKCU'),
    };
    final RegistryKey k;
    try {
      k = Registry.openPath(hive, path: at < 0 ? '' : key.substring(at + 1));
    } on Exception {
      return null;
    }
    try {
      return read(k);
    } on Exception {
      return null;
    } finally {
      k.close();
    }
  }
}
