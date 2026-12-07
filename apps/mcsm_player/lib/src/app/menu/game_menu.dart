// The game-wide main menu in S2's look, with one episode select of both
// seasons' episodes in story order and the scenes sliced on their own, New
// Game and Continue, the saves of each season's store and the settings.
// The menu runs before an episode is loaded. Its backdrop is S2's key
// art as a picture. The texts are the seasons' own (menu_service.dart).
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_paths/mcsm_paths.dart' show SliceOverlays, gameDir;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart'
    show AudioDevice, AudioOpened;
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

import '../brightness.dart';
import '../debug/saves.dart' show launcherData;
import '../launch/args.dart' show InputDevice;
import '../launch/audio_output.dart' show AudioOutputChoice;
import '../launch/graphics_options.dart';
import '../launch/launcher.dart' show inputChoices, selectedInput;
import '../platform/active_input.dart' show ActiveInputWatch;
import '../platform/bindings.dart' show InputBindings;
import '../platform/window_mode.dart' show WindowModes;
import '../setup/game_tab.dart' show setupMenuPage;
import '../setup/setup_controller.dart';
import '../update/updater.dart';
import 'choice_record.dart';
import 'credits_data.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'jesse_choice.dart';
import 'licences.dart';
import 'menu_look.dart';
import 'menu_pages.dart';
import 'menu_service.dart';
import 'menu_volumes.dart';
import 'playthrough.dart' show nextFreeSlot;
import 'save_preview_render.dart' show SavePreviewRenderer;
import 'settings_tabs.dart' show MenuOptions, brightnessPage;
import 'window_mode_row.dart';

part 'menu_pointer_presses.dart';
part 'menu_presses.dart';

/// A start the menu asks for, [entry]'s slice booted as [start] says. The
/// start is bootStart's map, `episode` with its `choices`, `continue` with a
/// `save` or `treehouse`.
typedef MenuStart = ({CatalogEntry entry, Map<String, Object?> start});

/// A popup of the menu with its header, its message and its buttons.
typedef MenuPopup = ({
  String header,
  String message,
  List<UiPopupButton> buttons,
});

/// The game menu's settings that are the player's own and not the game's
/// prefs, the input device and the graphics options.
final class PlayerOptions {
  PlayerOptions({
    required this.inputDevice,
    required this.pads,
    this.padInUse = '',
    required this.renderPrefs,
    required this.onInputDevice,
    this.prompts,
    this.onPrompts,
    required this.onRenderPref,
    required this.bindings,
    required this.onBindings,
    this.audio = const AudioOutputChoice(),
    this.audioDevices = const [],
    this.audioOpened,
    this.onAudio,
    this.menuLook = MenuLook.seasonTwo,
    this.onMenuLook,
  });

  final InputDevice inputDevice;
  final List<PadDevice> pads;

  /// The name of the pad that was read last, empty before the first
  /// reading. It may name a pad that is no longer in [pads].
  final String padInUse;
  final Map<String, String> renderPrefs;
  final void Function(InputDevice) onInputDevice;

  /// The style of a pad's glyphs that the player chose, null for the pad
  /// in use, which [onPrompts] keeps.
  final UiPadStyle? prompts;
  final void Function(UiPadStyle?)? onPrompts;
  final void Function(String key, String? value) onRenderPref;

  /// The player's remapping of the keyboard, the mouse and a pad, which
  /// [onBindings] keeps after each change.
  final InputBindings bindings;
  final void Function(InputBindings) onBindings;

  /// The audio output that the player chose, the output devices and the
  /// device that plays now. [onAudio] keeps and applies a new choice.
  final AudioOutputChoice audio;
  final List<AudioDevice> audioDevices;
  final AudioOpened? audioOpened;
  final void Function(AudioOutputChoice)? onAudio;

  /// The look of the main menu that the player chose, which [onMenuLook]
  /// keeps and applies.
  final MenuLook menuLook;
  final void Function(MenuLook)? onMenuLook;
}

