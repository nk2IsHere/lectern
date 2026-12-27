// The episode menu of both seasons. S2's episode select shows every episode
// of the game folder in story order, Season One's then Season Two's, each
// season's scenes sliced on their own after its episodes. The More Options
// list shows an episode's playthroughs [SRC Menu_Episodes.lua,
// UI_CarouselElementEpisode.lua of S2].
import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart'
    show OverlayFit, OverlayProblem, gameDeclarations;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../developer_options.dart';
import '../setup/setup_declared.dart' show optionWords;
import 'conversion_status.dart' show pendingCards;
import 'episode_art.dart';
import 'game_catalog.dart';
import 'game_menu.dart';
import 'jesse_choice.dart';
import 'menu_look.dart';
import 'menu_pages.dart';
import 'menu_service.dart';
import 'playthrough.dart' show testRunSlot;
import 'save_delete.dart';

/// The textures of the episode menu beside the kit's, S2's display art of
/// its episodes with the default Jesse and the carousel's own. The art of
/// another Jesse loads when it shows.
final episodeArt = [
  for (final l in MenuLook.values)
    if (l.displayCards)
      for (final i in _jesseArt) displayArt(i, defaultJesse(l.number)),
  ...carouselTextures,
];

/// The declared label of the season numbered [n], such as Season One.
String seasonTitle(int n) => gameDeclarations().seasonAt(n)?.label ?? '';

/// The part of the game folder [name] in words: `s2` is Season Two and
/// `ep201_female` is Season Two, Episode 1 with the female Jesse, by their
/// declarations. Any other name stays as it is.
String overlayWords(String name) {
  final d = gameDeclarations();
  if (d.season(name) case final s?) return s.label;
  // An episode's base reads as its episode.
  final of =
      d.overlayOf(name) ??
      switch (d.slice(name)) {
        final s? => (slice: s, option: null),
        null => null,
      };
  if (of case (:final slice, :final option)) {
    final number = d.episodeNumber(slice);
    if (number == null) return name;
    final title = d.season(slice.season)?.label ?? slice.season;
    final other = option == null ? '' : ' with the ${optionWords(option)}';
    return '$title, Episode $number$other';
  }
  return name;
}

/// Every playable overlay of [m]'s catalog in story order that the menus
/// show: the play slices, and the others with Enable Developer Options.
List<CatalogEntry> storyOrder(GameMenuState m) {
  final developer = developerOptionsOn(m.widget.options.renderPrefs);
  return [
    for (final s in m.widget.catalog.keys.toList()..sort())
      for (final e in m.widget.catalog[s]!)
        if (e.shownWith(developer: developer)) e,
  ];
}

/// The heading and title of [e] from its season's texts. S2's panel title
/// holds both with the heading as its first line. S1 has its episode
/// titles.
(String, String) episodeTitles(GameMenuState m, CatalogEntry e) {
  final t = m.seasons[e.season]?.texts ?? const {};
  final label = t['label_episode${e.number}'] ?? 'Episode ${e.number}';
  if (t['episodes_panelTitleEpisode${e.number}'] case final p?) {
    final nl = p.indexOf('\n');
    if (nl > 0) {
      // The heading's colour tag carries over to the title's line.
      final colour = RegExp(r'\^color:[^^]*\^').firstMatch(p)?[0] ?? '';
      return (p.substring(0, nl), '$colour${p.substring(nl + 1)}');
    }
    return (label, p);
  }
  return (label, t['epi_title${e.number}'] ?? '');
}

