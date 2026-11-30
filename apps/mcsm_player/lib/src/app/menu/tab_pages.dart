// The menu's pages on the settings' tab screen beside Settings and Save
// Files: Your Choices, Credits and Licences, and an episode's More Options.
// Every page of the menu but the main page's list has the one breadcrumb,
// tab bar, list and panel.
import 'package:flutter/foundation.dart'
    show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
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

/// Credits and Licences: a tab per season with the roll of its episodes'
/// credits, the last episode's first, and a tab of the licences of the code
/// the player is built from, a row per package.
UiSettingsPage creditsPage(GameMenuState m) {
  final tabs = <UiSettingsTab>[
    for (final season in m.seasons.keys.toList()..sort())
      if (m.credits(season) case final c when c.isNotEmpty)
        UiSettingsTab(
          'credits$season',
          seasonTitle(season),
          const [],
          body: (_) => UiCreditsRoll(c, initial: c.length - 1),
        ),
    UiSettingsTab('licences', 'Licences', [
      for (final (i, l) in m.licences.indexed)
        UiSettingInfo('l$i', l.package, description: l.text),
    ]),
  ];
  return _page(m, m.text('label_credits', 'Credits'), tabs);
}

/// A package's licences for the Licences tab.
typedef MenuLicence = ({String package, String text});

/// Reads the licences Flutter's [LicenseRegistry] holds into one entry per
/// package in alphabetical order, the package's distinct licences joined.
Future<List<MenuLicence>> readLicences() async {
  if (!_noticesAdded) {
    _noticesAdded = true;
    LicenseRegistry.addLicense(_vendoredNotices);
  }
  final byPackage = <String, Set<String>>{};
  await for (final l in LicenseRegistry.licenses) {
    final text = StringBuffer();
    for (final p in l.paragraphs) {
      // A line that a licence file wraps inside a sentence comes as its
      // own paragraph; it joins the sentence again.
      final joins =
          text.isNotEmpty &&
          !RegExp(r'[.:;!?)]$').hasMatch(text.toString()) &&
          RegExp(r'^[a-z(]').hasMatch(p.text);
      text.write(
        joins
            ? ' ${p.text}'
            : '${text.isEmpty ? '' : '\n\n'}${'  ' * p.indent}${p.text}',
      );
    }
    for (final p in l.packages) {
      (byPackage[p] ??= <String>{}).add(text.toString());
    }
  }
  final names = byPackage.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    for (final n in names)
      (package: n, text: byPackage[n]!.join('\n\n* * *\n\n')),
  ];
}

var _noticesAdded = false;

/// The notices of the code that the packages vendor or port, by the name
/// the Licences tab lists them under, in the app's assets.
const _notices = {
  'Lua 5.2.3': 'lua',
  'minimp3': 'minimp3',
  'stb_vorbis': 'stb_vorbis',
  'flutter_scene shaders': 'flutter_scene',
};

Stream<LicenseEntry> _vendoredNotices() async* {
  for (final MapEntry(key: name, value: file) in _notices.entries) {
    final text = await rootBundle.loadString('assets/notices/$file.txt');
    yield LicenseEntryWithLineBreaks([name], text);
  }
}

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
