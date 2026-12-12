// The menu's pages on the settings' tab screen beside Settings and Save
// Files: Your Choices, Credits and Licences, and an episode's More Options.
// Every page of the menu but the main page's list has the one breadcrumb,
// tab bar, list and panel.
import 'package:mcsm_game/mcsm_game.dart' show aboutText, playerBuildVersion;
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_scene/prismarine_scene.dart'
    show prismarineEngineRelease;

import '../developer_options.dart';
import 'choice_record.dart';
import 'debug_scenes.dart';
import 'episode_pages.dart';
import 'game_menu.dart';
import 'jesse_choice.dart';
import 'menu_look.dart';
import 'research.dart';
import 'save_delete.dart';

UiSettingsPage _page(
  GameMenuState m,
  String name,
  List<UiSettingsTab> tabs, {
  List<String> parents = const [],
  String? focus,
}) {
  final tab = m.tabOf[name] ?? 0;
  return UiSettingsPage(
    path: [m.text('label_mainmenu', 'Main Menu'), ...parents, name],
    tabs: tabs,
    focus: focus,
    tab: tabs.isEmpty ? 0 : tab.clamp(0, tabs.length - 1),
    onTab: (i) => m.setTabOf(name, i),
    onBack: m.back,
  );
}

/// Your Choices: a tab per season with the menu's own record of each
/// playthrough's consequential choices, by episode: the option taken and
/// the game's notification of it. With the season's choice data in the
/// store, the game's own Stats rows follow [SRC Menu_Stats.lua,
/// ChoiceStats.lua].
UiSettingsPage choicesPage(GameMenuState m) {
  final tabs = <UiSettingsTab>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final d = m.seasons[season]!;
    final marks = m.marks[season];
    final rows = <UiSetting>[
      if (marks == null)
        UiSettingHeading('reading$season', 'Loading your choices…')
      else if (marks.isEmpty && d.choices.isEmpty)
        UiSettingHeading(
          'none$season',
          'No choices in ${seasonTitle(season)} yet',
        ),
      ..._markRows(m, season, marks ?? const []),
    ];
    var slot = '';
    for (final (i, c) in d.choices.indexed) {
      if (c.slot != slot) {
        slot = c.slot;
        rows.add(
          UiSettingHeading('$season:$slot', 'Playthrough ${slotNumber(slot)}'),
        );
      }
      rows.add(
        UiSettingInfo(
          '$season:$i',
          stripMarkup(c.choice),
          value: '${c.percent.round()} %',
          description:
              '${m.text('label_episode${c.episode}', 'Episode ${c.episode}')}'
              '\nYou chose: ${stripMarkup(c.option)}'
              '\n${c.percent.round()} % of players chose the same.',
          example: c.image.isEmpty
              ? null
              : (_) => UiImage(c.image, cover: true),
        ),
      );
    }
    tabs.add(UiSettingsTab('choices$season', seasonTitle(season), rows));
  }
  return _page(m, m.text('label_stats', 'Your Choices'), tabs);
}

const _sharesNote =
    'The original game also showed how many players made the same choice. '
    'Those numbers came from Telltale\'s servers and are not available '
    'here.';

