// The main menu's kit, the S2 season's UI assets and the menu's sounds.
// The sounds are the season's own FMOD events through an audio output over
// an S2 episode's banks while no episode runs.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_audio/mcsm_audio.dart'
    show
        AudioCommand,
        AudioPrefetch,
        AudioSink,
        PlayerVolume,
        PlayerVolumes,
        SliceAudio,
        StartEvent,
        stopChannel;
import 'package:mcsm_audio_out/mcsm_audio_out.dart' show AudioOutput;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart' show PcmCache;

import '../setup/setup_look.dart' show setupMenuDir;
import 'episode_art.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'jesse_choice.dart';
import 'menu_look.dart';
import 'menu_volumes.dart';

/// The menu's pictures, loaded with the kit. They are S2's key art of each
/// episode, the seasons' art, the episode select's, the loading screen's,
/// the brightness calibration's, S1's title, the game's logo and each
/// season's portraits of its Jesses.
final menuArt = [
  for (var i = 1; i <= 5; i++) 'ui_carouselDisplay_imageEpisode$i',
  'ui_seasonPass_seasonOneBackground',
  'ui_seasonPass_seasonOneImage',
  'ui_seasonPass_seasonTwoImage',
  ...episodeArt,
  ...loadingTextures,
  'ui_gamma_image',
  'ui_menu_title',
  ...jessePortraits,
];

/// The textures of the menu's kit, which the menu's files of each install
/// hold: the kit's own, the pads' glyphs and [menuArt].
final menuTextures = [...UiSkin.textures, ...uiPadGlyphTextures, ...menuArt];

/// The S2 season's overlay in the game folder [game], by default the
/// player's.
String seasonTwoDir([String? game]) => '${game ?? gameDir()}/s2';

/// The S1 season's overlay, which holds the textures S2 lacks.
String seasonOneDir([String? game]) => '${game ?? gameDir()}/s1';

/// The UI mod that the player ships, with our kit in `made/`, or null
/// without one.
String? uiModDir() => switch (mcsmRoot()) {
  final r? when Directory('$r/mods/ui/made').existsSync() => '$r/mods/ui',
  _ => null,
};

/// The folders of the mods on top of the seasons of [game], which the
/// menu's kit reads. A game folder that does not point to a mod with our
/// kit, such as one that a conversion of an older tool left unfinished,
/// takes the folders of the player's own UI mod [own] in their place.
List<String> menuMods({String? game, String? own}) {
  final mods = [
    ...SliceOverlays.of(seasonTwoDir(game)).mods,
    ...SliceOverlays.of(seasonOneDir(game)).mods,
  ];
  if (mods.any((m) => Directory('$m/made/textures').existsSync())) {
    return mods;
  }
  final ui = own ?? uiModDir();
  return [
    ...mods,
    if (ui != null) ...['$ui/s1', '$ui/s2', ui],
  ];
}

/// A loaded kit of the menu, its sounds and the folder that it took its
/// fonts from ([menuKitRoot]).
typedef MenuKit = ({UiKit kit, MenuAudio? audio, String root});

/// The folder that the kit of [look] takes its fonts from in the game
/// folder [game]: the season's overlay when [catalog] holds the season's
/// first episode, else the season's menu's files in [menu], by default the
/// data folder's.
String menuKitRoot(
  MenuLook look,
  Map<int, List<CatalogEntry>> catalog, {
  String? game,
  String? menu,
}) {
  final one = look == MenuLook.seasonOne;
  final held = catalog[one ? 1 : 2]?.any((e) => e.isEpisode) ?? false;
  if (held) return one ? seasonOneDir(game) : seasonTwoDir(game);
  return setupMenuDir(one ? 1 : 2, menu);
}