class GameMenu extends StatefulWidget {
  const GameMenu({
    super.key,
    required this.catalog,
    required this.stores,
    required this.options,
    required this.onStart,
    required this.onExit,
    this.seasons,
    this.presses = const [],
    this.onShot,
    this.backdrop,
    this.backdropShown = false,
    this.onBackdropSeason,
    this.previews,
    this.volumes,
  });

  /// The volumes of the menu's audio, which follow the game's prefs.
  final MenuVolumes? volumes;

  /// The renderer of the previews that Save Files asks for. Without it Save
  /// Files shows the previews the saves have.
  final SavePreviewRenderer? previews;

  /// The live 3D backdrop of the main page, the list pages and the
  /// settings, which shows once [backdropShown]. The still key art stands
  /// in until then.
  final Widget? backdrop;
  final bool backdropShown;

  /// Called once the seasons are read, with the season whose main menu
  /// scene the backdrop shows. It is the season of the newest save, S2
  /// without saves.
  final ValueChanged<int>? onBackdropSeason;

  /// The ids of the buttons to press in turn, a second apart once the
  /// seasons' texts are read (`--menu-press`). The id `wait` presses nothing, `wait:<ms>` waits that long more, `enter` presses the
  /// focused control as Enter does, `delete` and `delete2` run the focused
  /// row's first and second actions as Delete and Shift with Delete do,
  /// `back` goes back a page, `up` and `down` move the focus as the arrow keys do, `page`, `home` and `end` scroll a credits roll, `left` and
  /// `right` change the focused value as they do. On the
  /// episode select a card's id selects that card, `action` presses its
  /// button and `more` opens its More Options. On the settings a tab's id
  /// shows that tab and a row's id presses that row. `move:<x>:<y>`,
  /// `click`, `wheel:<dy>` and `pan:<dx>:<dy>` work a mouse and a trackpad
  /// (menu_pointer_presses.dart).
  final List<String> presses;

  /// Saves the picture of the menu as the [n]th shot, before each press and
  /// after the last.
  final Future<void> Function(int n)? onShot;

  /// The seasons' texts, saves and prefs when already read; the menu reads
  /// them itself when null.
  final Map<int, MenuSeasonData>? seasons;

  final Map<int, List<CatalogEntry>> catalog;

  /// Each season's user store. A season without one does not write prefs.
  final Map<int, String?> stores;
  final PlayerOptions options;
  final void Function(MenuStart start) onStart;
  final VoidCallback onExit;

  @override
  State<GameMenu> createState() => GameMenuState();
}

class GameMenuState extends State<GameMenu> {
  /// The still picture of the main page in the menu's look.
  String get stillArt =>
      menuStillArt(menuLookOf(widget.catalog, widget.options.menuLook));

  /// The pages open, the top one shown.
  final pages = <String>['main'];

  /// The focused button of each page left, to come back to it.
  final focusOf = <String, String>{};

  /// Notifies the hint line that the selected card of a carousel changed.
  final _cardChanged = ValueNotifier<int>(0);

  /// Selects [card] on the carousel page [page].
  void selectCard(String page, String card) {
    focusOf[page] = card;
    _cardChanged.value++;
  }

  /// Each season's texts, saves and prefs, once read.
  final seasons = <int, MenuSeasonData>{};

  /// Each season's record of its playthroughs' consequential choices, once
  /// read.
  final marks = <int, List<MenuMark>>{};

  /// Prefs the player changed and not yet written, by key.
  final _pending = <String, Object>{};
  Timer? _write;

  /// The popup shown over the page, which asks before a step.
  MenuPopup? popup;

  /// The deletions of saves under way, each with the season's read after
  /// it. Null when none is.
  Future<void>? get deleting => _deleting;
  Future<void>? _deleting;

  /// The settings' tab shown, an index of [settingsTabIds].
  int settingsTab = 0;

