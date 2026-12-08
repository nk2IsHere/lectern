// The menu's files of each install, which the setup draws its look with and
// the main menu reads before a season is converted: the fonts, textures,
// sounds and the records of the menu's texts, in `setup/ui/s<n>/` of the
// data folder.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/game_catalog.dart' show readCatalog;
import '../menu/menu_kit.dart' show MenuAudio, menuTextures, uiModDir;
import '../menu/menu_look.dart' show seasonOneFont;
import '../menu/menu_volumes.dart';
import 'tool_path.dart';

/// The folder of the menu's files of both seasons in the data folder.
String setupUiDir() => mcsmPath('setup/ui');

/// The folder of the menu's files of [season], 1 or 2, in [root], by
/// default [setupUiDir].
String setupMenuDir(int season, [String? root]) =>
    '${root ?? setupUiDir()}/s$season';

/// The textures of the setup's screens: the kit's own, the pads' glyphs
/// and the backdrop.
final setupTextures = [
  ...UiSkin.textures,
  ...uiPadGlyphTextures,
  setupBackdrop,
];

/// The key art of S2's first episode, the backdrop of the setup's screens.
const setupBackdrop = 'ui_carouselDisplay_imageEpisode1';

/// S1's fonts, Mojang Bitmap in three sizes, which the look of S1 alone
/// draws every text in.
const seasonOneFonts = [
  'mojangBitmap_big',
  'mojangBitmap_medium',
  'mojangBitmap_small',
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
    {'season': 's2', 'textures': _setupTextures, 'menu': menuFilesVersion} => 2,
    {'season': 's1', 'textures': _setupTextures, 'menu': menuFilesVersion} => 1,
    _ => null,
  };
}

/// The seasons whose menu's files are made in [root], by default
/// [setupUiDir].
Set<int> madeMenuSeasons([String? root]) => {
  for (final s in const [1, 2])
    if (setupLookSeason(setupMenuDir(s, root)) == s) s,
};

/// The folder of the setup's look in [root]: S2's menu's files when they
/// are made, else S1's, else null.
String? setupLookDir([String? root]) {
  final made = madeMenuSeasons(root);
  for (final s in const [2, 1]) {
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

/// The install that the setup's look comes from: S2's when it is usable,
/// else S1's, else none.
InstallReport? setupLookSource(List<InstallReport> installs) =>
    installs.where((r) => r.usable && r.season?.season == 's2').firstOrNull ??
    installs.where((r) => r.usable && r.season?.season == 's1').firstOrNull;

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
  final s2 = install.season?.season == 's2';
  final out = setupMenuDir(s2 ? 2 : 1, base);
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
    if (!s2) '--fonts=${seasonOneFonts.join(',')}',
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
  if (current != null &&
      current.slice == root &&
      current.seasonOne == (season == 1)) {
    return current;
  }
  return MenuAudio(
    root!,
    owner: 'the setup',
    log: log,
    muted: muted,
    seasonOne: season == 1,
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

/// The assets of the setup's look in [dir], by default [setupLookDir]. S2's
/// draws as the menu does.
/// S1's draws every text in Mojang Bitmap over our own kit's textures.
/// Without either, the setup draws with our own kit and [ownFont]. [mods]
/// is the UI mod's folder, with our kit in `made/`, the pads' glyphs in
/// `s2/` and our episode art in `s1/`.
Future<UiAssets> loadSetupLook({String? dir, String? mods}) async {
  final root = dir ?? setupLookDir() ?? setupMenuDir(2);
  final ui = mods ?? uiModDir();
  final own = [
    if (ui != null) ...['$ui/made', '$ui/s2', '$ui/s1'],
  ];
  final textures = [...setupTextures, ownBackdrop];
  return switch (setupLookSeason(root)) {
    2 => UiAssets.load(root, textures: textures, fallbacks: own),
    1 => UiAssets.load(
      root,
      textures: textures,
      fallbacks: own,
      fontFallback: seasonOneFont,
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

/// Our own art of S1's first episode, the backdrop of the setup's screens
/// in every look but S2's.
const ownBackdrop = 'episode_art_ep101';

/// The backdrop of the setup's screens in the look of [assets].
String setupBackdropOf(UiAssets assets) =>
    assets.image(setupBackdrop) != null ? setupBackdrop : ownBackdrop;

/// Deletes the menu's files of each season of [root] whose first episode
/// the game folder [game] holds, whose menu then reads the season. Returns
/// the seasons deleted.
List<int> pruneMenuFiles({String? root, String? game}) {
  final catalog = readCatalog(game);
  final gone = <int>[];
  for (final s in const [1, 2]) {
    final dir = Directory(setupMenuDir(s, root));
    if (!(catalog[s]?.any((e) => e.isEpisode) ?? false)) continue;
    if (!dir.existsSync()) continue;
    dir.deleteSync(recursive: true);
    gone.add(s);
  }
  return gone;
}
