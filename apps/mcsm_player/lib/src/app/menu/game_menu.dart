// The game-wide main menu in S2's look, with one episode select of both
// seasons' episodes in story order and the scenes sliced on their own, New
// Game and Continue, the saves of each season's store and the settings.
// The menu runs before an episode is loaded. Its backdrop is S2's key
// art as a picture. The texts are the seasons' own (menu_service.dart).
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show PlayerVolume;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

import '../brightness.dart';
import '../debug/saves.dart' show launcherData;
import '../launch/args.dart' show InputDevice;
import '../launch/graphics_options.dart';
import '../launch/launcher.dart' show inputChoices, selectedInput;
import '../platform/bindings.dart' show InputBindings;
import 'choice_record.dart';
import 'credits_data.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'licences.dart';
import 'menu_kit.dart' show MenuAudio;
import 'menu_pages.dart';
import 'menu_service.dart';
import 'playthrough.dart' show nextFreeSlot;
import 'save_preview_render.dart' show SavePreviewRenderer;
import 'settings_tabs.dart' show brightnessPage;

/// A start the menu asks for, [entry]'s slice booted as [start] says. The
/// start is bootStart's map, `episode` with its `choices`, `continue` with a
/// `save` or `treehouse`.
typedef MenuStart = ({CatalogEntry entry, Map<String, Object?> start});

/// The game menu's settings that are the player's own and not the game's
/// prefs, the input device and the graphics options.
final class PlayerOptions {
  PlayerOptions({
    required this.inputDevice,
    required this.pads,
    required this.renderPrefs,
    required this.onInputDevice,
    required this.onRenderPref,
    required this.bindings,
    required this.onBindings,
  });

  final InputDevice inputDevice;
  final List<PadDevice> pads;
  final Map<String, String> renderPrefs;
  final void Function(InputDevice) onInputDevice;
  final void Function(String key, String? value) onRenderPref;