  void setSettingsTab(int tab) => setState(() => settingsTab = tab);

  /// The tab shown of each tab page but Settings and Save Files, by the
  /// page's name.
  final tabOf = <String, int>{};

  void setTabOf(String page, int tab) => setState(() => tabOf[page] = tab);

  /// The episodes' shipped debug menus by slice, once read.
  final debugMenus = <String, List<DebugMenuEntry>>{};

  void setDebugMenu(String slice, List<DebugMenuEntry> entries) =>
      setState(() => debugMenus[slice] = entries);

  final _credits = <int, List<UiCredits>>{};

  /// The credits of [season]'s episodes, read once.
  List<UiCredits> credits(int season) => _credits[season] ??= seasonCredits(
    season,
    (e) => text('label_episode$e', 'Episode $e'),
  );

  /// The licences of the player's code, once read.
  List<MenuLicence> licences = const [];

  /// The game folder's overlays as the About page lists them, once read.
  List<({String name, bool mod, String? at, String note, int? loose})>
  overlays = const [];

  /// The Save Files page's tab shown, a season's.
  int savesTab = 0;

  void setSavesTab(int tab) => setState(() => savesTab = tab);

  /// The earlier episodes' choices a new game of a later episode reads, one
  /// of bootStart's `choices` `save`, `random`, `A` or `B`.
  String choices = 'save';

  /// The Jesse a new playthrough of each season starts with, its Player
  /// Choice. Until picked, the season's default.
  final _jesse = <int, int>{};

  int jesseOf(int season) => _jesse[season] ?? defaultJesse(season);

  void setJesse(int season, int choice) =>
      setState(() => _jesse[season] = choice);

  /// The Season One playthrough whose choices a new game of S2's first
  /// episode imports, its save slot, null for Start Now's premade save.
  /// Until chosen, S1's current playthrough.
  String? get importSlot => _importChosen
      ? _importSlot
      : (seasons[1]?.saves.isEmpty ?? true)
      ? null
      : currentSlot(this, 1);
  String? _importSlot;
  bool _importChosen = false;

  void setImportSlot(String? slot) => setState(() {
    _importSlot = slot;
    _importChosen = true;
  });

  final _carousel = GlobalKey<UiCarouselState>();

  @override
  void initState() {
    super.initState();
    updater.addListener(_setupChanged);
    // The check is quiet: a failure only writes a log line.
    unawaited(
      updater.menuOpened(enabled: updateCheckOn(widget.options.renderPrefs)),
    );
    unawaited(
      readLicences().then((l) {
        if (mounted) setState(() => licences = l);
      }),
    );
    unawaited(
      Isolate.run(() => SliceOverlays.listed(gameDir())).then((o) {
        if (mounted) setState(() => overlays = o);
      }),
    );
    // The first start opens the brightness calibration over the main page;
    // an unattended run that presses buttons starts on the main page.
    if (!brightnessSet(widget.options.renderPrefs) && widget.presses.isEmpty) {
      pages.add(brightnessPage);
    }
    WindowModes.shared.addListener(_windowed);
    if (widget.seasons case final given?) {
      seasons.addAll(given);
      _settleVolumes();
      unawaited(_press());
      return scheduleMicrotask(_windowed);
    }
    var reads = 0;
    void read() {
      if (++reads < widget.catalog.length || !mounted) return;
      _windowed();
      _settleVolumes();
      widget.onBackdropSeason?.call(latestSave(this)?.$1.season ?? 2);
      if (seasons.length == widget.catalog.length) unawaited(_press());
    }

    for (final season in widget.catalog.keys) {
      _readSeason(season).then((_) => read(), onError: (Object _) => read());
    }
  }