/// The panel title of [e] in S2's markup, its heading in a smaller face
/// over its title (S2's `episodes_panelTitleEpisode<n>`), made the same way
/// for S1's episodes and for the scenes. [title] stands in for the title,
/// such as for an episode whose season's texts are not read yet.
String episodePanelTitle(GameMenuState m, CatalogEntry e, {String? title}) {
  final t = m.seasons[e.season]?.texts ?? const {};
  if (e.isEpisode && title == null) {
    if (t['episodes_panelTitleEpisode${e.number}'] case final p?) return p;
  }
  final (heading, own) = episodeTitles(m, e);
  final top = e.isEpisode ? stripMarkup(heading) : seasonTitle(e.season);
  final name =
      title ?? (e.isEpisode ? plainTitle(own) : e.sceneWords.toUpperCase());
  final colour = MenuLook.ofSeason(e.season)?.ui.colour;
  final c = colour == null ? '' : '^color:$colour^';
  return '$c^font:MenuBodyMedium.font^^glyphScale:.8^$top\n^^$c$name';
}

/// An episode's [title] in the form of S2's panel titles: in capitals and
/// without the quotes S1's titles have.
String plainTitle(String title) =>
    stripMarkup(title).replaceAll(RegExp('[“”"]'), '').trim().toUpperCase();

UiItemInfo episodeInfo(GameMenuState m, CatalogEntry e) {
  final (heading, title) = episodeTitles(m, e);
  final t = m.seasons[e.season]?.texts ?? const {};
  return UiItemInfo(
    backdrop: episodeBackdrop(e, artJesse(m, e.season)),
    image: switch (MenuLook.ofSeason(e.season)) {
      final l? when !l.displayCards => l.ui.card,
      _ => null,
    },
    heading: e.isEpisode ? heading : '$heading · ${e.sceneWords}',
    title: e.isEpisode ? title : e.sceneWords,
    body: e.isEpisode ? t['episodes_descriptionEpisode${e.number}'] ?? '' : '',
  );
}

/// The full view's art behind [e] for the Player Choice [jesse]: the
/// display art of its episode in a season of display cards, else the
/// episode art made from its season's episode menu, else the look's
/// backdrop. [number] stands in for the episode's number of an entry that
/// the game folder does not hold yet.
String episodeBackdrop(CatalogEntry e, int jesse, {int? number}) =>
    _art(e, jesse, number, madeArt, (l) => l.ui.backdrop);

String _art(
  CatalogEntry e,
  int jesse,
  int? number,
  String? Function(CatalogEntry) made,
  String Function(MenuLook) own,
) {
  final look = MenuLook.ofSeason(e.season);
  if (look != null && look.displayCards) {
    return displayArt(number ?? (e.isEpisode ? e.number : 1), jesse);
  }
  return (number != null || e.isEpisode ? made(e) : null) ??
      (look == null ? '' : own(look));
}

/// S2's episodes whose display art has a picture per Jesse.
const _jesseArt = {1, 3, 4};

/// S2's display art of [episode] with the Player Choice [jesse], the
/// picture of that Jesse where the season has one
/// [SRC UI_CarouselElementEpisode.lua GetDisplayImage, which reads
/// PlayerChoice_Get].
String displayArt(int episode, int jesse) => _jesseArt.contains(episode)
    ? '${keyArt(episode)}_jesse$jesse'
    : keyArt(episode);

/// The Player Choice whose art the menu shows for [season]: the Jesse that
/// More Options picked for a new playthrough, else the Jesse of the
/// playthrough [slot], by default the season's current one, else the
/// season's default Jesse.
int artJesse(GameMenuState m, int season, [String? slot]) =>
    m.jessePicked(season) ??
    m.seasons[season]?.jesse[slot ?? currentSlot(m, season)] ??
    defaultJesse(season);

/// The card picture of [e] for the Player Choice [jesse], as
/// [episodeBackdrop] gives the backdrop, with the look's card last.
String episodeCard(CatalogEntry e, int jesse, {int? number}) =>
    _art(e, jesse, number, madeCard, (l) => l.ui.card);

/// The newest save of either season with an episode to load it in.
(CatalogEntry, MenuSave)? latestSave(GameMenuState m) {
  (CatalogEntry, MenuSave)? best;
  for (final MapEntry(key: season, value: d) in m.seasons.entries) {
    for (final s in d.saves) {
      final e = episodeOf(m.widget.catalog, s.project);
      if (e == null || e.season != season) continue;
      if (best == null || s.date.compareTo(best.$2.date) > 0) best = (e, s);
    }
  }
  return best;
}

