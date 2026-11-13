part of 'session.dart';

/// Season 2's new game as its menus start one (docs/formats/s2/new-game.md):
/// Play (`Menu_Main_Episodes`) opens the save file creator, which copies the
/// previous season's choices into the slot's event log, then Episode
/// Select's Start begins the episode.
extension GameSessionSaveCreator on GameSession {
  /// The menu's steps between Play and the episode's reset, in a system
  /// script state as the menu's: the save file creator's Start Now (its
  /// button, `Menu_CharacterSelect_Complete` with the season's Player
  /// Choice, `Menu_SaveFileCreator_StartNow`), then Episode Select's
  /// `Start <n>` (its log command, SetEpisode, EventLog_Start, "Begin
  /// Episode", EventLog_Save). The menus' UI steps are left out.
  ///
  /// [choices] `<nn>` copies `exampleGameSave<nn>.estore` as the creator's
  /// questions end in it (their own events left out); anything else is
  /// Start Now's save. Returns `startnow` or the number, for a replay.
  String _saveCreatorStart(String episodeSet, String choices) {
    final n = episodeNumber(episodeSet);
    final startNow = season.need(season.newGameSave, 'the new game save');
    final picked = int.tryParse(choices);
    final number = picked ?? startNow;
    final save = 'exampleGameSave${number.toString().padLeft(2, '0')}.estore';
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString('''
      require("SaveLoad.lua")
      require("PlayerChoice.lua")
      require("SaveFileImporter.lua")
      -- The Menu project's scripts load Subtitle.lua outside an episode,
      -- which makes the subtitle size a local pref.
      require("Subtitle.lua")
      Subtitle_SetDefaultValue()
      local n, save, number = $n, "$save", $number
      CreateEventLogEvent("Save File Creator Button Executed", "label_startNow", true)
      PlayerChoice_Set(${season.newGamePlayerChoice.toInt()})
      if ${picked == null} then
        SaveFileImporter_SavePreviousGameDataToSlot(save)
        CreateEventLogEvent("Save File Start Story", number, true)
      else
        SaveFileImporter_SavePreviousGameDataToSlot(save, save)
        CreateEventLogEvent("Save File Creator Success", "Customize", true)
      end
      CreateEventLogEvent("Episodes Menu Player Command", "Start " .. n, true)
      if IsLicensed() then
        SaveLoad_SetEpisode(n)
      end
      local slot = SaveLoad_GetSlot()
      EventLog_Start(slot)
      EventLog_SetNonPurgable(slot, true)
      CreateEventLogEvent("Begin Episode", n, true)
      EventLog_Save()
    ''');
    log('episode start: $episodeSet, previous season from $save');
    return picked == null ? 'startnow' : '$number';
  }

  /// A debug start's previous season (docs/formats/s2/new-game.md "A debug
  /// start"): the slot holds a new game's, the save file creator's Start
  /// Now copy of `exampleGameSave<nn>`, and its choices go into the logic
  /// before the button's command, as the episode's first script's
  /// `PersistentLogic_SetGameLogic` does in a new game. [ORACLE2 ep201
  /// Order Hall Treasure Room: the slot's "Previous Game Data Begin" is
  /// exampleGameSave39.estore, "Episode 103 - Chose Magnus" true]
  void _debugPreviousSeasonSave() {
    final number = season.need(season.newGameSave, 'the new game save');
    final save = 'exampleGameSave${number.toString().padLeft(2, '0')}.estore';
    lua.sm.doString('''
      require("SaveFileImporter.lua")
      if not SaveFileImporter_SlotContainsPreviousGameData(SaveLoad_GetSlot()) then
        SaveFileImporter_SavePreviousGameDataToSlot("$save")
      end
      if SubProject_IsEpisode() and type(rawget(_G, "PersistentLogic_SetGameLogic")) == "function" then
        PersistentLogic_SetGameLogic()
      end
    ''');
    log('debug start: previous season from $save');
  }
}
