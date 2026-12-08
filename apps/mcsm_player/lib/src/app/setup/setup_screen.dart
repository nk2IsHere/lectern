// The Game Setup screen as the first start's page in place of the main
// menu in the setup's own look, with the actions that its rows take.
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../menu/game_catalog.dart' show readCatalog;
import '../menu/menu_kit.dart' show MenuAudio;
import '../menu/menu_look.dart';
import '../menu/menu_volumes.dart';
import 'ready_popup.dart';
import 'setup_controller.dart';
import 'setup_declared.dart' show seasonOfId;
import 'setup_look.dart';
import 'setup_pages.dart';
import 'setup_texts.dart' show seasonName;

/// The setup's page of [c] with the actions that change [c]. [onPlay]
/// leaves the setup for the main menu, [onBack] leaves the setup, and
/// [onStart] starts the conversion. [volumes] are the rows of the volumes.
UiSettingsPage setupPageOf(
  SetupController c, {
  VoidCallback? onBack,
  VoidCallback? onPlay,
  VoidCallback? onStart,
  VoidCallback? onPause,
  VoidCallback? onContinue,
  VoidCallback? onShowLog,
  VoidCallback? onFullCheck,
  List<String> path = const ['Game Setup'],
  String? focus,
  List<UiSetting> volumes = const [],
}) => setupPage(
  c.state,
  SetupActions(
    onTab: c.setTab,
    onBack: onBack ?? () => c.tab > 0 ? c.setTab(c.tab - 1) : null,
    onSearch: () => unawaited(c.search()),
    onNext: () => c.setTab(1),
    onChooseInstall: (season) => unawaited(_chooseInstall(c, season)),
    onPickInstall: (season, i) => unawaited(c.pickInstall(season, i)),
    onChooseFolder: () => unawaited(_chooseFolder(c)),
    onSeasons: c.setSeasons,
    onOption: c.setOption,
    onTasks: c.setTasks,
    onStart:
        onStart ??
        () {
          c.setTab(2);
          unawaited(c.convert());
        },
    onPause: onPause ?? c.pause,
    onContinue: onContinue ?? () => unawaited(c.convert()),
    onShowLog: onShowLog ?? () => unawaited(c.showLog()),
    onFullCheck: onFullCheck ?? () => unawaited(c.fullCheck()),
    onChecks: () => unawaited(c.runChecks()),
    onPlay: onPlay,
  ),
  tab: c.tab,
  path: path,
  focus: focus,
  volumes: volumes,
);

Future<void> _chooseInstall(SetupController c, int season) async {
  final dir = await getDirectoryPath(
    initialDirectory: c.state.installs[season]?.report?.dir,
    confirmButtonText: 'Choose',
  );
  if (dir != null) await c.chooseInstall(season, dir);
}

Future<void> _chooseFolder(SetupController c) async {
  final dir = await getDirectoryPath(
    initialDirectory: c.state.folder,
    confirmButtonText: 'Choose',
  );
  if (dir != null) await c.chooseFolder(dir);
}

/// The setup's page over [backdrop], dimmed as the mockups show it, with
/// [over] such as a popup over it.
Widget setupView(UiSettingsPage page, String backdrop, {Widget? over}) =>
    UiView(
      fill: true,
      background: const ColoredBox(color: Color(0xFF000000)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          UiImage(backdrop, cover: true),
          const ColoredBox(color: Color(0xA6000000)),
          UiSettingsScreen(page, hints: over == null),
          ?over,
        ],
      ),
    );

/// The first start's setup. It searches for the installs, takes the
/// setup's look from the best of them and shows the setup's tabs. [onPlay]
/// opens the main menu once a season can be played and receives the
/// setup's sounds, which then belong to the menu. Its sounds play at
/// [volumes], which its rows set.
class FirstRunSetup extends StatefulWidget {
  const FirstRunSetup({
    super.key,
    required this.onPlay,
    this.controller,
    this.sound = true,
    this.muted = false,
    this.log,
    this.presses = const [],
    this.onShot,
    this.volumes,
  });

  final MenuVolumes? volumes;

  final void Function(MenuAudio? sounds) onPlay;

  /// The steps of an unattended check (`--menu-press`), one a second once
  /// the search is done. A tab's id shows that tab, `search` searches
  /// again, `start` starts the conversion, `pause` pauses it, `continue`
  /// continues it, `play` opens the main menu, which takes the steps after
  /// it, and `wait:<ms>` waits that long more. [onShot] takes the
  /// picture before each step and after the last.
  final List<String> presses;
  final Future<void> Function(int n)? onShot;
  final SetupController? controller;

  /// Plays the setup's sounds. Without it the setup opens no audio output.
  final bool sound;

  /// Renders the setup's sounds without playing them.
  final bool muted;
  final void Function(String)? log;

  @override
  State<FirstRunSetup> createState() => _FirstRunSetupState();
}

