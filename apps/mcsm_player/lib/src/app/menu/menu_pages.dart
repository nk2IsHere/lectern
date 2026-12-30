// The game menu's pages, the main page, the saves, the choices recap and
// the settings, with the episode select of episode_pages.dart. Labels are
// the seasons' own texts where they have one [SRC Menu_Main.lua,
// Menu_Options.lua, Menu_Episodes.lua of S2, Menu_EpisodeSelect.lua of S1].
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mcsm_game/mcsm_game.dart' show UserStore;
import 'package:mcsm_paths/mcsm_paths.dart' show TracedExe;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../mods/mods_rows.dart' show modName, modOfPage, modPage, playedWith;
import '../mods/program_warning.dart';
import '../session/save_preview.dart' show previewFresh;
import '../setup/game_tab.dart' show setupMenuPage;
import '../setup/setup_declared.dart' show seasonEngine;
import '../setup/setup_screen.dart' show setupPageOf;
import '../update/update_rows.dart' show newVersionLine;
import '../update/updater.dart' show updateCheckOn;
import 'controls_diagram.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'game_menu.dart';
import 'menu_service.dart' show MenuSave;
import 'save_delete.dart';
import 'settings_tabs.dart';
import 'tab_pages.dart';

/// The dialog nodes the menu reads of [season]'s ui_menu.dlog.
List<String> menuTextNodes(int season) => [
  for (final n in const [
    'label_continue',
    'header_about',
    'about_text',
    'label_episodes',
    'label_settings',
    'label_saveFiles',
    'label_stats',
    'label_controlsDiagram',
    'header_saveFiles',
    'header_settings',
    'label_audiodisplay',
    'header_audiodisplay',
    'label_controls',
    'label_graphics',
    'header_graphics',
    'label_volume_master',
    'label_volume_music',
    'label_subtitles',
    'label_subtitleSize',
    'label_small',
    'label_medium',
    'label_large',
    'label_on',
    'label_off',
    'label_inverty',
    'label_displayStyle',
    'label_standard',
    'label_minimal',
    'label_exit',
    'label_quit',
    'legend_previousMenu',
    'popup_quit_header',
    'popup_quit_message',
    'label_episode',
    'epi_continue',
    'epi_start',
    'epi_restart',
    'legend_moreOptions',
    ...settingsTextNodes,
    ...deleteTextNodes,
  ])
    n,
  for (var i = 1; i <= 8; i++) ...[
    'label_episode$i',
    'episodes_panelTitleEpisode$i',
    'episodes_descriptionEpisode$i',
    if (seasonEngine(season) == TracedExe.gameApp) 'epi_title$i',
  ],
];

/// A page and how it shows, as a [side] menu over a backdrop, a list menu
/// over the dimmed key art with [body] over its room when it has one, the
/// episode select's [carousel] or the [settings] screen.
typedef MenuPage = ({
  UiMenuPage page,
  bool side,
  String? backdrop,
  Widget? body,
  UiCarouselPage? carousel,
  UiSettingsPage? settings,
});

/// S2's key art of [episode] (1 to 5), the picture its episode select shows.
String keyArt(int episode) => 'ui_carouselDisplay_imageEpisode$episode';