/// The save slot of [season]'s newest save, its current playthrough. It is
/// slot 1 for a season without saves.
String currentSlot(GameMenuState m, int season) {
  final saves = m.seasons[season]?.saves ?? const <MenuSave>[];
  MenuSave? newest;
  for (final s in saves) {
    if (newest == null || s.date.compareTo(newest.date) > 0) newest = s;
  }
  return newest?.slot ?? 'saveslot1.bundle';
}

/// The number of a save slot `saveslot<n>.bundle`, 1 when it has none.
int slotNumber(String slot) =>
    int.tryParse(RegExp(r'\d+').firstMatch(slot)?[0] ?? '') ?? 1;

/// Orders the slots by their number. The test run comes last.
int bySlot(String a, String b) => _slotOrder(a) - _slotOrder(b);

int _slotOrder(String slot) => slot == testRunSlot ? 1 << 30 : slotNumber(slot);

/// The number of the season whose playthroughs a new game of [season]'s
/// first episode continues, as the season's `follows` gives it, or null.
int? followedSeason(int season) {
  final d = gameDeclarations();
  final n = d.seasonNumber(d.seasonAt(season)?.follows ?? '');
  return n == 0 ? null : n;
}

/// The season that a later season follows, whose playthroughs the menu
/// offers to a new game of that later season, or null.
int? get importedSeason => [
  for (var n = 1; n <= gameDeclarations().seasons.length; n++)
    ?followedSeason(n),
].firstOrNull;

/// The `choices` of a new game of a following season's first episode that
/// imports the playthrough [slot] of the followed season's store,
/// `import:<n>:<store>`, as S2's save file creator imports a local save.
/// Null without such a playthrough, for Start Now's premade save.
String? importChoices(GameMenuState m, String? slot) {
  final store = m.widget.stores[importedSeason];
  if (store == null || slot == null) return null;
  return 'import:${slotNumber(slot)}:$store';
}

/// The followed season's playthroughs that a new game of the following
/// season can take its choices from, those with a save, by slot.
List<String> importSlots(GameMenuState m) => {
  for (final s in m.seasons[importedSeason]?.saves ?? const <MenuSave>[])
    s.slot,
}.toList()..sort(bySlot);

/// The save slot [slot] of [season] is a playthrough the store holds: it
/// has saves or a Jesse of its own.
bool isPlaythrough(GameMenuState m, int season, String slot) {
  final d = m.seasons[season];
  if (d == null) return false;
  return d.jesse.containsKey(slot) || d.saves.any((s) => s.slot == slot);
}

/// A new game of [e] in [slot] with the earlier episodes' choices. A later
/// episode takes the menu's choice, S2's first Season One's playthrough. A
/// new playthrough takes the menu's Jesse; a playthrough of the store keeps
/// its own.
Map<String, Object?> newGameStart(
  GameMenuState m,
  CatalogEntry e,
  String slot,
) {
  final from = followedSeason(e.season);
  final imports =
      from != null && e.number == 1 && m.widget.catalog.containsKey(from);
  final import = imports ? importChoices(m, m.importSlot) : null;
  return {
    'kind': 'episode',
    'slot': slot,
    if (!isPlaythrough(m, e.season, slot)) 'jesse': m.jesseOf(e.season),
    if (import != null)
      'choices': import
    else if (e.number > 1)
      'choices': m.choices,
  };
}

/// The modes of bootStart's `choices` for a later episode's new game, which
/// reads the earlier episodes' choices from the slot's own event log, the
/// menu's random pick or the shipped generated logs A and B. [choiceLabels]
/// holds their names.
const choiceModes = ['save', 'random', 'A', 'B'];
const choiceLabels = ['Mine', 'Random', 'Set A', 'Set B'];