class _FirstRunSetupState extends State<FirstRunSetup> {
  late final SetupController _c = widget.controller ?? SetupController.shared;
  late final _volumes = widget.volumes ?? MenuVolumes.shared;
  UiKit? _kit;
  MenuAudio? _audio;
  String _backdrop = ownBackdrop;

  /// The seasons whose first episode the popup says is ready, null while
  /// it does not show.
  List<int>? _ready;

  /// The time since the popup showed. A press that comes at once was meant
  /// for the page under it.
  final _readyFor = Stopwatch();

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
    _volumes.addListener(_changed);
    unawaited(_loadLook());
    unawaited(_c.readFreeSpace());
    unawaited(
      _c.restore().then((_) => _c.search()).then((_) async {
        await _makeLook();
        await _press();
      }),
    );
  }

  // alloc-cold: an unattended check's few steps.
  Future<void> _press() async {
    final shot = widget.onShot;
    if (shot == null) return;
    for (final (n, p) in [...widget.presses, 'end'].indexed) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await shot(n);
      if (p.startsWith('wait:')) {
        await Future<void>.delayed(
          Duration(milliseconds: int.tryParse(p.substring(5)) ?? 0),
        );
      } else if (setupTabIds.indexOf(p) case final t when t >= 0) {
        _c.setTab(t);
      } else if (p == 'search') {
        await _c.search();
      } else if (p == 'start') {
        _c.setTab(2);
        unawaited(_c.convert());
      } else if (p == 'pause') {
        _c.pause();
      } else if (p == 'continue') {
        unawaited(_c.convert());
      } else if (p == 'play') {
        // The main menu takes the steps after this one.
        return _play();
      }
    }
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    _volumes.removeListener(_changed);
    _audio?.finish();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final fresh = _c.takeReady();
    setState(() {
      if (fresh.isEmpty) return;
      _ready = [...?_ready, ...fresh]..sort();
      _readyFor
        ..reset()
        ..start();
    });
  }

  /// Runs [then] for a press on the popup, unless the popup just showed.
  void _onPopup(VoidCallback then) {
    if (_readyFor.elapsed < const Duration(milliseconds: 500)) return;
    then();
  }

  /// Opens the main menu, which takes over the sounds.
  void _play() {
    final sounds = _audio;
    _audio = null;
    widget.onPlay(sounds);
  }

  Future<void> _loadLook() async {
    final assets = await loadSetupLook();
    if (!mounted) return;
    // The look made again after the search keeps the sounds that play.
    final audio = !widget.sound
        ? null
        : setupLookAudio(
            muted: widget.muted,
            volumes: _volumes,
            current: _audio,
            log: widget.log,
          );
    if (!identical(audio, _audio)) {
      _audio?.finish();
      _audio = audio;
      unawaited(audio?.resume());
    }
    setState(() {
      final look = MenuLook.ofSeason(setupLookSeason() ?? 0);
      _kit = UiKit(assets, sounds: audio, ownButtons: look?.ui.ownKit ?? true);
      _backdrop = setupBackdropOf(assets);
    });
  }

  /// Makes the menu's files of each usable install whose season the game
  /// folder does not hold, side by side, unless they come from that install
  /// already. The setup's look comes from [setupLookSource]'s and loads once
  /// they are made.
  Future<void> _makeLook() async {
    final reports = [
      for (final i in _c.state.installs.values)
        if (i.report case final InstallReport r when r.usable) r,
    ];
    final source = setupLookSource(reports);
    if (source == null) return;
    final held = readCatalog();
    Future<void> make(InstallReport r) async {
      final season = seasonOfId(r.season?.season ?? '');
      if (r != source && (held[season]?.any((e) => e.isEpisode) ?? false)) {
        return;
      }
      final failed = await makeMenuFiles(r);
      if (failed != null) {
        widget.log?.call(
          "setup: the menu's files of ${seasonName(season)} were not made "
          '($failed)',
        );
      }
      _c.menuFilesMade();
    }

    final others = Future.wait([
      for (final r in reports)
        if (r != source) make(r),
    ]);
    await make(source);
    if (setupLookSeason() != null) {
      _c.soundsMade();
      await _loadLook();
    }
    await others;
  }

  @override
  Widget build(BuildContext context) {
    final kit = _kit;
    if (kit == null) return const ColoredBox(color: Color(0xFF000000));
    return UiTheme(
      kit: kit,
      child: setupView(
        setupPageOf(
          _c,
          onPlay:
              _c.state.conversion.playable.isEmpty && _c.earlySeasons.isEmpty
              ? null
              : _play,
          volumes: volumeRows(
            value: (v) => _volumes[v],
            onChanged: _volumes.keep,
          ),
        ),
        _backdrop,
        over: switch (_ready) {
          final seasons? => setupReadyPopup(
            seasons,
            onMenu: () => _onPopup(() {
              setState(() => _ready = null);
              _play();
            }),
            onStay: () => _onPopup(() => setState(() => _ready = null)),
          ),
          null => null,
        },
      ),
    );
  }
}
