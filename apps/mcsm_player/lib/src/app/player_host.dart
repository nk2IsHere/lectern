// The real-time player's host: opens the session, fast-forwards to --start-at, and
// rebuilds it for "Restart at" — the debug state (speed, tracer) outlives
// the sessions.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:mcsm_game/mcsm_game.dart'
    show DebugMenuEntry, FlagOp, GameSession, InputReplay;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart'
    show
        UiActiveInput,
        UiActiveInputScope,
        UiLoadingScreen,
        UiPadNavigator,
        UiSettingsExtensions,
        UiTheme;
import 'package:prismarine_pad/prismarine_pad.dart' show HostPads, PadDevice;

import 'brightness.dart' show brightnessSet;
import 'debug/debug_state.dart';
import 'debug/fast_forward.dart';
import 'debug/profiling.dart';
import 'debug/saves.dart';
import 'developer_options.dart';
import 'launch/args.dart';
import 'launch/audio_output.dart';
import 'launch/launcher.dart';
import 'launch/launcher_settings.dart';
import 'launch/season_store.dart';
import 'menu/game_catalog.dart';
import 'menu/game_menu.dart';
import 'menu/menu_backdrop.dart';
import 'menu/menu_kit.dart';
import 'menu/menu_kit_slot.dart';
import 'menu/menu_look.dart';
import 'menu/menu_shot.dart';
import 'menu/menu_volumes.dart';
import 'menu/next_episode_popup.dart';
import 'menu/playthrough.dart';
import 'menu/save_preview_render.dart';
import 'mods/player_programs.dart';
import 'mods/scripts/play_session.dart' show episodeIdOf;
import 'mods/scripts/player_scripts.dart' show PlayerScripts;
import 'platform/active_input.dart';
import 'platform/bindings.dart';
import 'platform/input_map.dart' show menuPadButtons;
import 'platform/quit.dart';
import 'realtime/frame_log.dart';
import 'realtime/realtime_mode.dart';
import 'run_trace.dart' show memoryNow;
import 'session/session.dart';
import 'setup/setup_controller.dart' show SetupController, overlaysRead;
import 'setup/setup_look.dart' show pruneMenuFiles;
import 'setup/setup_screen.dart' show FirstRunSetup;

class PlayerHost extends StatefulWidget {
  const PlayerHost(this.args, {super.key, required this.log});
  final PlayerArgs args;
  final void Function(String) log;

  @override
  State<PlayerHost> createState() => _PlayerHostState();
}

class _PlayerHostState extends State<PlayerHost> {
  final debug = DebugState();

  /// The host's game pads, kept across sessions: read unless `--pad=off`
  /// or the input mode is keyboard and mouse ([ActiveInputWatch.padsOf]).
  HostPads? _hostPads;
  HostPads? get _pads => ActiveInputWatch.shared.padsOf(widget.args, _host);
  HostPads _host() => _hostPads ??= HostPads();

  /// Redraws the launcher each second, so its controller list follows pads
  /// connecting and going away.
  Timer? _devicesTimer;
  List<PadDevice> _shownPads = const [];
  String _shownPadInUse = '';

  /// Reads the pad for the main menu's focus while it shows.
  Timer? _padTimer;
  final _padNav = UiPadNavigator();

  void _readMenuPad() {
    final pads = _pads;
    if (!_menu || pads == null || _covered) return;
    final r = pads.read();
    ActiveInputWatch.shared.pad(r, pads);
    _padNav.update(menuPadButtons(r), const Duration(milliseconds: 16));
  }

  /// The main menu's live 3D backdrop.
  late final _backdrop = MenuBackdrop(
    log: _log,
    onChange: () {
      if (mounted) setState(() {});
      _checkCover();
    },
  );

  /// The previews of older saves that Save Files asks for.
  late final _previews = SavePreviewRenderer(
    host: widget.args,
    log: _log,
    onPreview: () {
      if (mounted) setState(() {});
    },
  );

  /// S2's loading screen covers the main menu while the menu's kit and its
  /// live backdrop's first picture get ready, so the menu shows once whole,
  /// the backdrop already moving. With no backdrop to wait for (off, the
  /// memory short, the brightness calibration's first page over the menu)
  /// it lifts as soon as the kit is up; it never stays longer than
  /// [_coverMost].
  bool _covered = false;
  bool _backdropAsked = false;
  Timer? _coverTimer;
  final _coverClock = Stopwatch();
  static const _coverMost = Duration(seconds: 30);