/// The followed season's playthroughs that a new game of the following
/// season's first episode can import, then null for Start Now's premade
/// save.
List<String?> importOptions(GameMenuState m) => [...importSlots(m), null];

/// The episode select of every card in story order.
MenuPage episodesPage(GameMenuState m, List<UiLegendEntry> legend) {
  const id = 'episodes';
  final cards = <(CatalogEntry, UiCarouselCard)>[...pendingCards(m)];
  for (final e in storyOrder(m)) {
    final t = m.seasons[e.season]?.texts ?? const {};
    final label = e.isEpisode
        ? stripMarkup(episodeTitles(m, e).$1)
        : e.sceneWords;
    cards.add((
      e,
      UiCarouselCard(
        id: e.name,
        label: label,
        image: episodeCard(e, artJesse(m, e.season)),
        tag: seasonTitle(e.season).toUpperCase(),
        backdrop: episodeBackdrop(e, artJesse(m, e.season)),
        title: episodePanelTitle(m, e),
        status: seasonTitle(e.season).toUpperCase(),
        body: e.isEpisode
            ? t['episodes_descriptionEpisode${e.number}'] ?? ''
            : '',
        action: e.problem == null ? _mainAction(m, e, label) : null,
        note: switch (e.problem) {
          final p? => problemNote(p, e.name, label),
          null => '',
        },
        legend: [
          if (e.isEpisode)
            UiLegendEntry(
              stripMarkup(m.text('legend_moreOptions', 'More Options')).trim(),
              icon: 'ui_legend_moreIcon',
              onPressed: () {
                m.focusOf[id] = e.name;
                m.focusOf.remove('episode:${e.name}');
                m.open('episode:${e.name}');
              },
            ),
        ],
      ),
    ));
  }
  // The episodes in work go in their places among the season's episodes.
  int order((CatalogEntry, UiCarouselCard) c) =>
      c.$1.season * 1000 + (c.$1.isEpisode ? c.$1.number : 500);
  final at = {for (final (i, c) in cards.indexed) c.$2.id: i};
  cards.sort(
    (a, b) => order(a) != order(b)
        ? order(a) - order(b)
        : at[a.$2.id]! - at[b.$2.id]!,
  );
  return (
    page: UiMenuPage(id: id, legend: legend, onBack: m.back),
    side: false,
    backdrop: null,
    body: null,
    carousel: UiCarouselPage(
      id: id,
      path: [
        m.text('label_mainmenu', 'Main Menu'),
        m.text('label_episodes', 'Episodes'),
      ],
      cards: [for (final (_, c) in cards) c],
      // An episode in work takes no start, nor the first selection.
      focus:
          m.focusOf[id] ??
          _defaultCard(m) ??
          cards.where((c) => !c.$2.unavailable).firstOrNull?.$2.id,
      legend: legend,
      onBack: m.back,
      onSelected: (c) => m.selectCard(id, c),
    ),
    settings: null,
  );
}

/// Returns the lines in place of the action of a card whose overlay this
/// player does not play. The first says what is wrong with the episode
/// [name] or with its season, the second gives the way to fix it. [label]
/// is the episode's name in words.
String problemNote(OverlayProblem p, String name, String label) {
  final what = p.overlay == name ? label : overlayWords(p.overlay);
  return switch (p.fit) {
    OverlayFit.older =>
      '$what was converted by an older version of Lectern.\n'
          'Open Settings, Game and choose Update Game Folder.',
    OverlayFit.migrating =>
      'The update of $what did not finish.\n'
          'Open Settings, Game and choose Update Game Folder.',
    OverlayFit.foreign =>
      '$what was converted on another computer.\n'
          'Open Settings, Game and choose Update Game Folder.',
    // An import holds an episode's overlays busy, a balance a season's.
    OverlayFit.busy when gameDeclarations().season(p.overlay) == null =>
      'Lectern is importing $what.\n'
          'You can play it when that is done. Settings, Game shows how far '
          'it is.',
    OverlayFit.busy =>
      'Lectern is balancing the files of $what.\n'
          'You can play it again when that is done. The setup shows how far '
          'it is.',
    OverlayFit.newer || OverlayFit.readable =>
      '$what was converted by a newer version of Lectern.\n'
          'Update Lectern to play it.',
  };
}

