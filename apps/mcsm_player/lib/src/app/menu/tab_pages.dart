// The menu's pages on the settings' tab screen beside Settings and Save
// Files: Your Choices, Credits and Licences, and an episode's More Options.
// Every page of the menu but the main page's list has the one breadcrumb,
// tab bar, list and panel.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../launch/args.dart' show InputKind;
import 'episode_pages.dart';
import 'game_menu.dart';

UiSettingsPage _page(
  GameMenuState m,
  String name,
  List<UiSettingsTab> tabs, {
  List<String> parents = const [],
}) {
  final tab = m.tabOf[name] ?? 0;
  return UiSettingsPage(
    path: [m.text('label_mainmenu', 'Main Menu'), ...parents, name],
    tabs: tabs,
    tab: tabs.isEmpty ? 0 : tab.clamp(0, tabs.length - 1),
    onTab: (i) => m.setTabOf(name, i),
    onBack: m.back,
    padGlyphs: m.input.kind == InputKind.pad,
  );
}

/// Your Choices: a tab per season, the season's playthroughs as headings
/// and each choice of the season's choice data with the option the
/// playthrough took [SRC Menu_Stats.lua, ChoiceStats.lua]. A season whose
/// store lacks the data says so, where the game locks its Stats.
UiSettingsPage choicesPage(GameMenuState m) {
  final tabs = <UiSettingsTab>[];
  for (final season in m.seasons.keys.toList()..sort()) {
    final d = m.seasons[season]!;
    final rows = <UiSetting>[];
    if (!d.hasChoiceData) {
      rows.add(UiSettingHeading('none$season', 'No choice data offline'));
    }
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

/// The credits' lines of [season], read from the largest landb of its
/// episodes' credits in the order of its entries. Roles and section titles
/// are the lines in the credits' title fonts and colour.
List<(String, bool)> creditsOf(int season) {
  final dir = Directory('${gameDir()}/s$season/json/landb');
  final files =
      (dir.existsSync() ? dir.listSync() : const <FileSystemEntity>[])
          .map((f) => f.path)
          .where(
            (p) => RegExp(r'ui_credits\d+_english\.landb\.json$').hasMatch(p),
          )
          .toList()
        // The credits of the episode that holds the most of them, the
        // season's whole roll where it has one.
        ..sort((a, b) => File(a).lengthSync().compareTo(File(b).lengthSync()));
  if (files.isEmpty) return const [];
  try {
    final root =
        (jsonDecode(File(files.last).readAsStringSync()) as Map)['root'] as Map;
    final out = <(String, bool)>[];
    void walk(Object? v) {
      if (v is Map) {
        if (v['mText'] case final String t when t.trim().isNotEmpty) {
          final title = t.contains('GameplayDisplay') || t.contains('#FFFF9E');
          out.add((stripMarkup(t).trim(), title));
          return;
        }
        v.values.forEach(walk);
      } else if (v is List) {
        v.forEach(walk);
      }
    }

    walk(root['mLanguageResources']);
    return out;
  } on Object {
    return const [];
  }
}

/// Credits and Licences: a tab per season with the season's own credits
/// and a tab of the licences of the code the player is built from
/// ([LicenseRegistry]).
UiSettingsPage creditsPage(GameMenuState m) {
  final tabs = <UiSettingsTab>[
    for (final season in m.seasons.keys.toList()..sort())
      UiSettingsTab('credits$season', seasonTitle(season), [
        for (final (i, (line, title)) in m.credits(season).indexed)
          title
              ? UiSettingHeading('c$season:$i', line)
              : UiSettingInfo('c$season:$i', line),
      ]),
    UiSettingsTab('licences', 'Licences', [
      for (final (i, l) in m.licences.indexed)
        UiSettingInfo(
          'l$i',
          l.packages.join(', '),
          description: l.text.length > 1400
              ? '${l.text.substring(0, 1400)}...'
              : l.text,
        ),
    ]),
  ];
  return _page(m, 'Credits', tabs);
}

/// A package's licence for the Licences tab.
typedef MenuLicence = ({List<String> packages, String text});

/// Reads the licences Flutter's [LicenseRegistry] holds, a package's
/// paragraphs joined.
Future<List<MenuLicence>> readLicences() async => [
  await for (final l in LicenseRegistry.licenses)
    (
      packages: l.packages.toList(),
      text: [for (final p in l.paragraphs) p.text].join('\n\n'),
    ),
];

/// An episode's More Options on the tab screen, its items as rows: a button
/// for each start and a heading for each group.
UiSettingsPage moreOptionsPage(GameMenuState m, UiMenuPage p) {
  final rows = <UiSetting>[
    for (final i in p.items)
      switch (i) {
        UiMenuButton() => UiSettingButton(
          i.id,
          i.label,
          // The rows that pick the earlier choices step a setting.
          action: i.id == 'choices' || i.id == 'import' ? 'Change' : 'Start',
          onPressed: i.onPressed ?? () {},
          disabled: i.locked ? 'Not available.' : null,
          description: i.info?.body ?? '',
        ),
        UiMenuText() => UiSettingHeading(i.id, stripMarkup(i.text)),
        _ => UiSettingHeading(i.id, ''),
      },
  ];
  return _page(
    m,
    p.header,
    [UiSettingsTab('more', m.text('legend_moreOptions', 'More Options'), rows)],
    parents: [m.text('label_episodes', 'Episodes')],
  );
}
