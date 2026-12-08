// The main menu during a conversion. The main page shows a panel with the
// progress, the time left and the episodes ready or in work, which opens the
// Game Setup's Conversion tab. A popup says that a season's first episode
// became playable. The episode select shows the episodes that are not
// converted yet.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../setup/ready_popup.dart';
import '../setup/setup_data.dart';
import '../setup/setup_pages.dart'
    show setupPassed, setupTabIds, setupWaiting, setupWarning;
import '../setup/setup_progress.dart' show stepStart;
import '../setup/setup_texts.dart';
import 'episode_art.dart';
import 'episode_pages.dart';
import 'game_catalog.dart';
import 'game_menu.dart';
import 'menu_pages.dart' show keyArt;

/// The conversion that the main page shows, one that runs, paused or
/// stopped. Null without one or once it is finished.
SetupConversion? shownConversion(GameMenuState m) {
  final c = m.setup.state.conversion;
  return c.started && !c.finished ? c : null;
}

/// The panel's heading for [c].
String statusHeading(SetupConversion c) => c.running
    ? 'Converting the Game'
    : c.paused
    ? 'Conversion Paused'
    : 'Conversion Stopped';

/// The progress of [c] and its time left while it runs, such as
/// `34 % · About 52 min left`.
String statusValue(SetupConversion c) => [
  percentText(c.progress),
  if (c.running && c.left != null) '${leftText(c.left!)} left',
].join(' · ');

/// The lines of the panel. Each season's first episode once it is ready
/// comes first, then each overlay and balance in work. More than [most]
/// lines end in a line that counts the rest.
List<(String, String, Color)> statusLines(SetupConversion c, {int most = 4}) {
  final female = c.episodes.any((e) => e.female != null);
  final ready = [
    for (final e in c.episodes)
      if (e.number == 1 && e.playable)
        (episodeName(e), 'Ready to play', setupPassed),
  ];
  String state(SetupPart p) => !c.running
      ? 'Paused'
      : switch (stepSpent(p, c.at)) {
          // A step without a count shows its time, as Converting Now does.
          final d? when p.progress == stepStart[p.step] => spentText(d),
          _ => percentText(p.progress),
        };
  final work = [
    for (final e in c.episodes)
      for (final (p, jesse) in [(e.male, 'male'), (e.female, 'female')])
        if (p != null && p.state == ConvertState.converting)
          (
            '${episodeName(e)}${female && jesse == 'female' ? ', female' : ''}',
            state(p),
            c.running ? setupWarning : setupWaiting,
          ),
    for (final MapEntry(key: season, value: b) in c.balances.entries)
      if (b.state == ConvertState.converting || c.holding == season)
        (
          '${seasonName(season)}, balance',
          c.holding == season ? 'Waits for Play' : state(b),
          c.running ? setupWarning : setupWaiting,
        ),
  ];
  final room = most - ready.length;
  if (work.length <= room) return [...ready, ...work];
  return [
    ...ready,
    ...work.take(room - 1),
    ('${work.length - room + 1} more in work', '', setupWaiting),
  ];
}

/// The main page's hint of the panel's input.
List<UiHint> statusHints(GameMenuState m) =>
    shownConversion(m) == null ? const [] : [uiOwnHint('Conversion')];

/// Opens the Game Setup's Conversion tab from the main page.
void openConversion(GameMenuState m) {
  m.openSetup(setupTabIds.indexOf('conversion'));
}

/// [child], the main page, with F and a pad's Y opening the Conversion tab
/// while a conversion shows.
Widget withStatusKeys(GameMenuState m, Widget child) => Actions(
  actions: {
    UiRowActionIntent: CallbackAction<UiRowActionIntent>(
      onInvoke: (i) {
        if (i.index != 0 || i.deletes == true) return null;
        if (shownConversion(m) == null) return null;
        UiTheme.of(m.context).sounds.play(UiSound.press);
        openConversion(m);
        return null;
      },
    ),
  },
  child: child,
);

/// The main page's panel of the conversion, at the right above the logo
/// row, or nothing while none shows. A click opens the Conversion tab.
List<Widget> statusPanel(GameMenuState m) {
  final c = shownConversion(m);
  if (c == null) return const [];
  return [
    UiAt(
      right: UiSpace.margin,
      bottom: _panelBottom,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => openConversion(m),
          child: _Panel(c),
        ),
      ),
    ),
  ];
}

/// The panel's bottom, a step above the logo row's highest edge.
const _panelBottom = 176.0;

const _label = UiTextStyle(
  font: 'GameplayDisplaySmall',
  glyphScale: 0.8,
  shadowHeight: 3,
  shadowColor: Color(0xFF000000),
);

/// A thin progress bar of [value] from 0 to 1 in the slider's bar, [width]
/// by [height] reference pixels. A [paused] bar is grey.
class UiProgressBar extends StatelessWidget {
  const UiProgressBar({
    super.key,
    required this.value,
    required this.width,
    this.height = 22,
    this.paused = false,
  });