/// The card of the newest save's episode, which the episode select opens
/// on. Null opens it on the first.
String? _defaultCard(GameMenuState m) => latestSave(m)?.$1.name;

/// Returns the start of the scene slice [e]. A slice whose declaration
/// gives a start script boots into it from its start's values. Any other
/// scene starts as its own button of the shipped debug menu does,
/// `adv_orderHallTreasureRoom201` as `OrderHallTreasureRoom201.lua`.
Map<String, Object?> sceneStart(CatalogEntry e) {
  if (e.declared?.slice.startScript != null) return {'kind': 'treehouse'};
  final stem = e.scene
      .replaceAll('.scene', '')
      .replaceFirst(RegExp(r'^adv_'), '');
  return {
    'kind': 'debug',
    'script': '${stem[0].toUpperCase()}${stem.substring(1)}.lua',
  };
}

/// The card's button. It continues the season's current playthrough when
/// that has a save of the episode, else starts the episode there. A
/// scene's button is Play.
UiMenuButton _mainAction(GameMenuState m, CatalogEntry e, String label) {
  if (!e.isEpisode) {
    return UiMenuButton('action', 'Play', () => m.start(e, sceneStart(e)));
  }
  final slot = currentSlot(m, e.season);
  MenuSave? last;
  for (final s in m.seasons[e.season]?.saves ?? const <MenuSave>[]) {
    if (s.slot != slot ||
        s.project.toLowerCase() != e.episodeSet.toLowerCase()) {
      continue;
    }
    if (last == null || s.date.compareTo(last.date) > 0) last = s;
  }
  // The texts of S2's actions [SRC ui_menu_english.landb]. Their dialog
  // nodes read in the menu's session give the Crowd Play variants.
  String text(String s) => s.replaceAll('{EPISODE NUMBER}', label);
  // A playthrough whose Jesse the episode lacks takes no start here.
  // Nor one whose Jesse's overlay this player does not play.
  final jesse = m.seasons[e.season]?.jesse[slot];
  final locked =
      jesse != null &&
      (!e.holds(jesseVoice(e.season, jesse)) ||
          e.withJesse(jesseVoice(e.season, jesse)).problem != null);
  if (last case final save?) {
    return UiMenuButton(
      'action',
      text('Continue {EPISODE NUMBER}'),
      () => m.start(e, {'kind': 'continue', 'save': save.bundle, 'slot': slot}),
      locked: locked,
    );
  }
  // A first playthrough asks for its Jesse first, as both games ask a new
  // player: More Options with its Jesse row in focus.
  if (!isPlaythrough(m, e.season, slot)) {
    return UiMenuButton('action', text('Start {EPISODE NUMBER}'), () {
      m.focusOf['episodes'] = e.name;
      m.focusOf['episode:${e.name}'] = 'jesse';
      m.open('episode:${e.name}');
    });
  }
  return UiMenuButton(
    'action',
    text('Start {EPISODE NUMBER}'),
    () => m.start(e, newGameStart(m, e, slot)),
    locked: locked,
  );
}

