import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show gameProfiles;
import 'package:mcsm_setup/mcsm_setup.dart';

/// A season's install and the place it was found by, such as `--s1` or
/// `Steam`.
typedef FoundInstall = ({String dir, String by});

/// The install of each of [seasons], declared season ids such as `s1`, the
/// first of these places that holds it. They are the option [flags]
/// (`--<season>=`), the variable `MCSM_<SEASON>` of [env], the setup's
/// [settings] file (`settings.json` of the data folder, its `installs`),
/// `$MCSM_INSTALLS/<season>`, the stores' installs that pass the setup's
/// checks ([search], [findInstalls] of this computer by default) and
/// `<season>/` beside the [repo]. A folder given by an option, a variable
/// or the settings must hold its season, else [InstallError]. A season that
/// no place holds is left out.
Future<Map<String, FoundInstall>> findSeasonInstalls(
  Iterable<String> seasons, {
  Map<String, String?> flags = const {},
  Map<String, String>? env,
  String? settings,
  String? repo,
  Future<List<FoundInstall>> Function(String season)? search,
}) async {
  final e = env ?? Platform.environment;
  final fromSettings = _settingsInstalls(settings);
  final found = <String, FoundInstall>{};
  for (final season in seasons) {
    final given = [
      (flags[season], '--$season'),
      (e['MCSM_${season.toUpperCase()}'], 'MCSM_${season.toUpperCase()}'),
      (fromSettings[season], 'settings.json'),
    ];
    FoundInstall? pick;
    for (final (dir, by) in given) {
      if (dir == null || dir.isEmpty) continue;
      if (readGameFolder(dir)?.season.season != season) {
        throw InstallError('$by gives $dir, which holds no $season install.');
      }
      pick = (dir: dir, by: by);
      break;
    }
    if (pick == null) {
      if (e['MCSM_INSTALLS'] case final i? when i.isNotEmpty) {
        if (readGameFolder('$i/$season')?.season.season == season) {
          pick = (dir: '$i/$season', by: 'MCSM_INSTALLS');
        }
      }
    }
    if (pick == null) {
      final stores = await (search ?? _searchStores)(season);
      if (stores.isNotEmpty) pick = stores.first;
    }
    if (pick == null && repo != null) {
      if (readGameFolder('$repo/$season')?.season.season == season) {
        pick = (dir: '$repo/$season', by: 'the checkout');
      }
    }
    if (pick != null) found[season] = pick;
  }
  return found;
}

/// The install that the shorthand [arg] of a command, a declared season's
/// id such as `s1`, stands for, by the places of [findSeasonInstalls] without the options and
/// without the setup's checks of the stores' installs, or [arg] itself
/// for any other argument.
String installOf(
  String arg, {
  Map<String, String>? env,
  String? settings,
  String? repo,
}) {
  if (!gameProfiles().any((p) => p.season == arg)) return arg;
  final e = env ?? Platform.environment;
  final up = arg.toUpperCase();
  bool holds(String? dir) =>
      dir != null &&
      dir.isNotEmpty &&
      readGameFolder(dir)?.season.season == arg;
  for (final dir in [
    e['MCSM_$up'],
    _settingsInstalls(settings)[arg],
    if (e['MCSM_INSTALLS'] case final i? when i.isNotEmpty) '$i/$arg',
  ]) {
    if (holds(dir)) return dir!;
  }
  for (final c in findInstalls(SetupHost.current())) {
    if (c.store != Store.folder && c.folder.season.season == arg) return c.dir;
  }
  if (repo != null && holds('$repo/$arg')) return '$repo/$arg';
  return arg;
}

/// A folder given for a season that holds no install of it.
final class InstallError implements Exception {
  InstallError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The installs of [season] in the stores' places of this computer that
/// pass the setup's checks, each with its store.
Future<List<FoundInstall>> _searchStores(String season) async => [
  for (final c in findInstalls(SetupHost.current()))
    if (c.store != Store.folder && c.folder.season.season == season)
      if ((await checkInstall(c.dir)).usable) (dir: c.dir, by: c.store.label),
];

Map<String, String> _settingsInstalls(String? path) {
  if (path == null) return const {};
  try {
    final json = jsonDecode(File(path).readAsStringSync());
    final i = json is Map ? json['installs'] : null;
    return {
      if (i is Map)
        for (final MapEntry(:key, :value) in i.entries)
          if (value is String) '$key': value,
    };
  } on FileSystemException {
    return const {};
  } on FormatException {
    return const {};
  }
}