/// The page [id] of [m], one of `main`, `episodes`, `episode:<overlay>`,
/// `saves`, `choices`, `settings`, `settings:diagram` and
/// `settings:mod:<mod>`.
MenuPage buildMenuPage(GameMenuState m, String id) {
  final legend = [
    UiLegendEntry(
      m.text('legend_previousMenu', 'Previous Menu'),
      icon: 'ui_legend_backIcon',
      onPressed: m.back,
    ),
  ];
  final parts = id.split(':');
  return switch (parts) {
    ['main'] => _main(m),
    ['episodes'] => episodesPage(m, legend),
    ['episode', final name] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      // The episode's own art, as the episode select shows it.
      backdrop: switch (storyOrder(
        m,
      ).where((e) => e.name == name).firstOrNull) {
        final e? => episodeBackdrop(e, artJesse(m, e.season)),
        null => null,
      },
      body: null,
      carousel: null,
      settings: moreOptionsPage(
        m,
        episodePage(m, name, legend).page,
        storyOrder(m).where((e) => e.name == name).firstOrNull?.season ?? 0,
      ),
    ),
    ['saves'] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: savesPage(m),
    ),
    ['choices'] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: choicesPage(m),
    ),
    ['credits'] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: creditsPage(m),
    ),
    ['settings'] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: settingsPage(m),
    ),
    ['settings', 'program'] => _programQuestion(m, id),
    ['settings', 'mod', ...] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: switch (modOfPage(id)) {
        null => settingsPage(m),
        final mod => modPage(
          m.mods,
          mod,
          changes: m.settingsChanges,
          path: [
            m.text('label_mainmenu', 'Main Menu'),
            m.text('label_settings', 'Settings'),
          ],
          onBack: m.back,
        ),
      },
    ),
    [setupMenuPage] => (
      page: UiMenuPage(id: id, onBack: m.back),
      side: false,
      backdrop: null,
      body: null,
      carousel: null,
      settings: setupPageOf(
        m.setup,
        onBack: m.back,
        path: [
          m.text('label_mainmenu', 'Main Menu'),
          m.text('label_settings', 'Settings'),
          'Game Setup',
        ],
        volumes: menuVolumeRows(m),
      ),
    ),
    ['settings', 'diagram'] => _list(
      UiMenuPage(
        id: id,
        header: m.text('label_controls', 'Controls'),
        path: [
          m.text('label_mainmenu', 'Main Menu'),
          m.text('label_settings', 'Settings'),
          m.text('label_controls', 'Controls'),
        ],
        items: const [],
        legend: legend,
        onBack: m.back,
      ),
      body: controlsDiagram(m),
    ),
    ['modscreen', ...] => _list(
      UiMenuPage(id: id, items: const [], onBack: m.back),
    ),
    [modPagesPage] => _list(
      UiMenuPage(
        id: id,
        path: [m.text('label_mainmenu', 'Main Menu'), 'Mod Pages'],
        items: modPageRows(m, id),
        focus: m.focusOf[id],
        legend: legend,
        onBack: m.back,
      ),
    ),
    _ => _main(m),
  };
}

/// The warning before a mod with a program. Cancel comes first and has the
/// focus.
MenuPage _programQuestion(GameMenuState m, String id) {
  final q = m.mods.question;
  if (q == null) return _main(m);
  return _list(
    UiMenuPage(
      id: id,
      path: [
        m.text('label_mainmenu', 'Main Menu'),
        m.text('label_settings', 'Settings'),
        'Mods',
        modName(q.mod),
      ],
      top: ProgramWarning.buttonsTop,
      items: [
        UiMenuButton('cancel', 'Cancel', m.back),
        UiMenuButton('trust', q.yes, () => m.mods.answer(yes: true)),
      ],
      onBack: m.back,
    ),
    body: ProgramWarning(q.mod, about: q.about),
  );
}

MenuPage _list(UiMenuPage p, {Widget? body}) => (
  page: p,
  side: false,
  backdrop: null,
  body: body,
  carousel: null,
  settings: null,
);

MenuPage _main(GameMenuState m) {
  final latest = latestSave(m);
  return (
    page: UiMenuPage(
      id: 'main',
      focus: m.focusOf['main'],
      items: [
        if (latest != null)
          UiMenuButton(
            'continue',
            m.text('label_continue', 'Continue'),
            () => m.start(latest.$1, {
              'kind': 'continue',
              'save': latest.$2.bundle,
              'slot': latest.$2.slot,
            }),
          ),
        // Both seasons' episodes in one episode select [SRC Menu_Main.lua
        // of S2, label_episodes].
        UiMenuButton(
          'episodes',
          m.text('label_episodes', 'Episodes'),
          () => _go(m, 'main', 'episodes', 'episodes'),
        ),
        UiMenuButton(
          'saves',
          m.text('label_saveFiles', 'Save Files'),
          () => _go(m, 'main', 'saves', 'saves'),
        ),
        UiMenuButton(
          'choices',
          m.text('label_stats', 'Choices'),
          () => _go(m, 'main', 'choices', 'choices'),
        ),
        ...modMenuRows(m),
        UiMenuButton(
          'settings',
          m.text('label_settings', 'Settings'),
          () => _go(m, 'main', 'settings', 'settings'),
        ),
        UiMenuButton(
          'credits',
          m.text('label_credits', 'Credits'),
          () => _go(m, 'main', 'credits', 'credits'),
        ),
        UiMenuButton('exit', m.text('label_quit', 'Exit Game'), m.quit),
        if (newVersionLine(
              m.updater,
              checkOn: updateCheckOn(m.widget.options.renderPrefs),
            )
            case final line?)
          UiMenuText('newVersion', line, style: UiStyles.rowLabel),
      ],
      onBack: m.quit,
    ),
    side: true,
    backdrop: m.stillArt,
    body: null,
    carousel: null,
    settings: null,
  );
}