  final double value, width, height;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const inset = 4.0;
    return SizedBox(
      width: width * px,
      height: height * px,
      child: Stack(
        children: [
          const Positioned.fill(
            child: UiSliceBox(UiSkin.sliderBar, opacity: 0.95),
          ),
          Positioned(
            left: inset * px,
            top: inset * px,
            bottom: inset * px,
            width: (width - 2 * inset) * value.clamp(0.0, 1.0) * px,
            // The fill of the settings' sliders.
            child: ColoredBox(
              color: paused ? const Color(0x80777777) : const Color(0xC06E6EDC),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.c);

  final SetupConversion c;

  static const width = 600.0, pad = 26.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const inner = width - 2 * pad;
    final small = _label.copyWith(
      glyphScale: 0.7,
      color: const Color(0xFFDDDDDD),
    );
    // The box takes the size of the texts over it.
    return SizedBox(
      width: width * px,
      child: Stack(
        children: [
          const Positioned.fill(child: UiPanelBox(child: SizedBox.expand())),
          Padding(
            padding: EdgeInsets.all(pad * px),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UiText(
                      statusHeading(c),
                      style: _label,
                      align: UiAlign.left,
                      width: inner * 0.55,
                      maxLines: 1,
                    ),
                    UiText(
                      statusValue(c),
                      style: _label,
                      align: UiAlign.right,
                      width: inner * 0.45,
                      maxLines: 1,
                    ),
                  ],
                ),
                SizedBox(height: 12 * px),
                UiProgressBar(
                  value: c.progress,
                  width: inner,
                  paused: !c.running,
                ),
                SizedBox(height: 8 * px),
                for (final (name, value, colour) in statusLines(c))
                  Padding(
                    padding: EdgeInsets.only(top: 6 * px),
                    child: Row(
                      children: [
                        UiText(
                          name,
                          style: small,
                          align: UiAlign.left,
                          width: inner * 0.65,
                          maxLines: 1,
                        ),
                        UiText(
                          value,
                          style: small.copyWith(color: colour),
                          align: UiAlign.right,
                          width: inner * 0.35,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the popup of a season whose first episode became playable while
/// the main page shows, once per season. The episode must be in the menu's
/// game folder. Its Episodes opens the episode select at that episode.
void announceReady(GameMenuState m) {
  if (!m.mounted || m.pages.last != 'main' || m.popup != null) return;
  final seasons = m.setup.takeReady(
    (season) =>
        m.widget.catalog[season]?.any((e) => e.isEpisode && e.number == 1) ??
        false,
  );
  if (seasons.isEmpty) return;
  final first = seasons.first;
  final t = menuReadyText(seasons);
  m.showPopup((
    header: t.header,
    message: t.message,
    buttons: [
      UiPopupButton('Episodes', () {
        m.back();
        m.focusOf['main'] = 'episodes';
        m.focusOf['episodes'] = 'ep${first}01';
        m.open('episodes');
      }),
      UiPopupButton('OK', m.back),
    ],
  ));
}

/// The episodes of the conversion that the game folder does not hold yet,
/// each with its card in grey and its state.
List<(CatalogEntry, UiCarouselCard)> pendingCards(GameMenuState m) {
  final c = m.setup.state.conversion;
  if (!c.started) return const [];
  final held = {
    for (final l in m.widget.catalog.values)
      for (final e in l) e.name,
  };
  return [
    for (final p in c.episodes)
      if (!held.contains(p.overlay)) _pendingCard(m, c, p),
  ];
}

(CatalogEntry, UiCarouselCard) _pendingCard(
  GameMenuState m,
  SetupConversion c,
  SetupEpisode p,
) {
  final e = CatalogEntry(
    name: p.overlay,
    path: '',
    season: p.season,
    episodeSet: 'Episode${p.number.toString().padLeft(2, '0')}',
    scene: '',
  );
  final t = m.seasons[p.season]?.texts ?? const {};
  final label = stripMarkup(
    t['label_episode${p.number}'] ?? 'Episode ${p.number}',
  );
  final converting = p.male.state == ConvertState.converting;
  final season = seasonTitle(p.season).toUpperCase();
  final state = !c.running && converting
      ? 'PAUSED AT ${percentText(p.male.progress)}'
      : converting
      ? 'CONVERTING ${percentText(p.male.progress)}'
      : 'WAITING';
  // Before Season Two is in the game folder, its first key art comes from
  // the setup's look.
  final art = m.widget.catalog.containsKey(2)
      ? displayArt(p.number)
      : keyArt(1);
  return (
    e,
    UiCarouselCard(
      id: p.overlay,
      label: label,
      image: p.season == 1
          ? madeCard(e) ?? 'ui_seasonPass_seasonOneImage'
          : art,
      tag: season,
      backdrop: p.season == 1
          ? madeArt(e) ?? 'ui_seasonPass_seasonOneBackground'
          : art,
      title: episodePanelTitle(
        m,
        e,
        title: t.isEmpty ? seasonTitle(p.season).toUpperCase() : null,
      ),
      status: '$season · $state',
      body: t['episodes_descriptionEpisode${p.number}'] ?? '',
      note: converting
          ? 'Lectern is converting this episode.\n'
                'You can play it when that is done.'
          : 'Lectern converts this episode after the ones before it.\n'
                'You can play it when that is done.',
      noteWarns: false,
    ),
  );
}