/// Loads the kit of [look] and, with [sound], starts the menu's audio over
/// the first episode's banks of the look's season, rendered and not heard
/// when [muted]. S2's look takes S2's season. S1's takes S1's font and our
/// own kit's textures, its UI sounds and no music: its menu scene plays
/// S1's music. A season without its first episode takes the menu's files
/// of its install in [menu] ([menuKitRoot]), with the music in both looks.
/// A season without either gives the plain stand-ins and no sound. The
/// sounds play at [volumes]. [game] is the game folder, by default the
/// player's. [own] is the player's own UI mod ([menuMods]). [pending] are
/// the overlays of a conversion that the game folder does not hold yet,
/// whose episode art the kit loads too. The setup's sounds [keep] become
/// the menu's when they fit the look, and their music plays on. Sounds that
/// do not fit close at once.
Future<MenuKit> loadMenuKit({
  void Function(String)? log,
  bool sound = true,
  bool muted = false,
  MenuLook look = MenuLook.seasonTwo,
  String? game,
  String? own,
  String? menu,
  List<String> pending = const [],
  MenuVolumes? volumes,
  MenuAudio? keep,
}) async {
  final catalog = readCatalog(game);
  final one = look == MenuLook.seasonOne;
  final mods = menuMods(game: game, own: own);
  final root = menuKitRoot(look, catalog, game: game, menu: menu);
  final assets = await UiAssets.load(
    root,
    textures: [
      ...menuTextures,
      ...madeArtOf(catalog, game: game, own: own, pending: pending),
    ],
    // The overlays' mods ahead of the other season's textures. The UI mod
    // holds S1's episode art, the pads' glyphs that S2 lacks and our own
    // kit, which S1's look draws with. The menu's files of each install
    // stand in for a season that the game folder does not hold yet.
    fallbacks: [
      if (one)
        for (final m in mods)
          if (Directory('$m/made/textures').existsSync()) '$m/made',
      ...mods,
      one ? seasonTwoDir(game) : seasonOneDir(game),
      for (final s in one ? const [1, 2] : const [2, 1])
        if (setupMenuDir(s, menu) != root) setupMenuDir(s, menu),
    ],
    fontFallback: one ? seasonOneFont : null,
  );
  final first = catalog[one ? 1 : 2]?.where((e) => e.isEpisode).firstOrNull;
  final banks =
      first?.path ??
      (File('$root/audio/events.json').existsSync() ? root : null);
  // Without the season's first episode no backdrop plays S1's music.
  final music = !one || first == null;
  final audio = banks == null || !sound
      ? null
      : keep != null && keep.fits(look, music: music)
      ? keep
      : MenuAudio(
          banks,
          log: log,
          muted: muted,
          seasonOne: one,
          playsMusic: music,
          volumes: volumes ?? MenuVolumes.shared,
        );
  if (keep != null) {
    log?.call(
      identical(audio, keep)
          ? "menu audio: the main menu plays on through the setup's output"
          : "menu audio: the setup's output closes for the main menu's own",
    );
    if (!identical(audio, keep)) unawaited(keep.pause());
  }
  unawaited(audio?.resume());
  return (
    kit: UiKit(assets, sounds: audio, ownButtons: one),
    audio: audio,
    root: root,
  );
}

/// An open output of the menu's sounds.
abstract interface class MenuOutput implements AudioSink {
  Future<void> dispose();
}

final class _DeviceOutput implements MenuOutput {
  _DeviceOutput(this._out);
  final AudioOutput _out;

  @override
  void command(AudioCommand c, {double? at}) => _out.command(c, at: at);

  @override
  Future<void> dispose() => _out.dispose();
}

/// The menu's sounds and music, [UiSound]'s events of S2's Common bank and
/// the main menu's music, through one output that runs only while the menu
/// shows. With [volumes] it plays at their values, from its start and at
/// once when they change, until [pause] or [finish].
final class MenuAudio extends UiSounds {
  MenuAudio(
    this.slice, {
    this.owner = 'the main menu',
    this.log,
    this.muted = false,
    this.seasonOne = false,
    this.playsMusic = true,
    this.volumes,
  }) {
    _follow(true);
  }

  final MenuVolumes? volumes;

  /// The screen that plays these sounds, as the output's log lines give it.
  final String owner;

  /// An episode whose banks hold the season's Common and Menu banks, or the
  /// menu's files of an install with the banks of its menu.
  final String slice;

  /// Plays S1's events of the same sounds and S1's menu music, for the
  /// look of S1.
  final bool seasonOne;

  /// Plays the menu's music. S1's menu scene plays its own.
  final bool playsMusic;
  final void Function(String)? log;

  /// Renders the sounds without playing them, as `--audio=mute`.
  final bool muted;

  /// S2's main menu music, which the key art's chore plays and which loops
  /// in its event [SRC S2's ui_keyArt.chore, events.json].
  static const music = 'event:/Music/Menu/MUS_MakeIt_105_Main';

  /// S1's main menu music, which Menu_Main.lua's StartBGMusic plays with
  /// the scene `ui_bgMusic_menuMain` [LOCAL S1 Menu_Main.lua, the audio
  /// commands of S1's menu scene in the player].
  static const seasonOneMusic = 'event:/Music/101/mus_ivorLight_MainMenu';

  /// S1's events of the UI sounds, of the same names in its Common bank
  /// [LOCAL S1 Master Bank.strings.bank].
  static String seasonOneEvent(UiSound s) =>
      'event:/Common/Com SFX/Mojang source SFX/menu UI/${s.file}';