/// The rows of [marks]: a heading per playthrough when the season has
/// more than one, a heading per episode and a row per choice.
List<UiSetting> _markRows(GameMenuState m, int season, List<MenuMark> marks) {
  final rows = <UiSetting>[];
  final slots = {for (final k in marks) k.slot};
  var slot = '';
  var episode = 0;
  for (final (i, k) in marks.indexed) {
    if (k.slot != slot) {
      slot = k.slot;
      episode = 0;
      if (slots.length > 1) {
        rows.add(
          UiSettingHeading('m$season:$slot', 'Playthrough ${slotNumber(slot)}'),
        );
      }
    }
    final e = m.widget.catalog[season]
        ?.where((x) => x.isEpisode && x.number == k.episode)
        .firstOrNull;
    final (label, title) = e == null
        ? ('Episode ${k.episode}', '')
        : episodeTitles(m, e);
    final name = [
      stripMarkup(label),
      if (stripMarkup(title).isNotEmpty) stripMarkup(title),
    ].join(': ');
    if (k.episode != episode) {
      episode = k.episode;
      rows.add(UiSettingHeading('m$season:$slot:$episode', name));
    }
    rows.add(
      UiSettingInfo(
        'm$season:$i',
        k.option.isEmpty ? 'Silence' : stripMarkup(k.option),
        value: stripMarkup(k.note),
        description: [
          name,
          k.option.isEmpty
              ? 'You said nothing.'
              : 'You chose: ${stripMarkup(k.option)}',
          stripMarkup(k.note),
          '',
          _sharesNote,
        ].join('\n'),
        // A season without display art has no art of its own per episode.
        example:
            e == null || !(MenuLook.ofSeason(season)?.displayCards ?? false)
            ? null
            : (_) => UiImage(
                episodeBackdrop(e, artJesse(m, e.season)),
                cover: true,
              ),
      ),
    );
  }
  return rows;
}

/// Credits and Licences: the About page ([aboutRows]), a tab per season with the
/// roll of its episodes' credits, the last episode's first, a tab of the
/// outside research and tools behind the port ([researchRows]) and a tab of
/// the licences of the code the player is built from, a row per package.
UiSettingsPage creditsPage(GameMenuState m) {
  final about = aboutText(m.text('about_text', ''));
  final tabs = <UiSettingsTab>[
    if (about.isNotEmpty)
      UiSettingsTab(
        'about',
        m.text('header_about', 'About'),
        aboutRows(m, about),
      ),
    for (final season in m.seasons.keys.toList()..sort())
      if (m.credits(season) case final c when c.isNotEmpty)
        UiSettingsTab(
          'credits$season',
          seasonTitle(season),
          const [],
          body: (_) => UiCreditsRoll(c, initial: c.length - 1),
        ),
    UiSettingsTab('research', 'Research', researchRows()),
    UiSettingsTab('licences', 'Licences', [
      for (final (i, l) in m.licences.indexed)
        UiSettingInfo('l$i', l.package, description: l.text),
    ]),
  ];
  return _page(m, m.text('label_credits', 'Credits'), tabs);
}

/// The Research tab's rows: a heading and a row per project for the
/// research on the formats, then for the tools.
List<UiSetting> researchRows() {
  UiSetting row(String id, MenuResearch r) => UiSettingInfo(
    id,
    r.name,
    value: r.author,
    description:
        '${r.helped}\n\nBy ${r.author.replaceFirst(RegExp('^The '), 'the ')}.'
        '\n\n${r.url}',
  );
  return [
    const UiSettingHeading('researchFormats', 'Research on the Formats'),
    for (final (i, r) in researchSources.indexed) row('research$i', r),
    const UiSettingHeading('researchTools', 'Tools Used to Study the Games'),
    for (final (i, r) in researchTools.indexed) row('tool$i', r),
  ];
}

