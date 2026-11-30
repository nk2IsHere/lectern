// The game menu's pages, the main page, the saves, the choices recap and
// the settings, with the episode select of episode_pages.dart. Labels are
// the seasons' own texts where they have one [SRC Menu_Main.lua,
// Menu_Options.lua, Menu_Episodes.lua of S2, Menu_EpisodeSelect.lua of S1].
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../launch/args.dart' show InputKind;
import 'controls_diagram.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'game_menu.dart';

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
    'legend_moreOptions',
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
  UiCarouselPage? carousel,
});

/// S2's key art of [episode] (1 to 5), the picture its episode select shows.
String keyArt(int episode) => 'ui_carouselDisplay_imageEpisode$episode';

/// The page [id] of [m], one of `main`, `episodes`, `episode:<overlay>`,
/// `saves`, `choices`, `settings`, `settings:audio`, `settings:controls`,
/// `settings:graphics` and `settings:diagram`.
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
    ['episode', final name] => episodePage(m, name, legend),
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

MenuPage _list(UiMenuPage p, {Widget? body}) => (
  page: p,
  side: false,
  backdrop: null,
  logo: null,
  body: body,
  carousel: null,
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
            info: episodeInfo(m, latest.$1),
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
    carousel: null,
  );
}

/// Opens [page] from [from], keeping [button] focused there for the way
/// back.
void _go(GameMenuState m, String from, String button, String page) {
  m.focusOf[from] = button;
  m.open(page);
}

/// The choices recap: each season's playthroughs with the option each
/// choice of the season's choice data took, as the game's Stats page shows
/// them [SRC Menu_Stats.lua, UI_StatPage.lua, ChoiceStats.lua]. A season
/// whose store lacks the data says so, where the game locks its Stats.
MenuPage _choices(GameMenuState m, List<UiLegendEntry> legend) {
  final items = <UiMenuItem>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final d = m.seasons[season]!;
    items.add(UiMenuText('s$season', seasonTitle(season)));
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
          UiMenuText('$season:$slot', 'Playthrough ${slotNumber(slot)}'),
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
      legend: legend,
      onBack: m.back,
    ),
    side: true,
    backdrop: keyArt(1),
    logo: null,
    body: null,
    carousel: null,
  );
}

UiMenuPage _saves(GameMenuState m, List<UiLegendEntry> legend) {
  final items = <UiMenuItem>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final saves = [...m.seasons[season]!.saves]
      ..sort((a, b) => b.date.compareTo(a.date));
    if (saves.isEmpty) continue;
    items.add(UiMenuText('s$season', seasonTitle(season)));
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
        // value. A pad's name stays whole.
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