  /// The player's remapping of the keyboard, the mouse and a pad, which
  /// [onBindings] keeps after each change.
  final InputBindings bindings;
  final void Function(InputBindings) onBindings;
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
  });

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
  /// focused control as Enter does, `back` goes back a page, `up` and `down` move the focus as the arrow keys do, `page`, `home` and `end` scroll a credits roll, `left` and
  /// `right` change the focused value as they do. On the
  /// episode select a card's id selects that card, `action` presses its
  /// button and `more` opens its More Options. On the settings a tab's id
  /// shows that tab and a row's id presses that row.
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
  /// The pages open, the top one shown.
  final pages = <String>['main'];

  /// The focused button of each page left, to come back to it.
  final focusOf = <String, String>{};

  /// Each season's texts, saves and prefs, once read.
  final seasons = <int, MenuSeasonData>{};

  /// Each season's record of its playthroughs' consequential choices, once
  /// read.
  final marks = <int, List<MenuMark>>{};

  /// Prefs the player changed and not yet written, by key.
  final _pending = <String, Object>{};
  Timer? _write;

  /// The quit popup shows.
  bool quitting = false;

  /// The settings' tab shown, an index of [settingsTabIds].
  int settingsTab = 0;

  void setSettingsTab(int tab) => setState(() => settingsTab = tab);

  /// The tab shown of each tab page but Settings and Save Files, by the
  /// page's name.
  final tabOf = <String, int>{};

  void setTabOf(String page, int tab) => setState(() => tabOf[page] = tab);

  final _credits = <int, List<UiCredits>>{};

  /// The credits of [season]'s episodes, read once.
  List<UiCredits> credits(int season) => _credits[season] ??= seasonCredits(
    season,
    (e) => text('label_episode$e', 'Episode $e'),
  );

  /// The licences of the player's code, once read.
  List<MenuLicence> licences = const [];

  /// The Save Files page's tab shown, a season's.
  int savesTab = 0;

  void setSavesTab(int tab) => setState(() => savesTab = tab);

  /// The earlier episodes' choices a new game of a later episode reads, one
  /// of bootStart's `choices` `save`, `random`, `A` or `B`.
  String choices = 'save';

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
    unawaited(
      readLicences().then((l) {
        if (mounted) setState(() => licences = l);
      }),
    );
    // The first start opens the brightness calibration over the main page;
    // an unattended run that presses buttons starts on the main page.
    if (!brightnessSet(widget.options.renderPrefs) && widget.presses.isEmpty) {
      pages.add(brightnessPage);
    }
    if (widget.seasons case final given?) {
      seasons.addAll(given);
      unawaited(_press());
      return;
    }
    var reads = 0;
    void read() {
      if (++reads < widget.catalog.length || !mounted) return;
      widget.onBackdropSeason?.call(latestSave(this)?.$1.season ?? 2);
      if (seasons.length == widget.catalog.length) unawaited(_press());
    }

    for (final MapEntry(key: season, value: list) in widget.catalog.entries) {
      final first = list.firstOrNull;
      if (first == null) {
        read();
        continue;
      }
      readMenuSeason(
            first.path,
            widget.stores[season],
            menuTextNodes(season),
            otherSeasons: {
              for (final MapEntry(key: s, value: l) in widget.catalog.entries)
                if (s != season)
                  for (final e in l) e.episodeSet.toLowerCase(),
            },
          )
          .then((d) {
            if (!mounted) return;
            setState(() => seasons[season] = d);
            read();
            readChoiceMarks(widget.stores[season], [
              for (final e in list)
                if (e.isEpisode)
                  (number: e.number, path: e.path, set: e.episodeSet),
            ]).then((m) {
              if (mounted) setState(() => marks[season] = m);
            }, onError: (Object _) {});
          })
          .catchError((Object _) => read());
    }
  }

  /// The last focused node in the tree, for the presses' keys. While the
  /// window is not active Flutter parks the focus on its root scope outside
  /// the tree until the window returns. An unattended run's window loses its
  /// activation whenever another window takes it.
  FocusNode? _lastFocus;

  void _keepFocus() {
    if (primaryFocus?.context != null) _lastFocus = primaryFocus;
  }

  /// Returns the context that a press's key acts on. Gives a parked focus
  /// back to the last focused node first.
  Future<BuildContext?> _pressFocus() async {
    final last = _lastFocus;
    if (primaryFocus?.context == null && last?.context != null) {
      last!.requestFocus();
      await Future<void>.delayed(Duration.zero);
    }
    return primaryFocus?.context;
  }

  /// Presses [GameMenu.presses] on the pages they open, each after a shot.
  Future<void> _press() async {
    final presses = widget.presses;
    final env = Platform.environment;
    final every = int.tryParse(env['MCSM_MENU_PRESS_MS'] ?? '') ?? 1000;
    final shots = int.tryParse(env['MCSM_MENU_SHOTS'] ?? '') ?? 1;
    FocusManager.instance.addListener(_keepFocus);
    _keepFocus();
    for (var i = 0; i <= presses.length; i++) {
      await Future<void>.delayed(Duration(milliseconds: every));
      if (!mounted) return;
      if (shots > 0 && (i % shots == 0 || i == presses.length)) {
        await widget.onShot?.call(i);
      }
      if (i == presses.length || !mounted) return;
      if (presses[i] == 'wait') continue;
      if (presses[i].startsWith('wait:')) {
        final ms = int.tryParse(presses[i].substring(5)) ?? 0;
        await Future<void>.delayed(Duration(milliseconds: ms));
        continue;
      }
      if (presses[i] == 'enter') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(ctx, const ActivateIntent());
        }
        continue;
      }
      if (presses[i] == 'back') {
        back();
        continue;
      }
      if (presses[i] case 'left' || 'right') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(
            ctx,
            UiAdjustIntent(presses[i] == 'left' ? -1 : 1),
          );
        }
        continue;
      }
      if (presses[i].startsWith('debug:')) {
        _pressDebug(presses[i].substring(6));
        return;
      }
      if (presses[i] case 'up' || 'down' || 'page' || 'home' || 'end') {
        final ctx = await _pressFocus();
        if (ctx != null && ctx.mounted) {
          Actions.maybeInvoke(ctx, switch (presses[i]) {
            'up' => const DirectionalFocusIntent(TraversalDirection.up),
            'down' => const DirectionalFocusIntent(TraversalDirection.down),
            'page' => const ScrollIntent(
              direction: AxisDirection.down,
              type: ScrollIncrementType.page,
            ),
            _ => ScrollToDocumentBoundaryIntent(forward: presses[i] == 'end'),
          });
        }
        continue;
      }
      final page = buildMenuPage(this, pages.last);
      if (page.carousel case final c?) {
        _carouselPress(c, presses[i]);
        continue;
      }
      if (page.settings case final p?) {
        _settingsPress(p, presses[i]);
        continue;
      }
      final items = page.page.items;
      final button = items
          .whereType<UiMenuButton>()
          .where((b) => b.id == presses[i])
          .firstOrNull;
      if (button == null) {
        throw StateError(
          '--menu-press: page ${pages.last} has no button ${presses[i]}',
        );
      }
      button.onPressed?.call();
    }
  }

  /// Starts the episode selected on the episode select (or of the open
  /// More Options) as the button of its shipped debug menu with the script
  /// [spec] does, in a new playthrough. [spec] is `<script>` or
  /// `<script>:<n>`, the n-th button of that script. For unattended checks
  /// of an episode's end and the hand-over to the next.
  void _pressDebug(String spec) {
    final page = pages.last;
    final c = _carousel.currentState;
    final name = page.startsWith('episode:')
        ? page.substring(8)
        : c == null
        ? null
        : buildMenuPage(this, page).carousel?.cards[c.index].id;
    final e = [
      for (final l in widget.catalog.values) ...l,
    ].where((x) => x.name == name).firstOrNull;
    if (e == null) {
      throw StateError('--menu-press: debug:$spec needs an episode selected');
    }
    final at = spec.lastIndexOf(':');
    final n = at < 0 ? null : int.tryParse(spec.substring(at + 1));
    final script = n == null ? spec : spec.substring(0, at);
    final buttons = [
      for (final d in launcherData(e.path, null).debugMenu)
        if (d.script?.toLowerCase() == script.toLowerCase()) d,
    ];
    if (buttons.length < (n ?? 1)) {
      throw StateError(
        '--menu-press: ${e.name} has no debug menu button for $spec',
      );
    }
    final d = buttons[(n ?? 1) - 1];
    start(e, {
      'kind': 'debug',
      'script': d.script,
      'command': ?d.command,
      'slot': nextFreeSlot(widget.stores[e.season]),
    });
  }

  /// Presses [id] on the episode select [c]. A card's id selects it,
  /// `action` presses the selected card's button and `more` its More
  /// Options.
  void _carouselPress(UiCarouselPage c, String id) {
    final state = _carousel.currentState;
    final at = c.cards.indexWhere((x) => x.id == id);
    if (state != null && at >= 0) {
      state.select(at);
      return;
    }
    final card = state == null ? null : c.cards[state.index];
    switch (id) {
      case 'action' when card?.action != null:
        card!.action!.onPressed?.call();
      case 'more' when card?.legend.isNotEmpty ?? false:
        card!.legend.last.onPressed?.call();
      default:
        throw StateError('--menu-press: the episode select has no $id');
    }
  }

  /// Presses [id] on the settings [p]: a tab's id shows that tab and a
  /// row's id presses the row as Enter does, toggling a checkbox, stepping a
  /// choice or pressing a button.
  void _settingsPress(UiSettingsPage p, String id) {
    final tab = p.tabs.indexWhere((t) => t.id == id);
    if (tab >= 0) {
      p.onTab(tab);
      return;
    }
    switch (p.shown?.rows.where((r) => r.id == id).firstOrNull) {
      case UiSettingCheck(:final value, :final onChanged):
        onChanged(!value);
      case UiSettingChoice(:final values, :final index, :final onChanged):
        onChanged((index + 1) % values.length);
      case UiSettingButton(:final onPressed):
        onPressed();
      case UiSettingCycle(:final onStep):
        onStep(1);
      case UiSettingSlider(:final value, :final step, :final onChanged):
        onChanged((value + step).clamp(0.0, 1.0));
      // A binding waits for a key that an unattended run does not press.
      case UiSettingBinding() || UiSettingHeading() || UiSettingInfo():
        break;
      case null:
        throw StateError('--menu-press: the settings have no tab or row $id');
    }
  }

  @override
  void dispose() {
    _artTimer?.cancel();
    FocusManager.instance.removeListener(_keepFocus);
    _write?.cancel();
    _flush();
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

  void back() {
    if (quitting) {
      setState(() => quitting = false);
      return;
    }
    if (pages.length < 2) return;
    // Save Files' previews render only while it shows.
    if (pages.last == 'saves') widget.previews?.drop();
    setState(pages.removeLast);
  }

  void start(CatalogEntry entry, Map<String, Object?> start) {
    _write?.cancel();
    _flush();
    widget.onStart((entry: entry, start: start));
  }

  void quit() => setState(() => quitting = true);

  void setChoices(String mode) => setState(() => choices = mode);

  /// The input device's choices for the controls page.
  List<(InputDevice, String)> get inputs =>
      inputChoices(widget.options.inputDevice, widget.options.pads);

  InputDevice get input =>
      selectedInput(widget.options.inputDevice, widget.options.pads);

  List<GraphicsOption> get graphics => graphicsOptions;

  /// Gives the menu's sounds the volume prefs, as the game's output takes
  /// them in an episode.
  void _syncVolumes(BuildContext context) {
    if (UiTheme.of(context).sounds case final MenuAudio audio) {
      for (final v in PlayerVolume.values) {
        final x = pref(v.pref);
        audio.setVolume(v, x is num ? x.toDouble() : 1);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncVolumes(context);
    if (pages.last == brightnessPage) return _brightness();
    final shown = pages.last;
    final page = buildMenuPage(this, shown);
    final keyArtShown = page.side
        ? page.backdrop == keyArt(1)
        : page.carousel == null;
    _coverArt(!keyArtShown);
    final Widget screen = page.settings != null
        ? UiSettingsScreen(page.settings!, key: const ValueKey('settings'))
        : page.carousel != null
        ? UiCarousel(page.carousel!, key: _carousel)
        : page.side
        ? UiSideMenu(
            page.page,
            key: ValueKey(page.page.id),
            backdrop: page.backdrop == keyArt(1) ? null : page.backdrop,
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
              child: Visibility(
                visible: !_artCovered,
                maintainState: true,
                child: _Cover(live),
              ),
            ),
          if (!_artCovered)
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: widget.backdropShown ? 0 : 1,
                duration: const Duration(milliseconds: 600),
                child: UiImage(keyArt(1), cover: true),
              ),
            ),
          // The list pages and the settings dim it, fading with the page.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: keyArtShown && !page.side ? 1 : 0,
                duration: _pageFade,
                child: const ColoredBox(color: Color(0xA6000000)),
              ),
            ),
          ),
          // A new page fades in with a short slide while the old one fades
          // out.
          Positioned.fill(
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
                  child: shown == 'main'
                      ? Stack(
                          fit: StackFit.expand,
                          children: [screen, ..._mainLogos()],
                        )
                      : screen,
                ),
              ),
            ),
          ),
          // Over the page's list, which takes no room of it; it takes no
          // pointer.
          if (page.body case final body?) Positioned.fill(child: body),
          if (quitting)
            Positioned.fill(
              child: FocusScope(
                autofocus: true,
                child: UiPopup(
                  header: text('popup_quit_header', 'Quit'),
                  message: text(
                    'popup_quit_message',
                    'Are you sure you want to quit?',
                  ),
                  buttons: [
                    UiPopupButton(text('label_yes', 'Yes'), widget.onExit),
                    UiPopupButton(text('label_no', 'No'), back),
                  ],
                  onBack: back,
                ),
              ),
            ),
        ],
      ),
    );
  }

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
/// game's logo starts at [_mainTop], [_mainLogoGap] above the first button,
/// and the logo row keeps [_mainMargin] from the view's bottom.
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

/// A shade from black at the view's bottom to transparent 640 reference
/// pixels above it, along the menus' smooth falloff. The logo row's line,
/// 180 reference pixels up, is on about two thirds black over any
/// backdrop.
class _BottomShade extends StatelessWidget {
  const _BottomShade();

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: 640 * UiScale.of(context),
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: UiShade.colors(const Color(0xE6000000), hold: 0.06),
            stops: UiShade.stops(hold: 0.06),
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
/// view's bottom at the middle of the list's last button.
const _rowWordHeights = [20.6, 22.7, 32.0];
const _rowGap = 44.0;
const _rowLine = _mainMargin + 33.5;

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