/// An episode's More Options. It offers Continue for each playthrough with
/// a save of the episode, New Game in each playthrough and in a new one,
/// the earlier episodes' choices for a later episode and Season One's
/// playthrough to import for S2's first episode.
MenuPage episodePage(GameMenuState m, String name, List<UiLegendEntry> legend) {
  final e = storyOrder(m).where((x) => x.name == name).firstOrNull;
  if (e == null) return episodesPage(m, legend);
  final id = 'episode:$name';
  final all = m.seasons[e.season]?.saves ?? const <MenuSave>[];
  final saves = [
    for (final s in all)
      if (s.project.toLowerCase() == e.episodeSet.toLowerCase()) s,
  ]..sort((a, b) => a.date.compareTo(b.date));
  // The season's playthroughs, one save slot each, then the next free slot
  // for a new one. A slot with a Jesse and no saves, such as one whose
  // saves were all deleted, is a playthrough too: a new game there keeps its
  // Jesse, so the new playthrough takes the slot after it.
  final slots = {
    for (final s in all) s.slot,
    ...?m.seasons[e.season]?.jesse.keys,
  }.toList()..sort(bySlot);
  final top = slots.fold(0, (n, s) => math.max(n, slotNumber(s)));
  final fresh = 'saveslot${top + 1}.bundle';
  final label = stripMarkup(episodeTitles(m, e).$1);
  final base = episodeInfo(m, e);
  // An episode this player does not play shows why in its panel, and its
  // starts are locked.
  final problem = e.problem;
  final info = problem == null
      ? base
      : UiItemInfo(
          backdrop: base.backdrop,
          image: base.image,
          heading: base.heading,
          title: base.title,
          body: problemNote(problem, e.name, label),
        );
  final locked = problem != null;
  final followed = followedSeason(e.season);
  final imports = followed != null && e.number == 1 ? importSlots(m) : null;
  return (
    page: UiMenuPage(
      id: id,
      header: label,
      items: [
        // The newest save of each playthrough in this episode.
        for (final slot in slots)
          if (saves.lastWhere((s) => s.slot == slot, orElse: () => _none)
              case final last when !identical(last, _none))
            UiMenuButton(
              'continue:$slot',
              '${m.text('label_continue', 'Continue')} · ${playthroughName(slot)}',
              () => m.start(e, {
                'kind': 'continue',
                'save': last.bundle,
                'slot': slot,
              }),
              locked: locked,
              info: info,
            ),
        // A playthrough of the list has saves, which the new game's
        // saves follow.
        for (final slot in slots)
          UiMenuButton(
            'new:$slot',
            'New Game · ${playthroughName(slot)}',
            () => confirmNewGame(
              m,
              label,
              slot,
              () => m.start(e, newGameStart(m, e, slot)),
            ),
            locked: locked,
            info: info,
          ),
        UiMenuButton(
          'new',
          slots.isEmpty ? 'New Game' : 'New Game · New Playthrough',
          () => m.start(e, newGameStart(m, e, fresh)),
          locked: locked,
          info: info,
        ),
        // The Jesse of the new playthrough, as each season's character
        // select asks for it once a playthrough.
        UiMenuButton(
          'jesse',
          'Jesse: ${jesseLabel(e.season, m.jesseOf(e.season))}',
          () {},
          info: info,
        ),
        if (e.number > 1)
          UiMenuButton(
            'choices',
            'Earlier Choices: ${choiceLabels[choiceModes.indexOf(m.choices)]}',
            () => m.setChoices(
              choiceModes[(choiceModes.indexOf(m.choices) + 1) %
                  choiceModes.length],
            ),
            info: info,
          ),
        if (imports != null)
          UiMenuButton(
            'import',
            '${seasonTitle(followed ?? 0)} Choices: ${switch (m.importSlot) {
              final s? => playthroughName(s),
              null => 'Start Now',
            }}',
            () {
              final options = importOptions(m);
              final at = options.indexOf(m.importSlot);
              m.setImportSlot(options[(at + 1) % options.length]);
            },
            info: info,
          ),
      ],
      legend: legend,
      onBack: m.back,
    ),
    side: true,
    backdrop: info.backdrop,
    body: null,
    carousel: null,
    settings: null,
  );
}

/// A save of no slot, for the lookups that find none.
const _none = MenuSave(
  bundle: '',
  episode: 0,
  date: '',
  project: '',
  serial: 0,
);
