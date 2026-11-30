// The game menu's pages as list menus, the main page, a season's episodes,
// an episode's New Game and Continue, the saves and the settings. Labels
// are the seasons' own texts where they have one [SRC Menu_Main.lua,
// Menu_Options.lua, Menu_Episodes.lua of S2, Menu_EpisodeSelect.lua of S1].
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../launch/args.dart' show InputKind;
import 'controls_diagram.dart';
import 'game_catalog.dart';
import 'game_menu.dart';
import 'menu_service.dart';

/// The dialog nodes the menu reads of [season]'s ui_menu.dlog.
List<String> menuTextNodes(int season) => [
  for (final n in const [
    'label_continue',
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
    'label_antialiasing',
    'label_exit',
    'label_quit',
    'legend_previousMenu',
    'popup_quit_header',
    'popup_quit_message',
    'label_yes',
    'label_no',
    'label_episode',
    'epi_continue',
    'epi_start',
    'epi_restart',
  ])
    n,
  for (var i = 1; i <= 8; i++) ...[
    'label_episode$i',
    'episodes_panelTitleEpisode$i',
    'episodes_descriptionEpisode$i',
    if (season == 1) 'epi_title$i',
  ],
];

/// A page and how it shows, as a [side] menu over a backdrop or a list
/// menu on the dirt, with [body] over the list menu's room when it has one.
typedef MenuPage = ({
  UiMenuPage page,
  bool side,
  String? backdrop,
  String? logo,
  Widget? body,
});

/// S2's key art of [episode] (1 to 5), the picture its episode select shows.
String keyArt(int episode) => 'ui_carouselDisplay_imageEpisode$episode';

/// The page [id] of [m], one of `main`, `season:<n>`, `episode:<overlay>`,
/// `saves`, `settings`, `settings:audio`, `settings:controls` and
/// `settings:graphics`.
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
    ['season', final n] => _season(m, int.parse(n), legend),
    ['episode', final name] => _episode(m, name, legend),
    ['saves'] => _list(_saves(m, legend)),
    ['choices'] => _choices(m, legend),
    ['settings'] => _list(_settings(m, legend)),
    ['settings', 'audio'] => _list(_audio(m, legend)),
    ['settings', 'controls'] => _list(_controls(m, legend)),
    ['settings', 'graphics'] => _list(_graphics(m, legend)),
    ['settings', 'diagram'] => _list(
      UiMenuPage(
        id: id,
        header: m.text('label_controls', 'Controls'),
        items: const [],
        legend: legend,
        onBack: m.back,
      ),
      body: controlsDiagram(m),
    ),
    _ => _main(m),
  };
}

MenuPage _list(UiMenuPage p, {Widget? body}) =>
    (page: p, side: false, backdrop: null, logo: null, body: body);

String _seasonTitle(int n) => n == 1 ? 'Season One' : 'Season Two';

MenuPage _main(GameMenuState m) {
  final latest = _latestSave(m);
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
            info: _episodeInfo(m, latest.$1),
          ),
        for (final season in m.widget.catalog.keys.toList()..sort())
          UiMenuButton(
            'season$season',
            _seasonTitle(season),
            () => _go(m, 'main', 'season$season', 'season:$season'),
            info: UiItemInfo(
              backdrop: season == 1
                  ? 'ui_seasonPass_seasonOneBackground'
                  : keyArt(1),
              image: season == 1
                  ? 'ui_seasonPass_seasonOneImage'
                  : 'ui_seasonPass_seasonTwoImage',
            ),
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
        UiMenuButton(
          'settings',
          m.text('label_settings', 'Settings'),
          () => _go(m, 'main', 'settings', 'settings'),
        ),
        UiMenuButton('exit', m.text('label_quit', 'Exit Game'), m.quit),
      ],
      onBack: m.quit,
    ),
    side: true,
    backdrop: keyArt(1),
    logo: 'ui_imageDefaultFeed',
    body: null,
  );
}

/// Opens [page] from [from], keeping [button] focused there for the way
/// back.
void _go(GameMenuState m, String from, String button, String page) {
  m.focusOf[from] = button;
  m.open(page);
}

