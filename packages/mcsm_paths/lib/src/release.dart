import 'dart:convert';
import 'dart:io';

import 'slashed.dart';

/// A release bundle of the player: the app, its tools and the files that the
/// tools and the player read at run time, with `bundle.json` that marks it.
/// [resources] keeps the repository's relative paths, such as `mods/ui`.
///
/// | Part | macOS | Windows and Linux |
/// |---|---|---|
/// | The player | `<App>.app/Contents/MacOS/` | `<root>/` |
/// | [resources]: `bundle.json`, `mods/`, shader sources | `Contents/Resources/` | `<root>/data/` |
/// | [tools]: `bin/` with `mcsm` and `impellerc` | `Contents/Helpers/` | `<root>/tools/` |
/// | The tool's `bin/` and `lib/` | `Contents/Helpers/<arm64 or x86_64>/`, started by `Helpers/bin/mcsm` | `<root>/tools/` |
final class McsmRelease {
  McsmRelease._(this.resources, this.tools, this.info);

  /// The folder with `bundle.json`, the mods and the shader sources.
  final String resources;

  /// The folder with `bin/` and `lib/` of the tools.
  final String tools;

  /// The contents of `bundle.json`: `version`, `commit`, `engine`, `target`.
  final Map<String, Object?> info;

  /// The name of the file that marks a release in [resources].
  static const infoFile = 'bundle.json';

  /// The player's version, such as `0.1.0`.
  String get version => '${info['version'] ?? ''}';

  /// The commit of mcsm that the release was built from.
  String get commit => '${info['commit'] ?? ''}';

  /// The release that holds the running program, or null outside one.
  static final McsmRelease? current = find();

  /// The path of the bundled tool [name] in `bin/` of [tools], with `.exe`
  /// on Windows, or null when the release lacks it.
  String? tool(String name, {bool? windows}) {
    final exe = (windows ?? Platform.isWindows) ? '$name.exe' : name;
    final f = '$tools/bin/$exe';
    return File(f).existsSync() ? f : null;
  }

  /// Finds the release that holds [executable] (default: the running
  /// program), the player's or a tool's. Returns null when no `bundle.json`
  /// is in its place.
  static McsmRelease? find({String? executable}) {
    final exe = slashed(executable ?? Platform.resolvedExecutable);
    final dir = exe.substring(0, exe.lastIndexOf('/').clamp(0, exe.length));
    final String resources, tools;
    final mac = RegExp(
      r'^(.*\.app/Contents)/(MacOS|Helpers/bin|Helpers/(arm64|x86_64)/bin)$',
    );
    if (mac.firstMatch(dir) case final m?) {
      resources = '${m[1]}/Resources';
      tools = '${m[1]}/Helpers';
    } else {
      final root = dir.endsWith('/tools/bin')
          ? dir.substring(0, dir.length - '/tools/bin'.length)
          : dir;
      resources = '$root/data';
      tools = '$root/tools';
    }
    final f = File('$resources/$infoFile');
    if (!f.existsSync()) return null;
    try {
      final j = jsonDecode(f.readAsStringSync());
      return McsmRelease._(
        resources,
        tools,
        j is Map<String, Object?> ? j : const {},
      );
    } on FormatException {
      return McsmRelease._(resources, tools, const {});
    }
  }
}
