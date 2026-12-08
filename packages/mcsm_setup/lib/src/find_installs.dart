import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show gameProfiles;

import 'game_folder.dart';
import 'host.dart';
import 'vdf.dart';

/// The store that an install was found in.
enum Store {
  steam('Steam'),
  gog('GOG'),
  telltale('Telltale'),
  lutris('Lutris'),

  /// A folder that the player chose, `$MCSM_INSTALLS` or the checkout's.
  folder('a folder');

  const Store(this.label);

  /// The store's name as the setup shows it.
  final String label;
}

/// A folder that holds a season, with the store it was found in.
final class InstallCandidate {
  const InstallCandidate(this.folder, this.store);

  final GameFolder folder;
  final Store store;

  String get dir => folder.dir;
}

/// Searches the places of the stores on [host] for installs of the declared
/// seasons. The stores come in the order Steam, GOG, Telltale's own
/// installer, the Wine prefixes and CrossOver bottles, Lutris,
/// `$MCSM_INSTALLS` and the checkout's folder of each season's id. A folder
/// found twice keeps its first store.
List<InstallCandidate> findInstalls(SetupHost host) {
  final found = <InstallCandidate>[];
  final seen = <String>{};
  void add(String dir, Store store) {
    final d = dir.replaceAll(r'\', '/');
    final key = _canonical(d, host.os);
    if (!seen.add(key)) return;
    final f = readGameFolder(d);
    if (f != null) found.add(InstallCandidate(f, store));
  }

  void each(String parent, Store store) {
    for (final c in childrenOf(parent).values) {
      if (c is Directory) add(c.path, store);
    }
  }

  void steam(String root) {
    for (final library in _steamLibraries(root)) {
      final apps = childrenOf(library)['steamapps'];
      if (apps == null) continue;
      final common = childrenOf(apps.path)['common'];
      if (common != null) each(common.path, Store.steam);
    }
  }

  // The stores' default folders under a Windows drive or a prefix's drive_c.
  void drive(String root, {String? programFiles, String? programFilesX86}) {
    final x86 = programFilesX86 ?? '$root/Program Files (x86)';
    final x64 = programFiles ?? '$root/Program Files';
    steam('$x86/Steam');
    steam('$x64/Steam');
    each('$root/GOG Games', Store.gog);
    each('$x86/GOG Galaxy/Games', Store.gog);
    each('$x86/Telltale Games', Store.telltale);
    each('$x64/Telltale Games', Store.telltale);
  }

  void prefixes(String parent) {
    for (final p in childrenOf(parent).values) {
      if (p is Directory) drive('${p.path.replaceAll(r'\', '/')}/drive_c');
    }
  }

  final home = host.home;
  switch (host.os) {
    case SetupOs.windows:
      final r = host.registry;
      for (final s in [
        r.value(r'HKCU\Software\Valve\Steam', 'SteamPath'),
        r.value(r'HKLM\SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath'),
      ]) {
        if (s != null) steam(s.replaceAll(r'\', '/'));
      }
      const gog = r'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games';
      for (final id in r.subkeys(gog)) {
        if (r.value('$gog\\$id', 'path') case final p?) add(p, Store.gog);
      }
      drive(
        host.systemDrive,
        programFiles: host.programFiles,
        programFilesX86: host.programFilesX86,
      );
    case SetupOs.linux:
      steam('$home/.steam/steam');
      steam('$home/.local/share/Steam');
      steam('$home/.var/app/com.valvesoftware.Steam/.local/share/Steam');
      _heroic(home, [
        '$home/.config/heroic',
        '$home/.var/app/com.heroicgameslauncher.hgl/config/heroic',
      ], add);
      drive('$home/.wine/drive_c');
      prefixes('$home/.cxoffice');
      for (final g in childrenOf('$home/Games').values) {
        if (g is! Directory) continue;
        final dir = g.path.replaceAll(r'\', '/');
        add(dir, Store.lutris);
        drive('$dir/drive_c');
      }
    case SetupOs.macos:
      steam('$home/Library/Application Support/Steam');
      _heroic(home, ['$home/Library/Application Support/heroic'], add);
      drive('$home/.wine/drive_c');
      prefixes('$home/Library/Application Support/CrossOver/Bottles');
      for (final apps in [host.applications, '$home/Applications']) {
        for (final MapEntry(:key, :value) in childrenOf(apps).entries) {
          if (key.endsWith('.app') &&
              gameProfiles().any(
                (p) =>
                    p.macApp != null && key.startsWith(p.macApp!.toLowerCase()),
              )) {
            add(value.path, Store.folder);
          }
        }
      }
  }
  for (final base in [?host.env['MCSM_INSTALLS'], ?host.checkout]) {
    for (final p in gameProfiles()) {
      add('$base/${p.season}', Store.folder);
    }
  }
  return found;
}

/// Steam's own library and every library its `libraryfolders.vdf` lists.
List<String> _steamLibraries(String root) {
  final apps = childrenOf(root)['steamapps'];
  if (apps == null) return const [];
  final vdf = childrenOf(apps.path)['libraryfolders.vdf'];
  final listed = <String>[];
  if (vdf is File) {
    try {
      listed.addAll(steamLibraryPaths(vdf.readAsStringSync()));
    } on FileSystemException {
      // An unreadable list leaves Steam's own library.
    }
  }
  return [root, ...listed];
}

/// Adds Heroic's GOG installs, every folder of `~/Games/Heroic` and every
/// `install_path` of its `gog_store/installed.json` in each of [configs].
void _heroic(
  String home,
  List<String> configs,
  void Function(String dir, Store store) add,
) {
  for (final c in childrenOf('$home/Games/Heroic').values) {
    if (c is Directory) add(c.path, Store.gog);
  }
  for (final config in configs) {
    final f = File('$config/gog_store/installed.json');
    if (!f.existsSync()) continue;
    try {
      final json = jsonDecode(f.readAsStringSync());
      final list = json is Map ? json['installed'] : null;
      for (final e in list is List ? list : const []) {
        if (e is Map) {
          if (e['install_path'] case final String p) add(p, Store.gog);
        }
      }
    } on FormatException {
      continue;
    } on FileSystemException {
      continue;
    }
  }
}

/// [dir] in the form that two spellings of one folder share, with its links
/// resolved and in lower case on Windows.
String _canonical(String dir, SetupOs os) {
  var d = dir;
  try {
    d = Directory(dir).resolveSymbolicLinksSync().replaceAll(r'\', '/');
  } on FileSystemException {
    // A missing folder keeps its spelling.
  }
  return os == SetupOs.windows ? d.toLowerCase() : d;
}