/// Opens [page] from [from], keeping [button] focused there for the way
/// back.
void _go(GameMenuState m, String from, String button, String page) {
  m.focusOf[from] = button;
  m.open(page);
}

/// The Save Files page in the settings' layout. A tab per season holds a
/// heading per playthrough with its saves under it, newest first. The panel
/// shows the save's episode art and its details. A press loads the save.
UiSettingsPage savesPage(GameMenuState m) {
  final tabs = <UiSettingsTab>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final saves = [...m.seasons[season]!.saves]
      ..sort((a, b) => b.date.compareTo(a.date));
    // The playthroughs in the order of their newest saves.
    final slots = {for (final s in saves) s.slot};
    tabs.add(
      UiSettingsTab('saves$season', seasonTitle(season), [
        if (saves.isEmpty)
          UiSettingHeading('none$season', 'No saves in ${seasonTitle(season)}'),
        for (final slot in slots) ...[
          UiSettingHeading('$season:$slot', playthroughName(slot)),
          for (final s in saves)
            if (s.slot == slot) _saveRow(m, season, s),
        ],
      ]),
    );
  }
  return UiSettingsPage(
    path: [
      m.text('label_mainmenu', 'Main Menu'),
      m.text('label_saveFiles', 'Save Files'),
    ],
    tabs: tabs,
    tab: m.savesTab.clamp(0, tabs.isEmpty ? 0 : tabs.length - 1),
    onTab: m.setSavesTab,
    onBack: m.back,
  );
}

/// A save's date without its seconds, which some saves' dates lack.
String _date(MenuSave s) =>
    s.date.replaceFirstMapped(RegExp(r'(\d\d:\d\d):\d\d$'), (m) => m[1]!);

UiSetting _saveRow(GameMenuState m, int season, MenuSave s) {
  final store = m.widget.stores[season];
  final e = episodeOf(m.widget.catalog, s.project);
  final episode = stripMarkup(
    m.text('label_episode${s.episode}', 'Episode ${s.episode}'),
  );
  final title = e == null ? '' : plainTitle(episodeTitles(m, e).$2);
  return UiSettingButton(
    s.bundle,
    episode,
    action: _date(s),
    plain: true,
    onPressed: () {
      if (e != null) {
        m.start(e, {'kind': 'continue', 'save': s.bundle, 'slot': s.slot});
      }
    },
    disabled: e == null
        ? 'This save cannot be loaded. Its episode is not in the converted '
              'game.'
        : null,
    // A season without a store on disk has nothing to delete.
    actions: store == null
        ? const []
        : saveActions(m, season, s, '$episode (${_date(s)})'),
    description: [
      if (title.isNotEmpty) title,
      if (s.mods.isNotEmpty) playedWith(s.mods),
    ].join('\n'),
    example: e == null ? null : (_) => _preview(m, e, s, store),
  );
}

/// The save's preview when its store holds a fresh one, else the episode's
/// art while the preview is asked for.
Widget _preview(GameMenuState m, CatalogEntry e, MenuSave s, String? store) {
  final art = UiImage(
    episodeBackdrop(e, artJesse(m, e.season, s.slot)),
    cover: true,
  );
  if (store == null) return art;
  if (!previewFresh(store, s.bundle)) {
    m.widget.previews?.want(e, store, s);
    return art;
  }
  return Image.file(
    File(UserStore.previewPath(store, s.bundle)),
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => art,
  );
}
