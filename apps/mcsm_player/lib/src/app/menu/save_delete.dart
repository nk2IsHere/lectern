// The deletion of saves and playthroughs from Save Files and More Options,
// and the question before a new game in a playthrough that has saves. Each
// asks with the game's own popup texts [SRC Menu_Saves.lua
// Menu_Saves_DeleteWarnBySlot, Menu_Episodes.lua Menu_Episodes_Restart of
// S2].
import 'package:mcsm_ui/mcsm_ui.dart';

import 'episode_pages.dart';
import 'game_menu.dart';
import 'menu_service.dart' show MenuSave;
import 'playthrough.dart' show testRunSlot;

/// The texts of the popups of the deletions and of a new game.
const deleteTextNodes = [
  'popup_delete_header',
  'popup_delete_message',
  'popup_restartepisode_header',
  'label_ok',
  'label_cancel',
];

/// The name of the playthrough [slot] in the menu.
String playthroughName(String slot) =>
    slot == testRunSlot ? 'Test Run' : 'Playthrough ${slotNumber(slot)}';

/// The game's question before a deletion of [name], its
/// `popup_delete_message` with [name] in place of `{SAVE FILE NAME}`.
String _deleteMessage(GameMenuState m, String name) => m
    .text(
      'popup_delete_message',
      'Are you sure you want to delete: '
          '{SAVE FILE NAME}?',
    )
    .replaceAll('{SAVE FILE NAME}', name);

/// The second actions of [season]'s save [s] in Save Files, the deletion of
/// the save and of its playthrough.
List<UiRowAction> saveActions(
  GameMenuState m,
  int season,
  MenuSave s,
  String name,
) => [
  UiRowAction(
    'Delete Save',
    () => confirmDeleteSave(m, season, s, name),
    deletes: true,
  ),
  UiRowAction(
    'Delete ${playthroughName(s.slot)}',
    () => confirmDeletePlaythrough(m, season, s.slot),
    deletes: true,
  ),
];

/// [s] is the only save of its playthrough in [season].
bool isLastSave(GameMenuState m, int season, MenuSave s) =>
    !(m.seasons[season]?.saves.any(
          (x) => x.slot == s.slot && x.bundle != s.bundle,
        ) ??
        false);

/// Asks before the deletion of [season]'s save [s], shown as [name]. The
/// last save of a playthrough takes the playthrough with it, its Jesse and
/// its record of choices, which frees the slot: the next new game there
/// asks for Jesse again.
void confirmDeleteSave(GameMenuState m, int season, MenuSave s, String name) {
  final last = isLastSave(m, season, s);
  m.confirm(
    m.text('popup_delete_header', 'Delete'),
    last
        ? '${_deleteMessage(m, name)}\n'
              'It is the last save of ${playthroughName(s.slot)}, so this '
              'also deletes the playthrough and the record of its choices.'
        : _deleteMessage(m, name),
    () => last
        ? m.deleteSaves(season, s.slot)
        : m.deleteSaves(season, s.slot, bundle: s.bundle),
  );
}

/// Asks before the deletion of [season]'s playthrough [slot] with all its
/// saves and its record of choices.
void confirmDeletePlaythrough(GameMenuState m, int season, String slot) =>
    m.confirm(
      m.text('popup_delete_header', 'Delete'),
      '${_deleteMessage(m, playthroughName(slot))}\n'
      'This also deletes its saves and the record of its choices.',
      () => m.deleteSaves(season, slot),
    );

/// Asks before a new game of [episode] in the playthrough [slot], which
/// has saves, then calls [start]. Continue then goes on from the new game.
void confirmNewGame(
  GameMenuState m,
  String episode,
  String slot,
  void Function() start,
) => m.confirm(
  m.text('popup_restartepisode_header', 'Restart Episode'),
  'Start a new game of $episode in ${playthroughName(slot)}? Continue then '
  'picks up from the new game.',
  start,
);