  /// Opens the output of [audio]'s sounds. Tests replace it.
  static Future<MenuOutput> Function(MenuAudio audio) openOutput = _openDevice;

  static Future<MenuOutput> _openDevice(MenuAudio a) async {
    final out = await AudioOutput.start(
      a.slice,
      native: true,
      log: a.log,
      muted: a.muted,
      owner: a.owner,
      note: a.log,
    );
    unawaited(_decodeAhead(a.slice, a.seasonOne));
    return _DeviceOutput(out);
  }

  /// Plays the UI sounds of [look]'s menu, with its music when [music].
  bool fits(MenuLook look, {required bool music}) =>
      seasonOne == (look == MenuLook.seasonOne) && playsMusic == music;

  MenuOutput? _out;
  Future<MenuOutput?>? _starting;
  int _id = 1 << 20;
  int? _music;
  bool _paused = false;
  final _volumes = PlayerVolumes(1 << 28);
  final _volume = [for (final _ in PlayerVolume.values) 1.0];

  bool _following = false;

  /// Sets the game's volume pref [v] to [value], at once on the output.
  void setVolume(PlayerVolume v, double value) {
    _volume[v.index] = value;
    if (_out case final out?) _volumes.set(out, v, value);
  }

  /// Returns the volume of [v] for the sounds.
  double volume(PlayerVolume v) => _volume[v.index];

  void _follow(bool on) {
    final source = volumes;
    if (source == null || on == _following) return;
    _following = on;
    if (!on) return source.removeListener(_volumesChanged);
    source.addListener(_volumesChanged);
    _volumesChanged();
  }

  void _volumesChanged() {
    for (final v in PlayerVolume.values) {
      setVolume(v, volumes![v]);
    }
  }

  /// Opens the output, when it is not open, and starts the music.
  Future<void> resume() async {
    _paused = false;
    _follow(true);
    final out = await (_starting ??= _start());
    if (out == null || _paused) return;
    for (final v in PlayerVolume.values) {
      _volumes.set(out, v, _volume[v.index]);
    }
    if (_music == null && playsMusic) {
      _music = _id++;
      out.command(StartEvent(_music!, seasonOne ? seasonOneMusic : music));
    }
  }

  Future<MenuOutput?> _start() async {
    try {
      final out = await openOutput(this);
      if (_paused) {
        _starting = null;
        await out.dispose();
        return null;
      }
      return _out = out;
    } on Object catch (e) {
      log?.call('menu audio: no output ($e); the menu is silent');
      // The next resume tries again.
      _starting = null;
      return null;
    }
  }

  /// Asks the decoded-audio cache for the UI sounds' waveforms, on a worker
  /// isolate. A click then finds its short sound decoded. The real-time mixer
  /// plays a sound that is not decoded yet from the moment it is.
  static Future<void> _decodeAhead(String slice, bool seasonOne) =>
      Isolate.run(() {
        final audio = SliceAudio.load(slice);
        final prefetch = AudioPrefetch(
          audio.banks,
          slice: slice,
          want: (p) => PcmCache.want(p),
        );
        for (final s in UiSound.values) {
          prefetch.event(seasonOne ? seasonOneEvent(s) : s.event);
        }
      });

  /// The time the music's ending takes at most: its stop waits for the
  /// end of up to 3 bars at 105 beats a minute and its End section is 13.1 s
  /// long [LOCAL S2 Common bank, MUS_MakeIt_105_Main's Stop Trigger
  /// transition and End marker].
  static const _ending = Duration(seconds: 21);

  /// Ends the music as the game ends it when an episode starts from its
  /// menu, through its Stop Trigger into its ending, and closes the output
  /// once the ending has played. The episode's own output plays beside it
  /// meanwhile.
  void finish() {
    final out = _out, music = _music;
    _paused = true;
    _follow(false);
    _out = null;
    _music = null;
    if (out == null) return;
    _starting = null;
    if (music != null) out.command(stopChannel(music));
    Timer(_ending, () => unawaited(out.dispose()));
  }

  /// Closes the output, for an episode's own. An output that is still
  /// opening closes once it is open, unless [resume] comes first and keeps
  /// it.
  Future<void> pause() async {
    _paused = true;
    _follow(false);
    final out = _out;
    _out = null;
    _music = null;
    if (out == null) return;
    _starting = null;
    await out.dispose();
  }

  @override
  void play(UiSound sound) {
    if (_paused) return;
    _out?.command(
      StartEvent(_id++, seasonOne ? seasonOneEvent(sound) : sound.event),
    );
  }
}
