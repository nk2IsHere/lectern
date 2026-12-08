// The look of the setup before the game folder exists: the fonts and
// textures read from an install into `setup/ui/` of the data folder.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/menu_kit.dart' show MenuAudio, uiModDir;
import '../menu/menu_look.dart' show seasonOneFont;
import '../menu/menu_volumes.dart';
import 'tool_path.dart';

/// The folder of the setup's look in the data folder.
String setupUiDir() => mcsmPath('setup/ui');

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

/// The season whose files the setup's look in [dir] holds, or null when
/// it holds none or holds them in the PNGs of an older player.
int? setupLookSeason([String? dir]) {
  try {
    final json = jsonDecode(
      File('${dir ?? setupUiDir()}/ui.json').readAsStringSync(),
    );
    return switch (json) {
      {'season': 's2', 'textures': _setupTextures} => 2,
      {'season': 's1', 'textures': _setupTextures} => 1,
      _ => null,
    };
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

/// Writes the setup's look from [install] into [dir] with the `mcsm` tool
/// at [tool], unless the look there already comes from that install. The
/// look holds the sound banks of the install's menu. [progress] gets each
/// line of the tool as it comes. Returns null when done, else the tool's
/// last lines.
Future<String?> makeSetupLook(
  InstallReport install, {
  String? dir,
  String? tool,
  void Function(String line)? progress,
}) async {
  final out = dir ?? setupUiDir();
  final s2 = install.season?.season == 's2';
  if (_madeFrom(out) == install.dir) return null;
  final exe = tool ?? mcsmToolPath();
  if (exe == null) return 'the mcsm tool was not found';
  final p = await Process.start(exe, [
    'setup',
    'ui',
    install.dir,
    '--out=$out',
    if (s2) '--textures=${setupTextures.join(',')}',
    if (!s2) '--fonts=${seasonOneFonts.join(',')}',
    '--audio',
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
  final root = dir ?? setupUiDir();
  final season = setupLookSeason(root);
  if (season == null || !File('$root/audio/events.json').existsSync()) {
    return null;
  }
  if (current != null &&
      current.slice == root &&
      current.seasonOne == (season == 1)) {
    return current;
  }
  return MenuAudio(
    root,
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

String? _madeFrom(String dir) {
  try {
    return switch (jsonDecode(File('$dir/ui.json').readAsStringSync())) {
      {'from': final String from, 'textures': _setupTextures} => from,
      _ => null,
    };
  } on Object {
    return null;
  }
}

/// The assets of the setup's look in [dir]. S2's draws as the menu does.
/// S1's draws every text in Mojang Bitmap over our own kit's textures.
/// Without either, the setup draws with our own kit and [ownFont]. [mods]
/// is the UI mod's folder, with our kit in `made/`, the pads' glyphs in
/// `s2/` and our episode art in `s1/`.
Future<UiAssets> loadSetupLook({String? dir, String? mods}) async {
  final root = dir ?? setupUiDir();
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

/// Deletes the sounds of the setup's look in [dir] once the game folder
/// [game] holds the season they come from, whose menu then plays its own
/// copy. Returns true when it deleted them.
bool pruneSetupSounds({String? dir, String? game}) {
  final root = dir ?? setupUiDir();
  final season = setupLookSeason(root);
  final sounds = Directory('$root/audio');
  if (season == null || !sounds.existsSync()) return false;
  if (!File('${game ?? gameDir()}/s$season/metadata.yml').existsSync()) {
    return false;
  }
  sounds.deleteSync(recursive: true);
  return true;
}
