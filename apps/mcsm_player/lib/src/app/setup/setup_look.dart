// The look of the setup before the game folder exists: the fonts and
// textures read from an install into `setup/ui/` of the data folder.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/menu_kit.dart' show MenuAudio;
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

/// The S1 font that stands in for the S2 font [name] by its size.
String seasonOneFont(String name) => name.contains('Small')
    ? 'mojangBitmap_small'
    : name.contains('Large')
    ? 'mojangBitmap_big'
    : 'mojangBitmap_medium';

/// The season whose files the setup's look in [dir] holds, or null when
/// it holds none.
int? setupLookSeason([String? dir]) {
  try {
    final json = jsonDecode(
      File('${dir ?? setupUiDir()}/ui.json').readAsStringSync(),
    );
    return switch (json) {
      {'season': 's2'} => 2,
      {'season': 's1'} => 1,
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
MenuAudio? setupLookAudio({String? dir, bool muted = false}) {
  final root = dir ?? setupUiDir();
  final season = setupLookSeason(root);
  if (season == null || !File('$root/audio/events.json').existsSync()) {
    return null;
  }
  return MenuAudio(root, muted: muted, seasonOne: season == 1);
}

String? _madeFrom(String dir) {
  try {
    final json = jsonDecode(File('$dir/ui.json').readAsStringSync());
    return json is Map ? json['from'] as String? : null;
  } on Object {
    return null;
  }
}

/// The assets of the setup's look in [dir]. S2's draws as the menu does.
/// S1's draws every text in Mojang Bitmap over the stand-ins of the
/// skin's textures. Without either, every text draws in the system's font.
/// [modTextures] is the UI mod's folder of S2 that holds the pads' glyphs.
Future<UiAssets> loadSetupLook({String? dir, String? modTextures}) async {
  final root = dir ?? setupUiDir();
  final mod = modTextures ?? _modDir();
  return switch (setupLookSeason(root)) {
    2 => UiAssets.load(root, textures: setupTextures, fallbacks: [?mod]),
    1 => UiAssets.load(
      root,
      textures: setupTextures,
      fallbacks: [?mod],
      fontFallback: seasonOneFont,
    ),
    _ => Future.value(UiAssets.empty()),
  };
}

String? _modDir() => switch (mcsmRepo()) {
  final r? when Directory('$r/mods/ui/s2').existsSync() => '$r/mods/ui/s2',
  _ => null,
};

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