/// An episode's More Options on the tab screen, its items as rows: a button
/// for each start, a choice of the earlier choices and of Season One's
/// playthrough to import, and a heading for each group. The rows of a
/// playthrough, `continue:<slot>` and `new:<slot>`, delete it as their
/// second action.
UiSettingsPage moreOptionsPage(GameMenuState m, UiMenuPage p, int season) {
  final store = m.widget.stores[season];
  final entry = storyOrder(
    m,
  ).where((e) => 'episode:${e.name}' == p.id).firstOrNull;
  // A Jesse whose files the game folder lacks for this episode, by the
  // label of the option that makes that Jesse.
  String? missing(int choice) {
    final voice = jesseVoice(season, choice);
    if (entry == null || entry.holds(voice)) return null;
    final who = gameDeclarations().options
        .where((o) => o.option == voice)
        .firstOrNull
        ?.label;
    return '${who ?? voice} is not converted for this episode.';
  }

  final imports = importOptions(m);
  // The season that this one follows, whose playthroughs a new game
  // continues, and this season's own label.
  final here = gameDeclarations().seasonAt(season);
  final follows = gameDeclarations().season(here?.follows ?? '')?.label ?? '';
  final rows = <UiSetting>[
    for (final i in p.items)
      switch (i) {
        UiMenuButton(id: 'choices') => UiSettingChoice(
          i.id,
          'Earlier Choices',
          values: choiceLabels,
          index: choiceModes
              .indexOf(m.choices)
              .clamp(0, choiceModes.length - 1),
          onChanged: (x) => m.setChoices(choiceModes[x]),
          description:
              'The choices of the earlier episodes for a new game of this '
              'episode. Mine uses the choices of your playthrough. Random '
              'picks them at random. Set A and Set B are two ready-made sets '
              'that come with the game.',
        ),
        UiMenuButton(id: 'jesse') => UiSettingChoice(
          i.id,
          'Jesse',
          values: [for (final c in jesseChoices(season)) jesseLabel(season, c)],
          index: jesseChoices(season).indexOf(m.jesseOf(season)),
          onChanged: (x) => m.setJesse(season, jesseChoices(season)[x]),
          valueExample: (_, x) => jesseExample(season, jesseChoices(season)[x]),
          valueDisabled: (x) => missing(jesseChoices(season)[x]),
          description:
              'The Jesse that you play in a new playthrough. The whole '
              'playthrough keeps this Jesse. A playthrough that you have '
              'already started keeps its own Jesse.',
        ),
        UiMenuButton(id: 'import') => UiSettingChoice(
          i.id,
          '$follows Choices',
          values: [
            for (final o in imports)
              o == null ? 'Start Now' : playthroughName(o),
          ],
          index: imports.indexOf(m.importSlot).clamp(0, imports.length - 1),
          onChanged: (x) => m.setImportSlot(imports[x]),
          description:
              'A new game of ${here?.label ?? ''} continues the story of this '
              '$follows playthrough with its choices. Start Now uses a '
              'ready-made set of choices instead.',
        ),
        UiMenuButton() => UiSettingButton(
          i.id,
          i.label,
          action: 'Start',
          onPressed: i.onPressed ?? () {},
          // The info of a locked start holds the episode's problem.
          disabled: i.locked
              ? i.info?.body ?? 'This episode cannot be played right now.'
              : switch (_rowJesse(m, season, i.id)) {
                  final j? => missing(j),
                  null => null,
                },
          description: [
            if (!i.locked) i.info?.body ?? '',
            if (_rowJesse(m, season, i.id) case final j?)
              'Jesse: ${jesseLabel(season, j)}',
          ].where((t) => t.isNotEmpty).join('\n\n'),
          example: switch (_rowJesse(m, season, i.id)) {
            final j? => (_) => jesseExample(season, j),
            null => null,
          },
          actions: [
            if (RegExp(r'^(?:continue|new):(.+)$').firstMatch(i.id)
                case final slot? when store != null)
              UiRowAction(
                'Delete ${playthroughName(slot[1]!)}',
                () => confirmDeletePlaythrough(m, season, slot[1]!),
                deletes: true,
              ),
          ],
        ),
        UiMenuText() => UiSettingHeading(i.id, stripMarkup(i.text)),
        _ => UiSettingHeading(i.id, ''),
      },
  ];
  return _page(
    m,
    p.header,
    [
      UiSettingsTab('more', m.text('legend_moreOptions', 'More Options'), rows),
      if (entry != null && developerOptionsOn(m.widget.options.renderPrefs))
        debugScenesTab(m, entry),
    ],
    parents: [m.text('label_episodes', 'Episodes')],
    focus: m.focusOf[p.id],
  );
}

/// What the About page's rows of `about_text` are, by line.
// game-name: a note on a line of S2's own about_text
const _aboutNotes = {1: 'The Telltale Tool version that Season Two reports.'};

/// The player's description, the same in each place that shows one.
const lecternDescription =
    'Lectern plays both seasons of Minecraft: Story Mode from your own copies '
    'of the games, with a new engine for macOS, Windows and Linux. It comes '
    'without any game files. Its setup converts the files of your installed '
    'games on your computer. Lectern is a fan project. It is not made or '
    'approved by Mojang Studios, Microsoft or the makers of the original '
    'game.';

