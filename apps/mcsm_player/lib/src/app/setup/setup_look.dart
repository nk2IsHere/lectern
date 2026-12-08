// The menu's files of each install, which the setup draws its look with and
// the main menu reads before a season is converted: the fonts, textures,
// sounds and the records of the menu's texts, in `setup/ui/<season>/` of
// the data folder.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/game_catalog.dart' show readCatalog;
import '../menu/menu_kit.dart' show MenuAudio, menuTextures, uiModDir;
import '../menu/menu_look.dart';
import '../menu/menu_volumes.dart';
import 'tool_path.dart';

/// The folder of the menu's files of both seasons in the data folder.
String setupUiDir() => mcsmPath('setup/ui');

/// The folder of the menu's files of the season numbered [season] in
/// [root], by default [setupUiDir].
String setupMenuDir(int season, [String? root]) =>
    '${root ?? setupUiDir()}/${gameDeclarations().seasonAt(season)!.id}';

/// The textures of the setup's screens: the kit's own, the pads' glyphs
/// and the looks' stills, which are the setup's backdrops.
List<String> get setupTextures => [
  ...UiSkin.textures,
  ...uiPadGlyphTextures,
  for (final l in MenuLook.values) l.ui.still,
];

/// The version of the menu's files that this player reads, as `mcsm setup
/// ui` records it in `ui.json` (setupMenuVersion of the tool).
const menuFilesVersion = 1;

/// The season whose menu's files [dir] holds, or null when it holds none,
/// holds them in the PNGs of an older player or without the menu's records
/// of this player.
int? setupLookSeason([String? dir]) {
  final d = dir ?? setupLookDir();
  if (d == null) return null;
  return switch (_record(d)) {
    {
      'season': final String id,
      'textures': _setupTextures,
      'menu': menuFilesVersion,
    } =>
      switch (gameDeclarations().seasonNumber(id)) {
        0 => null,
        final n => n,
      },
    _ => null,
  };
}

/// The seasons whose menu's files are made in [root], by default
/// [setupUiDir].
Set<int> madeMenuSeasons([String? root]) => {
  for (final s in MenuLook.seasons)
    if (setupLookSeason(setupMenuDir(s, root)) == s) s,
};

/// The folder of the setup's look in [root]: the menu's files of the first
/// season in the order of the looks whose files are made, else null.
String? setupLookDir([String? root]) {
  final made = madeMenuSeasons(root);
  for (final s in MenuLook.seasons) {
    if (made.contains(s)) return setupMenuDir(s, root);
  }
  return null;
}