/// The newest save of either season with an episode to load it in.
(CatalogEntry, MenuSave)? _latestSave(GameMenuState m) {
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

/// The heading and title of [e] from its season's texts. S2's panel title
/// holds both with the heading as its first line, and S1 has its episode
/// titles.
(String, String) _titles(GameMenuState m, CatalogEntry e) {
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

UiItemInfo _episodeInfo(GameMenuState m, CatalogEntry e) {
  final (heading, title) = _titles(m, e);
  final t = m.seasons[e.season]?.texts ?? const {};
  return UiItemInfo(
    backdrop: e.season == 2
        ? keyArt(e.number)
        : 'ui_seasonPass_seasonOneBackground',
    image: e.season == 1 ? 'ui_seasonPass_seasonOneImage' : null,
    heading: e.isEpisode ? heading : '$heading · ${e.sceneWords}',
    title: e.isEpisode ? title : e.sceneWords,
    body: e.isEpisode ? t['episodes_descriptionEpisode${e.number}'] ?? '' : '',
  );
}

String _entryLabel(GameMenuState m, CatalogEntry e) =>
    e.isEpisode ? stripMarkup(_titles(m, e).$1) : e.sceneWords;

MenuPage _season(GameMenuState m, int season, List<UiLegendEntry> legend) {
  final id = 'season:$season';
  final list = m.widget.catalog[season] ?? const [];
  return (
    page: UiMenuPage(
      id: id,
      header: _seasonTitle(season),
      focus: m.focusOf[id],
      items: [
        for (final e in list)
          UiMenuButton(
            e.name,
            _entryLabel(m, e),
            () => _go(m, id, e.name, 'episode:${e.name}'),
            info: _episodeInfo(m, e),
          ),
      ],
      legend: legend,
      onBack: m.back,
    ),
    side: true,
    backdrop: season == 1 ? 'ui_seasonPass_seasonOneBackground' : keyArt(1),
    logo: null,
    body: null,
  );
}

MenuPage _episode(GameMenuState m, String name, List<UiLegendEntry> legend) {
  final e = [
    for (final l in m.widget.catalog.values) ...l,
  ].where((x) => x.name == name).firstOrNull;
  if (e == null) return _main(m);
  final id = 'episode:$name';
  final all = m.seasons[e.season]?.saves ?? const <MenuSave>[];
  final saves = [
    for (final s in all)
      if (s.project.toLowerCase() == e.episodeSet.toLowerCase()) s,
  ]..sort((a, b) => a.date.compareTo(b.date));
  // The season's playthroughs, one save slot each, and the next free slot
  // for a new one.
  final slots = {for (final s in all) s.slot}.toList()..sort(_bySlot);
  final fresh =
      'saveslot${slots.isEmpty ? 1 : _slotNumber(slots.last) + 1}.bundle';
  final info = _episodeInfo(m, e);
  // A later episode's new game reads the earlier episodes' choices from
  // the slot's own event log, or as the menu randomises them, or from the
  // shipped generated logs A and B (bootStart's `choices`).
  const choiceModes = ['save', 'random', 'A', 'B'];
  const choiceLabels = ['Mine', 'Random', 'Set A', 'Set B'];
  String playthrough(String slot) => 'Playthrough ${_slotNumber(slot)}';
  Map<String, Object?> newGame(String slot) => {
    'kind': 'episode',
    'slot': slot,
    if (e.number > 1) 'choices': m.choices,
  };
  return (
    page: UiMenuPage(
      id: id,
      header: stripMarkup(_titles(m, e).$1),
      items: [
        if (!e.isEpisode)
          UiMenuButton(
            'play',
            'Play',
            () => m.start(e, {'kind': 'treehouse'}),
            info: info,
          )
        else ...[
          // The newest save of each playthrough in this episode.
          for (final slot in slots)
            if (saves.lastWhere((s) => s.slot == slot, orElse: () => _none)
                case final last when !identical(last, _none))
              UiMenuButton(
                'continue:$slot',
                '${m.text('label_continue', 'Continue')} · ${playthrough(slot)}',
                () => m.start(e, {
                  'kind': 'continue',
                  'save': last.bundle,
                  'slot': slot,
                }),
                info: info,
              ),
          for (final slot in slots)
            UiMenuButton(
              'new:$slot',
              'New Game · ${playthrough(slot)}',
              () => m.start(e, newGame(slot)),
              info: info,
            ),
          UiMenuButton(
            'new',
            slots.isEmpty ? 'New Game' : 'New Game · New Playthrough',
            () => m.start(e, newGame(fresh)),
            info: info,
          ),
          if (e.number > 1)
            UiMenuButton(
              'choices',
              'Earlier choices: ${choiceLabels[choiceModes.indexOf(m.choices)]}',
              () => m.setChoices(
                choiceModes[(choiceModes.indexOf(m.choices) + 1) %
                    choiceModes.length],
              ),
              info: info,
            ),
        ],
      ],
      legend: legend,
      onBack: m.back,
    ),
    side: true,
    backdrop: info.backdrop,
    logo: null,
    body: null,
  );
}

/// The choices recap: each season's playthroughs with the option each
/// choice of the season's choice data took, as the game's Stats page shows
/// them [SRC Menu_Stats.lua, UI_StatPage.lua, ChoiceStats.lua]. A season
/// whose store lacks the data says so, where the game locks its Stats.
MenuPage _choices(GameMenuState m, List<UiLegendEntry> legend) {
  final items = <UiMenuItem>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final d = m.seasons[season]!;
    items.add(UiMenuText('s$season', _seasonTitle(season)));
    if (!d.hasChoiceData) {
      items.add(
        UiMenuButton(
          'none$season',
          'No choice data offline',
          null,
          locked: true,
        ),
      );
      continue;
    }
    var slot = '';
    for (final (i, c) in d.choices.indexed) {
      if (c.slot != slot) {
        slot = c.slot;
        items.add(
          UiMenuText('$season:$slot', 'Playthrough ${_slotNumber(slot)}'),
        );
      }
      items.add(
        UiMenuButton(
          '$season:$i',
          stripMarkup(c.choice),
          () {},
          info: UiItemInfo(
            image: c.image.isEmpty ? null : c.image,
            heading: m.text(
              'label_episode${c.episode}',
              'Episode ${c.episode}',
            ),
            title: stripMarkup(c.choice),
            body: '${stripMarkup(c.option)} (${c.percent.round()} %)',
          ),
        ),
      );
    }
  }
  return (
    page: UiMenuPage(
      id: 'choices',
      header: m.text('label_stats', 'Choices'),
      items: items,
      focus: items.whereType<UiMenuButton>().firstOrNull?.id,
      legend: legend,
      onBack: m.back,
    ),
    side: true,
    backdrop: keyArt(1),
    logo: null,
    body: null,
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

/// The number of a save slot `saveslot<n>.bundle`, 1 when it has none.
int _slotNumber(String slot) =>
    int.tryParse(RegExp(r'\d+').firstMatch(slot)?[0] ?? '') ?? 1;

int _bySlot(String a, String b) => _slotNumber(a) - _slotNumber(b);

UiMenuPage _saves(GameMenuState m, List<UiLegendEntry> legend) {
  final items = <UiMenuItem>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final saves = [...m.seasons[season]!.saves]
      ..sort((a, b) => b.date.compareTo(a.date));
    if (saves.isEmpty) continue;
    items.add(UiMenuText('s$season', _seasonTitle(season)));
    for (final s in saves) {
      final e = episodeOf(m.widget.catalog, s.project);
      final label =
          '${m.text('label_episode${s.episode}', 'Episode ${s.episode}')}  ${s.date}';
      items.add(
        UiMenuButton(
          s.bundle,
          stripMarkup(label),
          e == null
              ? null
              : () => m.start(e, {
                  'kind': 'continue',
                  'save': s.bundle,
                  'slot': s.slot,
                }),
          locked: e == null,
        ),
      );
    }
  }
  return UiMenuPage(
    id: 'saves',
    header: m.text('header_saveFiles', 'Save Files'),
    items: items,
    focus: items.whereType<UiMenuButton>().firstOrNull?.id,
    legend: legend,
    onBack: m.back,
  );
}

UiMenuPage _settings(GameMenuState m, List<UiLegendEntry> legend) {
  const id = 'settings';
  return UiMenuPage(
    id: id,
    header: m.text('header_settings', 'Settings'),
    focus: m.focusOf[id],
    items: [
      // The exe's order [SRC Menu_Options.lua Menu_Options].
      UiMenuButton(
        'controls',
        m.text('label_controls', 'Controls'),
        () => _go(m, id, 'controls', 'settings:controls'),
      ),
      UiMenuButton(
        'audio',
        m.text('label_audiodisplay', 'Audio/Display'),
        () => _go(m, id, 'audio', 'settings:audio'),
      ),
      UiMenuButton(
        'graphics',
        m.text('label_graphics', 'Graphics'),
        () => _go(m, id, 'graphics', 'settings:graphics'),
      ),
    ],
    legend: legend,
    onBack: m.back,
  );
}

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

UiMenuToggle _onOff(
  GameMenuState m,
  String id,
  String label,
  String key,
  bool fallback,
) {
  final on = m.pref(key) is bool ? m.pref(key)! as bool : fallback;
  return UiMenuToggle(
    id,
    label,
    [m.text('label_on', 'On'), m.text('label_off', 'Off')],
    on ? 0 : 1,
    (i) => m.setPref(key, i == 0),
  );
}

UiMenuPage _audio(GameMenuState m, List<UiLegendEntry> legend) {
  // Subtitle Size's values and labels [SRC Menu_Options.lua
  // Menu_AudioDisplay: {0, 0.5, 1}, small, medium, large].
  const sizes = [0.0, 0.5, 1.0];
  final size = _num(m.pref('Subtitle Size'), 0);
  var sizeIndex = 0;
  for (var i = 1; i < sizes.length; i++) {
    if ((sizes[i] - size).abs() < (sizes[sizeIndex] - size).abs()) {
      sizeIndex = i;
    }
  }
  return UiMenuPage(
    id: 'settings:audio',
    header: m.text(
      'header_audiodisplay',
      m.text('label_audiodisplay', 'Audio/Display'),
    ),
    items: [
      UiMenuSlider(
        'master',
        m.text('label_volume_master', 'Master Volume'),
        _num(m.pref('Volume Master'), 1),
        (v) => m.setPref('Volume Master', v),
      ),
      UiMenuSlider(
        'music',
        m.text('label_volume_music', 'Music Volume'),
        _num(m.pref('Volume Music'), 1),
        (v) => m.setPref('Volume Music', v),
      ),
      _onOff(
        m,
        'subtitles',
        m.text('label_subtitles', 'Subtitles'),
        'Enable Subtitles',
        true,
      ),
      UiMenuToggle(
        'subtitleSize',
        m.text('label_subtitleSize', 'Subtitle Size'),
        [
          m.text('label_small', 'Small'),
          m.text('label_medium', 'Medium'),
          m.text('label_large', 'Large'),
        ],
        sizeIndex,
        (i) => m.setPref('Subtitle Size', sizes[i]),
      ),
    ],
    focus: 'master',
    legend: legend,
    onBack: m.back,
  );
}

UiMenuPage _controls(GameMenuState m, List<UiLegendEntry> legend) {
  final inputs = m.inputs;
  final current = m.input;
  final index = inputs.indexWhere((e) => e.$1 == current);
  final dots = m.pref('Enable Reticle Hint Dots');
  return UiMenuPage(
    id: 'settings:controls',
    header: m.text('label_controls', 'Controls'),
    items: [
      // The controls diagram of S2's Controls page [SRC Menu_Controls.lua].
      UiMenuButton(
        'diagram',
        m.text('label_controlsDiagram', 'Controls Diagram'),
        () => _go(m, 'settings:controls', 'diagram', 'settings:diagram'),
      ),
      UiMenuToggle(
        'input',
        'Input',
        // The launcher's long label of Auto takes two lines in a toggle's
        // value; a pad's name stays whole.
        [
          for (final (device, label) in inputs)
            device.kind == InputKind.auto ? 'Auto' : label,
        ],
        index < 0 ? 0 : index,
        (i) => m.widget.options.onInputDevice(inputs[i].$1),
      ),
      _onOff(
        m,
        'invertY',
        m.text('label_inverty', 'Invert Y Axis'),
        'Invert Joystick',
        false,
      ),
      UiMenuToggle(
        'showDots',
        m.text('label_displayStyle', 'Reticle Hint Dots'),
        [
          m.text('label_standard', 'Standard'),
          m.text('label_minimal', 'Minimal'),
        ],
        dots == false ? 1 : 0,
        (i) => m.setPref('Enable Reticle Hint Dots', i == 0),
      ),
    ],
    focus: 'input',
    legend: legend,
    onBack: m.back,
  );
}

UiMenuPage _graphics(GameMenuState m, List<UiLegendEntry> legend) {
  final o = m.widget.options;
  return UiMenuPage(
    id: 'settings:graphics',
    header: m.text('header_graphics', m.text('label_graphics', 'Graphics')),
    items: [
      for (final g in m.graphics)
        UiMenuToggle(
          g.key,
          g.label,
          [for (final (_, label) in g.choices) label],
          switch (g.choices.indexWhere(
            (c) => '${c.$1}' == '${int.tryParse(o.renderPrefs[g.key] ?? '')}',
          )) {
            final i when i >= 0 => i,
            _ => 0,
          },
          (i) => o.onRenderPref(g.key, g.choices[i].$1?.toString()),
        ),
      _onOff(
        m,
        'antialiasing',
        m.text('label_antialiasing', 'Anti-Aliasing'),
        'FX anti-aliasing',
        true,
      ),
    ],
    focus: m.graphics.firstOrNull?.key,
    legend: legend,
    onBack: m.back,
  );
}