/// The About page: Lectern with its version in place of the first line of
/// S2's `about_text`, the game's build version, then the other lines a row a
/// line (a label and its value where the line has one), the copyrights in
/// one row, then prismarine's engine release and the game folder's
/// overlays: the seasons, the episodes with the commit each is current at,
/// and the mods the folder points to, a packed one with its count of loose
/// files.
List<UiSetting> aboutRows(GameMenuState m, String about) {
  final lines = [
    for (final l in about.split('\n'))
      if (l.trim().isNotEmpty && !l.startsWith('©')) l,
  ];
  // The copyrights are longer than a row: one row, the whole text in the
  // panel, each holder on a line.
  final copyright = [
    for (final l in about.split('\n'))
      if (l.startsWith('©')) ...l.split(RegExp(r'(?<=\.) (?=©)')),
  ];
  int rank(({String name, bool mod, String? at, String note, int? loose}) o) =>
      o.mod ? 2 : (o.at == null ? 0 : 1);
  final overlays = [...m.overlays]
    ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : 0);
  return [
    const UiSettingInfo(
      'aboutLectern',
      'Lectern',
      value: playerBuildVersion,
      description: lecternDescription,
    ),
    for (final (i, line) in lines.indexed.skip(1))
      switch (line.indexOf(': ')) {
        final at when at > 0 => UiSettingInfo(
          'about$i',
          line.substring(0, at),
          value: line.substring(at + 2),
          description: _aboutNotes[i] ?? '',
        ),
        _ => UiSettingInfo('about$i', line),
      },
    if (copyright.isNotEmpty)
      UiSettingInfo(
        'aboutCopyright',
        'Copyright',
        description: copyright.join('\n'),
      ),
    const UiSettingHeading('aboutEngine', 'prismarine'),
    UiSettingInfo(
      'aboutRelease',
      'Engine Release',
      value: prismarineEngineRelease.substring(
        prismarineEngineRelease.lastIndexOf('-') + 1,
      ),
      description:
          'Lectern runs on this version of the Flutter engine: '
          '$prismarineEngineRelease.',
    ),
    if (overlays.isNotEmpty)
      const UiSettingHeading('aboutOverlays', 'Game Folder'),
    for (final o in overlays)
      UiSettingInfo(
        'overlay:${o.name}',
        o.name,
        value: o.mod ? 'Mod' : (o.at ?? 'Season'),
        description: [
          _partText(m, o.name, o.mod, o.note),
          if (o.at case final at?) 'Last updated at version $at.',
          if (o.loose case final n?)
            n == 0
                ? 'Stored in one compressed file.'
                : 'Stored in one compressed file with $n more '
                      '${n == 1 ? 'file' : 'files'} beside it.',
        ].where((t) => t.isNotEmpty).join(' '),
      ),
  ];
}

/// The About page's text on the part [name] of the game folder: a mod's
/// [note] from its `metadata.yml`, else what the part holds.
String _partText(GameMenuState m, String name, bool mod, String note) {
  if (mod) {
    return note.isEmpty ? '' : '${note[0].toUpperCase()}${note.substring(1)}';
  }
  if (gameDeclarations().season(name) case final s?) {
    return 'The files that all episodes of ${s.label} share.';
  }
  final words = overlayWords(name);
  if (words != name) return 'The files of $words.';
  for (final e in storyOrder(m)) {
    if (e.name == name) {
      return 'The files of ${e.sceneWords} in ${seasonTitle(e.season)}.';
    }
  }
  return '';
}

/// The Jesse that the More Options row [id] plays: its playthrough's own
/// for `continue:<slot>` and `new:<slot>`, the menu's pick for a new
/// playthrough's `new`.
int? _rowJesse(GameMenuState m, int season, String id) {
  if (id == 'new') return m.jesseOf(season);
  final slot = RegExp(r'^(?:continue|new):(.+)$').firstMatch(id)?[1];
  return slot == null ? null : m.seasons[season]?.jesse[slot];
}