Object? _record(String dir) {
  try {
    return jsonDecode(File('$dir/ui.json').readAsStringSync());
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// The install that the setup's look comes from: the first usable one in
/// the order of the looks' seasons, else none.
InstallReport? setupLookSource(List<InstallReport> installs) => [
  for (final s in MenuLook.seasons)
    ?installs
        .where(
          (r) =>
              r.usable &&
              r.season?.season == gameDeclarations().seasonAt(s)!.id,
        )
        .firstOrNull,
].firstOrNull;

/// Writes the menu's files of [install] into its season's folder of
/// [root] ([setupMenuDir]) with the `mcsm` tool at [tool], unless the folder
/// already holds them from that install. [progress] gets each line of the
/// tool as it comes. Returns null when done, else the tool's last lines.
Future<String?> makeMenuFiles(
  InstallReport install, {
  String? root,
  String? tool,
  void Function(String line)? progress,
}) async {
  final base = root ?? setupUiDir();
  final season = gameDeclarations().seasonNumber(install.season!.season);
  final fonts = MenuLook.ofSeason(season)?.ui.fonts ?? const [];
  final out = setupMenuDir(season, base);
  _dropOldLook(base);
  if (_madeFrom(out) == install.dir) return null;
  final exe = tool ?? mcsmToolPath();
  if (exe == null) return 'the mcsm tool was not found';
  final p = await Process.start(exe, [
    'setup',
    'ui',
    install.dir,
    '--out=$out',
    '--textures=${menuTextures.join(',')}',
    if (fonts.isNotEmpty) '--fonts=${fonts.join(',')}',
    '--audio',
    '--menu',
  ]);
  final lines = <String>[];
  void take(String l) {
    lines.add(l);
    progress?.call(l);
  }

  final read = [
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    p.stderr.transform(utf8.decoder).transform(const LineSplitter()),
  ].map((s) => s.forEach(take));
  final code = await p.exitCode.timeout(
    const Duration(minutes: 10),
    onTimeout: () {
      p.kill();
      return -1;
    },
  );
  await Future.wait(read);
  if (code == 0) return null;
  return lines.skip(lines.length > 5 ? lines.length - 5 : 0).join('\n');
}

/// Deletes the look of an older player from [root], one season's files
/// directly in the folder.
void _dropOldLook(String root) {
  final record = File('$root/ui.json');
  if (!record.existsSync()) return;
  for (final d in const ['audio', 'textures', 'fonts']) {
    final dir = Directory('$root/$d');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
  record.deleteSync();
}

/// The sounds of the setup's look in [dir], or null when it holds none.
/// They play at [volumes] and their output logs to [log]. Returns [current]
/// when it plays the sounds of the same look.
MenuAudio? setupLookAudio({
  String? dir,
  bool muted = false,
  MenuVolumes? volumes,
  MenuAudio? current,
  void Function(String)? log,
}) {
  final root = dir ?? setupLookDir();
  final season = root == null ? null : setupLookSeason(root);
  if (season == null || !File('$root/audio/events.json').existsSync()) {
    return null;
  }
  final look = MenuLook.ofSeason(season);
  if (current != null && current.slice == root && current.look == look) {
    return current;
  }
  return MenuAudio(
    root!,
    owner: 'the setup',
    log: log,
    muted: muted,
    look: look,
    volumes: volumes ?? MenuVolumes.shared,
  );
}

/// The form of the textures of a setup's look that this player reads, as
/// its `ui.json` records it.
const _setupTextures = 'ktx2';

String? _madeFrom(String dir) => switch (_record(dir)) {
  {
    'from': final String from,
    'textures': _setupTextures,
    'menu': menuFilesVersion,
  } =>
    from,
  _ => null,
};

/// The assets of the setup's look in [dir], by default [setupLookDir]. A
/// season's menu's files draw as the menu does in the season's look, with
/// its fonts. Without any, the setup draws with our own kit and [ownFont].
/// [mods] is the UI mod's folder, with our kit in `made/` and the seasons'
/// own art in their folders.
Future<UiAssets> loadSetupLook({String? dir, String? mods}) async {
  final root = dir ?? setupLookDir() ?? setupMenuDir(MenuLook.kit.number);
  final ui = mods ?? uiModDir();
  final own = [
    if (ui != null) ...[
      '$ui/made',
      for (final s in MenuLook.seasons)
        '$ui/${gameDeclarations().seasonAt(s)!.id}',
    ],
  ];
  final textures = setupTextures;
  return switch (setupLookSeason(root)) {
    final s? => UiAssets.load(
      root,
      textures: textures,
      fallbacks: own,
      fontFallback: MenuLook.ofSeason(s)?.fontFallback,
    ),
    _ when own.isNotEmpty => UiAssets.load(
      own.first,
      textures: textures,
      fallbacks: own.skip(1).toList(),
      textFamily: ownFont,
    ),
    _ => Future.value(UiAssets.empty(textFamily: ownFont)),
  };
}

/// The family of the app's font that our own kit draws its texts in.
const ownFont = 'Monocraft';

/// The backdrop of the setup's screens in the look of [assets]: the first
/// look's still that [assets] holds, else the last look's.
String setupBackdropOf(UiAssets assets) => [
  for (final l in MenuLook.values) l.ui.still,
].firstWhere((t) => assets.image(t) != null, orElse: () => ownBackdrop);

/// The setup's backdrop before its look is loaded, the last look's still.
String get ownBackdrop => MenuLook.values.last.ui.still;

/// Deletes the menu's files of each season of [root] whose first episode
/// the game folder [game] holds, whose menu then reads the season. Returns
/// the seasons deleted.
List<int> pruneMenuFiles({String? root, String? game}) {
  final catalog = readCatalog(game);
  final gone = <int>[];
  for (final s in [
    for (var n = 1; n <= gameDeclarations().seasons.length; n++) n,
  ]) {
    final dir = Directory(setupMenuDir(s, root));
    if (!(catalog[s]?.any((e) => e.isEpisode) ?? false)) continue;
    if (!dir.existsSync()) continue;
    dir.deleteSync(recursive: true);
    gone.add(s);
  }
  return gone;
}