  /// The still key art's fade-out under the cover, which the menu's
  /// backdrop starts with its first picture.
  static const _keyArtFade = Duration(milliseconds: 600);

  void _cover() {
    _covered = true;
    _coverUp = true;
    _backdropAsked = false;
    _coverClock
      ..reset()
      ..start();
    _coverTimer?.cancel();
    _coverTimer = Timer(_coverMost, () => _uncover('its longest wait'));
  }

  void _checkCover() {
    if (_covered && _firstRun == true) return _uncover('the setup');
    if (!_covered || _kits.kit == null) return;
    final a = widget.args;
    // The calibration's page replaces the menu's pages, so the backdrop is
    // not mounted and draws nothing until it closes.
    final calibrating = !brightnessSet(a.renderPrefs) && a.menuPress.isEmpty;
    if (!calibrating && _catalog.isNotEmpty) {
      if (!_backdropAsked || _backdrop.waiting) return;
      if (_backdrop.shown) {
        _coverTimer?.cancel();
        _coverTimer = Timer(_keyArtFade, () => _uncover('the backdrop'));
        return;
      }
    }
    _uncover('the menu');
  }

  void _uncover(String by) {
    if (!_covered || !mounted) return;
    _coverTimer?.cancel();
    _coverTimer = null;
    FrameLog.shared?.note('menu shown ${_coverClock.elapsedMilliseconds}');
    final art = switch (by) {
      'the backdrop' => 'its live backdrop',
      'the setup' => 'the setup',
      _ => 'the key art',
    };
    _log(
      'main menu: shown with $art '
      '${_coverClock.elapsedMilliseconds} ms after its loading screen '
      '(${DateTime.now().millisecondsSinceEpoch} ms; lifted by $by; '
      '${memoryNow()})',
    );
    setState(() => _covered = false);
    // The menu's keys come back to where its pages put them.
    if (_coverFocus.hasFocus) _menuFocus.requestFocus();
  }

  /// While the cover shows it holds the keys, so a key pressed on the
  /// loading screen does not act on the menu under it. A run pressing the
  /// menu's buttons by script drives the menu under the cover.
  final _menuFocus = FocusScopeNode(debugLabel: 'main menu');
  late final _coverFocus = FocusNode(
    debugLabel: 'main menu cover',
    onKeyEvent: (_, _) => KeyEventResult.handled,
  )..addListener(_holdKeys);