  /// Reads [season]'s texts, saves and prefs, then its record of choices.
  /// Completes once the first are read.
  Future<void> _readSeason(int season) async {
    final list = widget.catalog[season] ?? const <CatalogEntry>[];
    final first = list.firstOrNull;
    if (first == null) return;
    final d = await readMenuSeason(
      first.path,
      widget.stores[season],
      menuTextNodes(season),
      otherSeasons: {
        for (final MapEntry(key: s, value: l) in widget.catalog.entries)
          if (s != season)
            for (final e in l) e.episodeSet.toLowerCase(),
      },
    );
    if (!mounted) return;
    setState(() => seasons[season] = d);
    final marking = readChoiceMarks(widget.stores[season], [
      for (final e in list)
        if (e.isEpisode) (number: e.number, path: e.path, set: e.episodeSet),
    ]);
    unawaited(
      marking.then((m) {
        if (mounted) setState(() => marks[season] = m);
      }, onError: (Object _) {}),
    );
  }

  /// Deletes [season]'s save [bundle] of the playthrough [slot], or the
  /// whole playthrough when [bundle] is null, as the game deletes them.
  /// The lists leave them out at once and show the store as read again
  /// after the deletion.
  void deleteSaves(int season, String slot, {String? bundle}) {
    final store = widget.stores[season];
    final first = widget.catalog[season]?.firstOrNull;
    if (store == null || first == null) return;
    // A preview under way would write the deleted save's picture.
    widget.previews?.drop();
    setState(() {
      if (seasons[season] case final d?) {
        seasons[season] = d.without(slot, bundle: bundle);
      }
      if (bundle == null) {
        if (marks[season] case final m?) {
          marks[season] = [
            for (final k in m)
              if (k.slot != slot) k,
          ];
        }
        if (season == 1 && _importSlot == slot) _importChosen = false;
      }
    });
    Future<void> run() async {
      try {
        await deleteMenuSaves(first.path, store, slot: slot, save: bundle);
      } on Object catch (e) {
        // ignore: avoid_print
        print(
          'mcsm_player: menu: the deletion of ${bundle ?? slot} failed '
          '($e); the lists show the store as it is',
        );
      }
      try {
        await _readSeason(season);
      } on Object catch (e) {
        // ignore: avoid_print
        print(
          'mcsm_player: menu: the read of season $season after a deletion '
          'failed ($e); the lists leave the deleted saves out',
        );
      }
    }

    final next = (_deleting ?? Future<void>.value()).then((_) => run());
    _deleting = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_deleting, next)) _deleting = null;
      }),
    );
  }

  /// Asks with the menus' popup before [onOk], with Cancel first and
  /// focused and [ok] second, as the game's UI_Confirm asks
  /// [SRC UI_Popup.lua, DialogBox.lua].
  void confirm(
    String header,
    String message,
    VoidCallback onOk, {
    String? ok,
  }) => setState(
    () => popup = (
      header: header,
      message: message,
      buttons: [
        UiPopupButton(text('label_cancel', 'Cancel'), back),
        UiPopupButton(ok ?? text('label_ok', 'OK'), () {
          setState(() => popup = null);
          onOk();
        }),
      ],
    ),
  );

  /// The last focused node in the tree, for the presses' keys. While the
  /// window is not active Flutter parks the focus on its root scope outside
  /// the tree until the window returns. An unattended run's window loses its
  /// activation whenever another window takes it.
  FocusNode? _lastFocus;

  void _keepFocus() {
    if (primaryFocus?.context != null) _lastFocus = primaryFocus;
  }

  /// Shows the window mode as it changed and makes the game's Windowed pref
  /// follow it.
  void _windowed() {
    if (!mounted) return;
    setState(() {});
    syncWindowedPref(WindowModes.shared, pref(windowedPref), setPref);
  }

  @override
  void dispose() {
    WindowModes.shared.removeListener(_windowed);
    _artTimer?.cancel();
    FocusManager.instance.removeListener(_keepFocus);
    _write?.cancel();
    _flush();
    _cardChanged.dispose();
    _setup?.removeListener(_setupChanged);
    updater.removeListener(_setupChanged);
    super.dispose();
  }

  /// The text of [node] in the seasons' own texts (S2's first), else
  /// [fallback].
  String text(String node, String fallback) =>
      seasons[2]?.texts[node] ?? seasons[1]?.texts[node] ?? fallback;

  /// The pref [key], from the seasons' stores (S2's first) unless changed
  /// here.
  Object? pref(String key) =>
      _pending[key] ?? seasons[2]?.prefs[key] ?? seasons[1]?.prefs[key];

  /// Sets the game's pref [key] in every season's store, as its Options
  /// menu sets it. The writes wait for the changes to stop for a moment.
  void setPref(String key, Object value) {
    setState(() => _pending[key] = value);
    _write?.cancel();
    _write = Timer(const Duration(milliseconds: 600), _flush);
  }

  void _flush() {
    if (_pending.isEmpty) return;
    final changes = Map<String, Object>.of(_pending);
    for (final MapEntry(key: season, value: list) in widget.catalog.entries) {
      final store = widget.stores[season];
      final first = list.firstOrNull;
      if (store == null || first == null) continue;
      unawaited(writeMenuPrefs(first.path, store, changes).catchError((_) {}));
      final d = seasons[season];
      if (d != null) d.prefs.addAll(changes);
    }
  }

  void open(String page) => setState(() {
    pages.add(page);
  });

  /// The Game Setup of Settings, Game, made and searched when first shown.
  SetupController get setup =>
      _setup ??= SetupController.shared..addListener(_setupChanged);
  SetupController? _setup;

  void _setupChanged() {
    if (mounted) setState(() {});
  }

  /// The player's updates, which the main page and Settings, Game show.
  final updater = Updater.shared;

  /// Shows the Game Setup at its tab [tab].
  void openSetup(int tab) {
    if (!pages.contains(setupMenuPage)) {
      unawaited(setup.search());
      unawaited(setup.readFreeSpace());
    }
    setup.setTab(tab);
    if (tab == 3) unawaited(setup.runChecks());
    open(setupMenuPage);
  }

  void back() {
    if (popup != null) {
      setState(() => popup = null);
      return;
    }
    if (pages.length < 2) return;
    // Save Files' previews render only while it shows.
    if (pages.last == 'saves') widget.previews?.drop();
    setState(pages.removeLast);
  }

  /// Starts [entry] as [start] says, in the overlay of the playthrough's
  /// Jesse: a new playthrough's `jesse`, else its save slot's.
  void start(CatalogEntry entry, Map<String, Object?> start) {
    final choice =
        (start['jesse'] as num?)?.toInt() ??
        seasons[entry.season]?.jesse[start['slot']];
    if (choice != null) {
      entry = entry.withJesse(jesseVoice(entry.season, choice));
    }
    // The menu locks the starts of an overlay this player does not play.
    if (entry.problem != null) return;
    _write?.cancel();
    _flush();
    // A deletion under way ends before the episode reads the store.
    if (_deleting case final d?) {
      unawaited(d.then((_) => widget.onStart((entry: entry, start: start))));
      return;
    }
    widget.onStart((entry: entry, start: start));
  }

  /// Asks before the game quits, as S2's main menu asks [SRC Menu_Main.lua].
  void quit() => confirm(
    text('popup_quit_header', 'Quit'),
    text('popup_quit_message', 'Are you sure you want to quit?'),
    widget.onExit,
  );

  void setChoices(String mode) => setState(() => choices = mode);

  /// The input device's choices for the controls page.
  List<(InputDevice, String)> get inputs =>
      inputChoices(widget.options.inputDevice, widget.options.pads);

  InputDevice get input =>
      selectedInput(widget.options.inputDevice, widget.options.pads);

  List<GraphicsOption> get graphics => graphicsOptions;

  /// The hint of a pad's top button on an episode select whose cards have
  /// More Options.
  /// The selected card of [c] has an action. A page without cards has its
  /// Select.
  bool _cardStarts(UiCarouselPage? c) {
    if (c == null) return true;
    final id = focusOf[c.id] ?? c.focus;
    final card =
        c.cards.where((e) => e.id == id).firstOrNull ?? c.cards.firstOrNull;
    return !(card?.unavailable ?? false);
  }

  String? _moreHint(UiCarouselPage? c) =>
      c != null && c.cards.any((e) => e.legend.any((l) => l.onPressed != null))
      ? stripMarkup(text('legend_moreOptions', 'More Options')).trim()
      : null;

  late final _volumes = widget.volumes ?? MenuVolumes.shared;

  void _settleVolumes() => _volumes.settle(
    stores: widget.stores.values,
    prefs: [for (final d in seasons.values) d.prefs],
    setPref: setPref,
  );

  @override
  Widget build(BuildContext context) {
    // The menu's audio plays at the volume prefs, as an episode's does.
    _volumes.follow(pref);
    if (pages.last == brightnessPage) return _brightness();
    if (UiSettingsExtensions.pageOf(pages.last, MenuOptions(this))
        case final page?) {
      return page;
    }
    final shown = pages.last;
    final page = buildMenuPage(this, shown);
    // A settings page of an episode draws over that episode's art.
    final ownArt = page.settings != null ? page.backdrop : null;
    final keyArtShown = page.side
        ? page.backdrop == stillArt
        : page.carousel == null && ownArt == null;
    _coverArt(!keyArtShown);
    final Widget screen = page.settings != null
        ? ownArt != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    UiImage(ownArt, cover: true),
                    const ColoredBox(color: _dim),
                    UiSettingsScreen(
                      page.settings!,
                      key: const ValueKey('settings'),
                    ),
                  ],
                )
              : UiSettingsScreen(
                  page.settings!,
                  key: const ValueKey('settings'),
                )
        : page.carousel != null
        ? UiCarousel(page.carousel!, key: _carousel)
        : page.side
        ? UiSideMenu(
            page.page,
            key: ValueKey(page.page.id),
            backdrop: page.backdrop == stillArt ? null : page.backdrop,
            firstItemTop: shown == 'main'
                ? _mainListTop
                : UiSideLayout.firstItemTop,
            // The bottom of the main page darkens under the logo row.
            shade: shown == 'main' ? const _BottomShade() : null,
          )
        : UiListMenu(page.page, key: ValueKey(page.page.id));
    return UiView(
      fill: true,
      background: const ColoredBox(color: Color(0xFF000000)),
      child: Stack(
        children: [
          // The main page shows the main menu's key art. The list pages and
          // the settings show it dimmed where S2 draws its dirt. The still
          // picture fades out once the live backdrop draws.
          // The live backdrop stays mounted under the pages that cover it,
          // paused while hidden.
          // A page that covers it hides it once that page has faded in.
          if (widget.backdrop case final live?)
            Positioned.fill(
              key: const ValueKey('menu-live'),
              child: Visibility(
                visible: !_artCovered,
                maintainState: true,
                child: _Cover(live),
              ),
            ),
          if (!_artCovered)
            Positioned.fill(
              key: const ValueKey('menu-still'),
              child: AnimatedOpacity(
                opacity: widget.backdropShown ? 0 : 1,
                duration: const Duration(milliseconds: 600),
                child: UiImage(stillArt, cover: true),
              ),
            ),
          // The list pages and the settings dim it, fading with the page.
          // The layers carry keys: the still art goes once covered, and the
          // pages' layer keeps its state.
          Positioned.fill(
            key: const ValueKey('menu-dim'),
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: keyArtShown && !page.side ? 1 : 0,
                duration: _pageFade,
                child: const ColoredBox(color: _dim),
              ),
            ),
          ),
          // A new page fades in with a short slide while the old one fades
          // out.
          Positioned.fill(
            key: const ValueKey('menu-pages'),
            child: AnimatedSwitcher(
              duration: _pageFade,
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, a) {
                // The page going out takes no pointer and no keys. Its
                // widgets keep their places in the tree and their state
                // while it fades.
                final out = child.key != ValueKey(shown);
                return IgnorePointer(
                  ignoring: out,
                  child: ExcludeFocus(
                    excluding: out,
                    child: FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0.03, 0),
                          end: Offset.zero,
                        ).animate(a),
                        child: child,
                      ),
                    ),
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey(shown),
                child: FocusScope(
                  autofocus: true,
                  child: page.settings != null
                      ? screen
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            screen,
                            if (shown == 'main') ..._mainLogos(),
                            ValueListenableBuilder(
                              valueListenable: _cardChanged,
                              builder: (_, _, _) => UiHintLine(
                                uiListHints(
                                  main: shown == 'main',
                                  cards: page.carousel != null,
                                  select: _cardStarts(page.carousel),
                                  more: _moreHint(page.carousel),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
          // Over the page's list, which takes no room of it; it takes no
          // pointer.
          if (page.body case final body?)
            Positioned.fill(key: const ValueKey('menu-body'), child: body),
          if (popup case final p?)
            Positioned.fill(
              key: const ValueKey('menu-popup'),
              child: FocusScope(
                key: ObjectKey(p),
                autofocus: true,
                child: UiPopup(
                  header: p.header,
                  message: p.message,
                  buttons: p.buttons,
                  onBack: back,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The dimming of the art under the list pages and the settings.
  static const _dim = Color(0xA6000000);

  /// The time a page fades and slides in.
  static const _pageFade = Duration(milliseconds: 220);

  /// The page shown covers the backdrop and the still key art, which stop
  /// drawing once that page has faded in.
  bool _artCovered = false;
  Timer? _artTimer;

  void _coverArt(bool covered) {
    if (!covered) {
      _artTimer?.cancel();
      _artTimer = null;
      _artCovered = false;
      return;
    }
    if (_artCovered || _artTimer != null) return;
    _artTimer = Timer(_pageFade, () {
      _artTimer = null;
      if (mounted) setState(() => _artCovered = true);
    });
  }

  /// The main page's logos. The game's is at the top left over the list,
  /// at the list's left edge. Prismarine's and the game's makers' are in one
  /// row at the bottom right, as far from the right edge as the list is
  /// from the left one, centred on one line by their main words and spaced
  /// evenly. They fade and slide with the page.
  List<Widget> _mainLogos() => [
    // The logo's art leans right, and its lowest letter's edge is 6
    // reference pixels into the picture.
    const UiAt(left: _mainMargin - 6, top: _mainTop, child: _GameTitle()),
    ..._logoRow(),
  ];

  /// The brightness calibration, which keeps the value shown when it
  /// closes.
  Widget _brightness() {
    final o = widget.options;
    final v = brightnessOf(o.renderPrefs);
    return UiView(
      fill: true,
      background: const ColoredBox(color: Color(0xFF000000)),
      child: FocusScope(
        autofocus: true,
        child: BrightnessSetup(
          value: v,
          onChanged: (x) => o.onRenderPref(brightnessKey, brightnessValue(x)),
          onDone: () {
            o.onRenderPref(brightnessKey, brightnessValue(v));
            back();
          },
        ),
      ),
    );
  }
}

/// The main page's places in reference pixels. The list's buttons and the
/// logo row keep [_mainMargin] from the view's left and right edges. The
/// game's logo starts at [_mainTop], [_mainLogoGap] above the first button.
const _mainMargin = UiSpace.margin;
const _mainTop = 124.0;
const _mainLogoHeight = 136.0;
const _mainLogoGap = 64.0;

/// The first row's top: the list button's stone starts 13 reference pixels
/// into its row.
const _mainListTop = _mainTop + _mainLogoHeight + _mainLogoGap - 13;

/// The game's Minecraft: Story Mode logo, [_mainLogoHeight] reference
/// pixels high. S1's title mesh is 5.12 by 1.65 units over the texture's
/// rows from 0.206 to 0.767 [SRC S1 ui_menu_title.d3dmesh].
class _GameTitle extends StatelessWidget {
  const _GameTitle();

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: _mainLogoHeight * 5.12 / 1.651 * px,
      height: _mainLogoHeight * px,
      child: const UiImage(
        'ui_menu_title',
        region: Rect.fromLTRB(0, 0.2059, 1, 0.7666),
        fallback: Color(0x00000000),
      ),
    );
  }
}

/// A light shade from black at the view's bottom to transparent 1024
/// reference pixels above it, the menus' dimming shade under the logo row.
class _BottomShade extends StatelessWidget {
  const _BottomShade();

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: 1024 * UiScale.of(context),
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: UiShade.dim(const Color(0xE6000000), hold: 0.06),
            stops: UiShade.dimStops(hold: 0.06),
          ),
        ),
      ),
    ),
  );
}