  /// Takes the keys after the frame, also back from the menu's pages'
  /// own autofocus as they mount under the cover.
  void _holdKeys() {
    if (!_covered || widget.args.menuPress.isNotEmpty) return;
    if (_coverFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_covered && mounted && !_coverFocus.hasFocus) {
        _coverFocus.requestFocus();
      }
    });
  }

  /// The cover stays in the tree to the end of its fade.
  bool _coverUp = false;

  Widget _coveredMenu() {
    final kit = _kits.kit;
    _holdKeys();
    return Stack(
      fit: StackFit.expand,
      children: [
        FocusScope(
          node: _menuFocus,
          child: IgnorePointer(ignoring: _covered, child: _menuScreen()),
        ),
        if (_coverUp)
          IgnorePointer(
            ignoring: !_covered,
            child: Focus(
              focusNode: _coverFocus,
              child: AnimatedOpacity(
                opacity: _covered ? 1 : 0,
                duration: const Duration(milliseconds: 500),
                onEnd: () {
                  if (!_covered && mounted) setState(() => _coverUp = false);
                },
                child: kit == null
                    ? const ColoredBox(color: Colors.black)
                    : UiTheme(kit: kit, child: const UiLoadingScreen()),
              ),
            ),
          ),
      ],
    );
  }

  /// The menu's frames in MCSM_FRAME_LOG while no session logs them.
  void _menuTimings(List<ui.FrameTiming> ts) {
    if (_menu) FrameLog.shared?.timings(ts);
  }

  @override
  void dispose() {
    _coverTimer?.cancel();
    _menuFocus.dispose();
    _coverFocus.dispose();
    unawaited(_backdrop.close());
    unawaited(_previews.close());
    SchedulerBinding.instance.removeTimingsCallback(_menuTimings);
    _padTimer?.cancel();
    ActiveInputWatch.shared.stop();
    _kits.close();
    _devicesTimer?.cancel();
    // The host going away ends its session (its sim isolate, recording and
    // audio): the app quits through exit(), but a test's teardown only
    // unmounts it, and the next test's session used to load beside a live
    // one.
    unawaited(_session?.close());
    SetupController.shared.folderChanged.removeListener(_folderChanged);
    super.dispose();
  }

  /// The launcher's settings (the Input option), kept across launches.
  late final _settings = LauncherSettings(mcsmPath('launcher.json'));
  Session? _session;
  int _generation = 0;
  String _status = 'Loading…';

  /// The launcher shows (a plain real-time start, or the panel's way back).
  bool _launcher = false;

  /// The main menu shows over the kit of [_kits], which is null while it
  /// loads, and lists [_catalog]. With [_fromMenu] the session is one the
  /// menu started, and its end leads to the next episode.
  bool _menu = false;
  Map<int, List<CatalogEntry>> _catalog = const {};
  bool _fromMenu = false;

  /// The menu's last start, whose end may lead into the next season.
  MenuStart? _menuRun;
  List<(String, String)> _gameSaves = const [];
  List<DebugSave> _debugSaves = const [];
  List<DebugMenuEntry>? _debugMenu;
  int _episode = 1;

  /// Shows the launcher: the recent debug saves at once; the store's game
  /// saves and the shipped debug menu after a frame (a throw-away session).
  void _showLauncher() {
    setState(() {
      _launcher = true;
      _debugSaves = debugSaves(mcsmPath('runs'));
    });
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      if (!mounted || !_launcher) return;
      final d = launcherData(
        widget.args.slice,
        seasonStore(widget.args.saves, widget.args.slice),
      );
      if (!mounted) return;
      setState(() {
        _gameSaves = d.saves;
        _debugMenu = d.debugMenu;
        _episode = d.episode;
      });
    });
  }

  /// Leaves the launcher for a session that starts so.
  void _launch(
    String? startAt, {
    InputReplay? route,
    Map<String, Object?>? start,
    Map<String, Object?>? fallback,
  }) {
    setState(() => _launcher = false);
    _open(
      startAt,
      route: route,
      start: start,
      none: route == null,
      fallback: fallback,
    );
  }

  /// Back to the launcher from a running session by the panel, or to the
  /// main menu for a run that opened it.
  Future<void> _backToLauncher() async {
    final old = _session;
    setState(() => _session = null);
    await old?.close();
    widget.args.menu ? _showMenu() : _showLauncher();
  }

  /// Shows the main menu with the game folder's episodes at once and the S2
  /// season's UI assets and sounds as they load. The setup's sounds [keep]
  /// play on as the menu's when they fit its look.
  void _showMenu({MenuAudio? keep}) {
    _previews.reopen();
    MenuVolumes.shared.read(widget.args.saves);
    setState(() {
      _menu = true;
      _catalog = readCatalog();
      // A game folder without an episode, or a conversion that did not
      // finish, opens the setup in place of the main menu.
      _firstRun ??= SetupController.shared.journal.unfinished;
      if (!_menuShows) _firstRun = true;
      _cover();
    });
    PlayerScripts.shared?.menuShown();
    _padTimer ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _readMenuPad(),
    );
    if (_firstRun ?? false) {
      // The setup plays its own sounds. The menu's kit and sounds load at
      // its Play.
      _checkCover();
    } else if (_kits.kit == null) {
      if (!_kits.loading) {
        _loadKit(_checkCover, keep: keep);
      } else {
        unawaited(keep?.pause());
      }
    } else {
      unawaited(_kits.audio?.resume());
      _checkCover();
    }
  }

  /// Leaves the main menu for [s], its episode's slice booted as it says.
  void _menuStart(MenuStart s) {
    final a = widget.args;
    a.slice = s.entry.path;
    a.scene = s.entry.path.split('/').last;
    _fromMenu = true;
    _menuRun = s;
    _kits.audio?.finish();
    _padTimer?.cancel();
    _padTimer = null;
    _coverTimer?.cancel();
    _covered = _coverUp = false;
    setState(() => _menu = false);
    // The episode's session takes the backdrop's memory.
    unawaited(_backdrop.close());
    unawaited(_previews.close());
    // The game's own way back to its main menu ends the run, and
    // [_finished] shows this menu.
    _open(null, start: {...s.start, 'mainMenu': true}, none: true);
  }

  /// Shows the menu when a menu-started slice ends, and offers the next
  /// episode in a popup when the game starts one the game folder holds.
  Future<void> _finished(String next) async {
    // The game's Exit Game (EngineQuit): the session closes, then the app,
    // as the main menu's Exit Game quits.
    if (next == GameSession.sliceEndQuit) {
      _log('the game quits');
      PlayerScripts.shared?.quit();
      final old = _session;
      setState(() => _session = null);
      await old?.close();
      quitPlayer(0);
    }
    if (!_fromMenu) return;
    final set = RegExp(r'^(Minecraft\d{3})').firstMatch(next)?[1];
    // The game's main menu asked to go on to the next episode
    // (`Menu_Main.lua (play)`), as its episode select then offers it.
    // The next episode plays the same Jesse's overlay.
    final entry =
        (set != null
                ? episodeOf(_catalog, set)
                : next.endsWith(' (play)')
                ? nextEpisodeOf(_catalog, _menuRun?.entry)
                : null)
            ?.withJesse(_menuRun?.entry.jesse ?? defaultVoice());
    _log(
      'end of the episode: the game opens $next; '
      '${entry == null ? 'back to the main menu' : 'starting ${entry.name}'}',
    );
    if (entry != null) PlayerScripts.shared?.ended(episodeIdOf(entry.path));
    final slot = _menuRun?.start['slot'] as String? ?? 'saveslot1.bundle';
    final old = _session;
    setState(() => _session = null);
    await old?.close();
    // The earlier episodes' choices are the slot's event log, as it ended.
    MenuStart? offer = entry == null
        ? null
        : (
            entry: entry,
            start: {'kind': 'episode', 'choices': 'save', 'slot': slot},
          );
    final run = _menuRun;
    if (offer == null && run != null) {
      offer = await nextSeasonStart(
        _catalog,
        menuStores(widget.args.saves, _catalog),
        run.entry,
        slot,
      );
    }
    if (!mounted) return;
    _showMenu();
    if (offer != null) {
      offerNextEpisode(_gameMenu, offer, () => mounted && _session == null);
    }
  }

  void _log(String m) {
    widget.log(m);
    final t = _session?.runtime.time ?? 0;
    debug.trace(t, m.startsWith('dev:') ? 'dev' : 'player', m);
  }

  /// The slice's golden route, when it exists.
  String? get _golden {
    final g = widget.args.goldenRoute;
    return g != null && File(g).existsSync() ? g : null;
  }

  @override
  void initState() {
    super.initState();
    // The menu reads the game folder again when the setup made or updated
    // an episode.
    SetupController.shared.folderChanged.addListener(_folderChanged);
    SetupController.shared.inUse = () =>
        _session == null ? const {} : overlaysRead(widget.args.slice);
    final a = widget.args;
    // The launcher's saved Input choice, for launcher runs only (scripted,
    // captured and unattended runs keep the command line's, Auto by
    // default, so a saved choice never changes them).
    if (!a.inputDeviceGiven && a.plainStart) {
      a.inputDevice = _settings.inputDevice;
    }
    // Its graphics options likewise.
    if (!a.renderPrefsGiven && a.plainStart) {
      a.renderPrefs = _settings.renderPrefs;
    }
    UiSettingsExtensions.optionsChanged(a.renderPrefs);
    if (PlayerPrograms.shared case final programs?) {
      programs.developer = developerOptionsOn(a.renderPrefs);
      unawaited(programs.sync());
    }
    // The saved audio output holds for every output that this run starts.
    _audioChoice.apply();
    // The menus' glyphs start on the chosen device and then follow the
    // device the player touches.
    UiActiveInput.prompts = _settings.prompts;
    UiActiveInput.use(pad: a.inputDevice.kind == InputKind.pad);
    showLauncherPrompts(_settings);
    ActiveInputWatch.shared.start();
    if (a.profile case final dir?) debug.profiler = openProfiler(dir);
    SchedulerBinding.instance.addTimingsCallback(_menuTimings);
    // The launcher and the menu list the pads and name the pad in use.
    // They rebuild only when those change, as a rebuild of the menu
    // rebuilds its live backdrop.
    _devicesTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !(_launcher || _menu)) return;
      if (_menu && _audioTicks++ % 2 == 0) {
        unawaited(
          _audioWatch.refresh().then((changed) {
            if (changed && mounted) setState(() {});
          }),
        );
      }
      final o = _options;
      if (listEquals(o.pads, _shownPads) && o.padInUse == _shownPadInUse) {
        return;
      }
      setState(() {
        _shownPads = o.pads;
        _shownPadInUse = o.padInUse;
      });
    });
    if (a.menu) {
      _menu = true;
      // A season that the game folder holds reads its own files, which its
      // menu's files of the install held a copy of.
      if (pruneMenuFiles() case final gone when gone.isNotEmpty) {
        _log("setup: the menu's files of seasons $gone are deleted");
        SetupController.shared.menuFilesMade();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _showMenu());
      return;
    }
    if (a.launcher) {
      _launcher = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showLauncher());
      return;
    }
    // --start-at without a route plays the golden route through the free
    // walks.
    // --load: a debug save — its run's start, replayed to its time.
    if (a.load case final dir?) {
      final save = DebugSave(
        dir,
        jsonDecode(File('$dir/save.json').readAsStringSync())
            as Map<String, Object?>,
      );
      _open('t:${save.t}', route: InputReplay.file(save.route));
      return;
    }
    final golden = a.startAt != null && a.route == null && a.input == null
        ? _golden
        : null;
    // A replay of a run that the main menu started goes on as the menu
    // does at its end.
    final st = routeHeader(a.route)?['start'];
    if (st case {'mainMenu': true} && final Map<String, Object?> st) {
      _catalog = readCatalog();
      _fromMenu = true;
      _menuRun = menuRunOf(_catalog, a.slice, st);
    }
    _open(a.startAt, script: golden);
  }

  /// A new session along the chosen route ([route] a recording, [script]
  /// an input script, [none] neither; default the command line's),
  /// fast-forwarded to [startAt].
  Future<void> _open(
    String? startAt, {
    InputReplay? route,
    String? script,
    bool none = false,
    Map<String, Object?>? start,
    Map<String, Object?>? fallback,
    bool liveAfter = false,
  }) async {
    final old = _session;
    setState(() {
      _session = null;
      _status = 'Loading…';
    });
    await old?.close();
    final s = await Session.open(
      widget.args,
      log: _log,
      route: route,
      script: script,
      noRoute: none,
      start: start,
      startAt: startAt,
      // Saves go on after a recording of the run itself, not after a file's.
      goesOn: liveAfter && route?.path == null,
    );
    if (startAt != null) {
      final target = FastForwardTarget.parse(startAt);
      setState(() => _status = 'Fast-forwarding to $target…');
      final sw = Stopwatch()..start();
      final r = await s.fastForward(
        target,
        onProgress: (t) {
          if (mounted) {
            setState(
              () => _status =
                  'Fast-forwarding to $target, now at '
                  '${t.toStringAsFixed(1)} s of game time…',
            );
          }
        },
      );
      _log(r.line(target, s.runtime.time, sw.elapsed));
      // A restart along this run's recording plays live from its target
      // (a command-line route plays on to its end).
      if (liveAfter) s.sim.post(const FlagOp('routeEnd', true));
      // A debug save whose route no longer replays (another build): its
      // game save of the moment instead.
      if (!r.reached && fallback != null && mounted) {
        _log('debug save: the route no longer replays; loading its game save');
        return _open(null, none: true, start: fallback);
      }
    }
    if (!mounted) return;
    // The F1 panel's graphics choices are kept as the launcher's (a
    // launcher run's only, as the launcher's own are).
    if (widget.args.plainStart) {
      s.onRenderPrefs = (p) => _settings.renderPrefs = p;
    }
    setState(() {
      _session = s;
      _generation++;
    });
  }

  /// The player's own options the menu shows, the input device and the
  /// graphics options, kept as the launcher keeps them.
  PlayerOptions get _options => PlayerOptions(
    inputDevice: widget.args.inputDevice,
    pads: [
      if (_pads != null || widget.args.pad)
        ...(_hostPads ??= HostPads()).devices(),
      ...ActiveInputWatch.shared.fakePads,
    ],
    padInUse: ActiveInputWatch.shared.padName,
    renderPrefs: widget.args.renderPrefs,
    onInputDevice: (d) => setState(() {
      widget.args.inputDevice = d;
      _settings.inputDevice = d;
      if (d.kind != InputKind.auto) {
        UiActiveInput.use(pad: d.kind == InputKind.pad);
      }
    }),
    prompts: UiActiveInput.prompts,
    onPrompts: (p) => setState(() {
      _settings.prompts = p;
      UiActiveInput.prompts = p;
      UiActiveInput.use(pad: UiActiveInput.pad);
    }),
    onRenderPref: _setRenderPref,
    bindings: _bindings,
    onBindings: (b) => setState(() {
      _bindings = b;
      _settings.bindings = b.toJson();
    }),
    menuLook: MenuLook.fromId(_settings.menuLook),
    onMenuLook: _setMenuLook,
    audio: _audioChoice,
    audioDevices: _audioWatch.devices,
    audioOpened: _audioWatch.opened,
    onAudio: (c) => setState(() {
      _audioChoice = c;
      _settings.audioOutput = c.toJson();
      c.apply();
    }),
  );

  void _folderChanged() {
    if (!mounted || !_menu) return;
    final was = _look;
    setState(() => _catalog = readCatalog());
    // A season's balance writes the archives that its backdrop and the
    // menu's sounds read. Its start closes the backdrop and its end loads
    // both again.
    final busy = SetupController.shared.balancing.value, ended = _busy != null;
    _busy = busy;
    if (busy != null && _backdrop.season == busy) unawaited(_backdrop.close());
    if (busy == null && ended && _kits.kit != null) return _applyLook();
    // A second season that became playable can change the look, and the
    // first episode of the look's season replaces its menu's files.
    final shown = _kits.kit != null && !(_firstRun ?? false);
    if (_menuShows && shown && _look != was) {
      _applyLook();
    } else if (_menuShows && shown && _kits.root != _kitRoot) {
      _loadKit(_openLookBackdrop, keep: _kits.audio);
    }
    // A game folder with nothing to play, such as a new place that
    // Settings, Game chose, keeps the player in the setup until its Play.
    if (_menuShows || (_firstRun ?? false)) return;
    unawaited(_backdrop.close());
    _kits.drop();
    setState(() => _firstRun = true);
  }

  int? _busy;

  /// The game folder holds an episode to play, or a conversion has begun
  /// whose menu's files of a season are made.
  bool get _menuShows =>
      _catalog.values.any((l) => l.any((e) => e.isEpisode)) ||
      SetupController.shared.earlySeasons.isNotEmpty;

  /// The folder that the kit of the look takes its fonts from now.
  String get _kitRoot => menuKitRoot(_look, _catalog);

  /// Opens the backdrop of the look's season while the menu shows, or of
  /// [season], else the first season's, in a look without a menu scene of
  /// its own. A look's menu scene plays the music.
  void _openLookBackdrop([int? season]) {
    final look = _look, own = look.ui.sceneBackdrop;
    final first = (_catalog.keys.toList()..sort()).firstOrNull;
    final list = season == null
        ? _catalog[look.number]
        : _catalog[own ? look.number : season] ?? _catalog[first];
    final entry = list
        ?.where((e) => e.isEpisode && e.problem == null)
        .firstOrNull;
    if (entry != null && _menu) {
      unawaited(_backdrop.open(widget.args, entry, audio: own));
    }
  }

  /// The main menu's steps of `--menu-press`: those after the first
  /// start's `play` when the setup ran first.
  List<String> get _menuPresses {
    final all = widget.args.menuPress;
    final play = all.indexOf('play');
    return _afterSetup && play >= 0 ? all.sublist(play + 1) : all;
  }

  bool _afterSetup = false;

  /// The main menu opened on a game folder without an episode, which
  /// shows the setup until its Play. Null until the menu first shows.
  bool? _firstRun;

  /// The menu's look as the game folder and the player's choice give it.
  MenuLook get _look => menuLookOf(
    _catalog,
    MenuLook.fromId(_settings.menuLook),
    early: SetupController.shared.earlySeasons,
  );

  /// Keeps the look [l] and applies it at once: the kit, its sounds and
  /// the backdrop of the look's season.
  // alloc-cold: a change of a setting.
  void _setMenuLook(MenuLook l) {
    final was = _look;
    _settings.menuLook = l.id;
    if (_look == was) return setState(() {});
    _applyLook();
  }

  /// Loads the kit and the sounds of [_look] and opens its backdrop.
  void _applyLook() {
    _kits.pause();
    _loadKit(_openLookBackdrop);
  }

  /// The menu's kit and its one audio output.
  late final _kits = MenuKitSlot(
    (look, keep) => loadMenuKit(
      log: _log,
      sound: widget.args.audio,
      muted: widget.args.audioMuted,
      look: look,
      keep: keep,
      pending: [
        for (final e in SetupController.shared.state.conversion.episodes)
          e.overlay,
      ],
    ),
  );

  /// Loads the kit and the sounds of [_look], then runs [then]. A menu left
  /// for an episode meanwhile keeps its sounds closed. The setup's sounds
  /// [keep] play on when they fit the look.
  void _loadKit(void Function() then, {MenuAudio? keep}) {
    unawaited(
      _kits.load(_look, keep: keep, showing: () => mounted && _menu).then((
        fresh,
      ) {
        if (!fresh || !mounted) return;
        setState(() {});
        then();
      }),
    );
  }

  /// The audio output that the player chose, kept with the launcher's
  /// settings, and the devices that Settings > Audio lists.
  late AudioOutputChoice _audioChoice = AudioOutputChoice.fromJson(
    _settings.audioOutput,
  );
  final _audioWatch = AudioOutputWatch();
  int _audioTicks = 0;

  /// The player's remapping, kept as the launcher keeps its settings.
  late InputBindings _bindings = InputBindings.fromJson(_settings.bindings);

  void _setRenderPref(String key, String? value) => setState(() {
    final p = {...widget.args.renderPrefs};
    if (value == null) {
      p.remove(key);
    } else {
      p[key] = value;
    }
    widget.args.renderPrefs = p;
    _settings.renderPrefs = p;
    UiSettingsExtensions.optionsChanged(p);
    _backdrop.setRenderPrefs(p);
  });

  Widget _menuScreen() {
    // A first start without a converted season opens the setup, which
    // stays until its Play, also once an episode can be played.
    if (_firstRun ?? false) {
      return RepaintBoundary(
        key: _menuKey,
        child: FirstRunSetup(
          // The menu's kit comes from the converted season. The setup's
          // music plays on into the menu's.
          onPlay: (sounds) {
            _kits.kit = null;
            _afterSetup = true;
            _firstRun = false;
            _showMenu(keep: sounds);
          },
          sound: widget.args.audio,
          muted: widget.args.audioMuted,
          log: _log,
          presses: widget.args.menuPress,
          onShot: widget.args.menuPress.isEmpty ? null : _menuShot,
        ),
      );
    }
    final kit = _kits.kit;
    if (kit == null) return const ColoredBox(color: Colors.black);
    final saves = widget.args.saves;
    return RepaintBoundary(
      key: _menuKey,
      child: UiTheme(
        kit: kit,
        child: GameMenu(
          key: _gameMenu,
          presses: _menuPresses,
          // After the first start's setup, its pictures keep their numbers.
          onShot: widget.args.menuPress.isEmpty
              ? null
              : (n) => _menuShot(_afterSetup ? 100 + n : n),
          catalog: _catalog,
          stores: menuStores(
            saves,
            _catalog,
            early: SetupController.shared.earlySeasons,
          ),
          options: _options,
          backdrop: _backdrop.view(),
          backdropShown: _backdrop.shown,
          previews: _previews,
          onBackdropSeason: (season) {
            // Opened after the menu's own first frame while the menu shows.
            _openLookBackdrop(season);
            _backdropAsked = true;
            // Called from the menu's own build or setup.
            Future.microtask(_checkCover);
          },
          onStart: _menuStart,
          onExit: () => quitPlayer(0),
        ),
      ),
    );
  }

  final _menuKey = GlobalKey();
  final _gameMenu = GlobalKey<GameMenuState>();

  /// The platform draws no scrollbars. The menus draw their own.
  static final _noScrollbars = const MaterialScrollBehavior().copyWith(
    scrollbars: false,
  );
  late final _menuShots = mcsmPath(
    'runs/menu-${DateTime.now().toIso8601String().replaceAll(':', '')}',
  );

  /// Takes the menu's picture as `<n>.png` under the run's menu folder, at
  /// the window's device pixels, as the screen shows the menu.
  Future<void> _menuShot(int n) => takeMenuShot(
    _menuKey,
    View.of(context).devicePixelRatio,
    File('$_menuShots/$n.png'),
    _log,
  );

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      scrollBehavior: _noScrollbars,
      theme: ThemeData.dark(useMaterial3: true),
      builder: (context, child) => UiActiveInputScope(child: child!),
      home: _menu
          ? _coveredMenu()
          : _launcher
          ? Launcher(
              gameSaves: _gameSaves,
              debugSaves: _debugSaves,
              debugMenu: _debugMenu,
              episode: _episode,
              inputDevice: widget.args.inputDevice,
              pads: _pads == null && !widget.args.pad
                  ? const []
                  : (_hostPads ??= HostPads()).devices(),
              onInputDevice: (d) => setState(() {
                widget.args.inputDevice = d;
                _settings.inputDevice = d;
              }),
              renderPrefs: widget.args.renderPrefs,
              onRenderPref: _setRenderPref,
              onNewGame: (choices) => _launch(
                null,
                start: {'kind': 'episode', 'choices': ?choices},
              ),
              onContinue: (save) =>
                  _launch(null, start: {'kind': 'continue', 'save': ?save}),
              onDebugSave: (d) => _launch(
                't:${d.t}',
                route: InputReplay.file(d.route),
                fallback: d.fallback,
              ),
              onDebugEntry: (e) => _launch(
                null,
                start: {
                  'kind': 'debug',
                  'script': e.script,
                  'command': ?e.command,
                },
              ),
            )
          : s == null && _fromMenu && _kits.kit != null
          ? UiTheme(kit: _kits.kit!, child: const UiLoadingScreen())
          : s == null
          // Material: text without it draws Flutter's yellow "missing
          // Material" underline.
          ? Material(
              color: Colors.black,
              child: Center(
                child: Text(
                  _status,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ),
            )
          : PlayerApp(
              s,
              key: ValueKey(_generation),
              until: widget.args.until,
              recordFrames: widget.args.recordFrames,
              historySeconds: widget.args.historySeconds,
              catchGlitches: widget.args.catchGlitches,
              reviewAt: widget.args.reviewAt,
              shotAt: widget.args.shotAt,
              shotScale: widget.args.shotScale,
              panel: widget.args.panel,
              keepTicking: widget.args.background,
              pads: _pads,
              inputDevice: widget.args.inputDevice,
              // The player's remapping is for its own starts only.
              // Scripted, captured and unattended runs keep the game's
              // inputs.
              bindings: widget.args.plainStart ? _bindings : null,
              gcPaced: widget.args.gcPaced,
              gcIdle: widget.args.gcIdle,
              gcCompact: widget.args.gcCompact,
              gcRounds: widget.args.gcRounds,
              pace: widget.args.pace,
              log: _log,
              debug: debug,
              golden: _golden,
              onRestart: (target, route) {
                final run = _fromMenu ? _menuRun : null;
                final start = menuRunStart(route.start, run);
                _menuRun = menuRunIn(_menuRun, start, route.replay);
                _open(
                  target,
                  route: route.replay,
                  script: route.script,
                  none: route.replay == null && route.script == null,
                  start: start,
                  fallback: menuRunStart(route.fallback, run),
                  liveAfter: true,
                );
              },
              onLauncher: _backToLauncher,
              playthrough: _menuRun?.start['slot'] as String?,
              onFinished: _finished,
              // A capture takes no input and shows no Settings.
              menuSettings: widget.args.capture == null
                  ? () => (options: _options, catalog: _catalog)
                  : null,
            ),
    );
  }
}