/// A logo of the logo row: its asset, its picture's size in pixels and the
/// rows of its main word in the picture, which set its size and its height
/// in the row.
typedef _RowLogo = ({String asset, Size size, double top, double bottom});

/// The logo row's marks from the left [LOCAL the assets' pixels]:
/// prismarine's x-height, Telltale's x-height and Mojang's capitals without
/// the STUDIOS line.
const _rowLogos = <_RowLogo>[
  (asset: 'assets/prismarine.png', size: Size(1115, 222), top: 60, bottom: 164),
  (asset: 'assets/telltale.png', size: Size(1868, 258), top: 65, bottom: 198),
  (asset: 'assets/mojang.png', size: Size(1353, 320), top: 0, bottom: 208),
];

/// The height of each logo's main word in reference pixels, the gap between
/// the logos, and the line through the main words' middles, up from the
/// view's bottom. The row takes about 28 % of the width at 16:9, and its
/// lowest edge, Mojang's STUDIOS line, is the theme's large step above the
/// hint line under it.
const _rowWordHeights = [13.4, 14.8, 20.8];
const _rowGap = 29.0;
const _rowLine = 124.0;

/// The logo row at the view's bottom right, its last logo [_mainMargin]
/// from the right edge, the logos' main words centred on one line.
List<Widget> _logoRow() {
  final out = <Widget>[];
  var right = _mainMargin;
  for (var i = _rowLogos.length - 1; i >= 0; i--) {
    final l = _rowLogos[i];
    final k = _rowWordHeights[i] / (l.bottom - l.top);
    final w = l.size.width * k, h = l.size.height * k;
    final middle = (l.top + l.bottom) / 2 * k;
    out.add(
      UiAt(
        right: right,
        bottom: _rowLine - (h - middle),
        child: _Logo(l.asset, w, h),
      ),
    );
    right += w + _rowGap;
  }
  return out;
}

/// A logo of the app's assets, [w] by [h] reference pixels.
class _Logo extends StatelessWidget {
  const _Logo(this.asset, this.w, this.h);

  final String asset;
  final double w, h;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return IgnorePointer(
      child: Image.asset(
        asset,
        width: w * px,
        height: h * px,
        // The logos are pictures of a higher resolution than drawn.
        filterQuality: FilterQuality.medium,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// [child] at 16:9, scaled to cover the menu's view and cut to it, as the
/// still key art covers it.
class _Cover extends StatelessWidget {
  const _Cover(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth > c.maxHeight * 16 / 9
          ? c.maxWidth
          : c.maxHeight * 16 / 9;
      return ClipRect(
        child: OverflowBox(
          minWidth: w,
          maxWidth: w,
          minHeight: w * 9 / 16,
          maxHeight: w * 9 / 16,
          child: child,
        ),
      );
    },
  );
}
