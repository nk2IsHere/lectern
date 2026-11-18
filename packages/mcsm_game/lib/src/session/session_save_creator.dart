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
  /// A later episode than the slot's is Menu_Episodes_Start's skipped
  /// case: its "randomize choices" popup confirmed, "Randomized Choices"
  /// and `SaveLoad_SkipToEpisode` copy each skipped episode's
  /// `generatedLog<nnn>A/B` choices into the slot (Menu_Episodes.lua,
  /// SaveLoad.lua).
  ///
  /// [choices] is `[<nn>|startnow][A|B]`: `<nn>` copies
  /// `exampleGameSave<nn>.estore` as the creator's questions end in it
  /// (their own events left out), else Start Now's save; `A` or `B` sets
  /// the slot's Generated Choices ID for the skipped episodes, else
  /// SkipToEpisode draws it. Returns what was used in the same form, for
  /// a replay.
  String _saveCreatorStart(String episodeSet, String choices) {
    final n = episodeNumber(episodeSet);
    final startNow = season.need(season.newGameSave, 'the new game save');
    final m = RegExp(
      r'^(startnow|\d+)?([ab])?$',
    ).firstMatch(choices.toLowerCase());
    final picked = int.tryParse(m?[1] ?? '');
    final playset = switch (m?[2]) {
      'a' => 1,
      'b' => 2,
      _ => 0,
    };
    final number = picked ?? startNow;
    final save = 'exampleGameSave${number.toString().padLeft(2, '0')}.estore';
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    final r = lua.sm.doString('''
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
      -- Menu_Episodes_Start(n, true): CheckSkipped, then the popup's
      -- confirm, Menu_Episodes_Start(n, false, true). The menu runs
      -- SkipToEpisode in a thread; its frame waits change nothing here.
      local skipped = false
      if n > 1 then
        local saveEp = SaveLoad_GetEpisode()
        if saveEp then
          local last = SaveLoad_LastEpisodeFinished()
          if last then
            skipped = n > last + 1
          else
            skipped = n > saveEp
          end
        end
      end
      if skipped then
        if $playset > 0 then
          SaveLoad_SetSlotValue("Generated Choices ID", $playset)
        end
        CreateEventLogEvent("Randomized Choices", n, true)
        local wait = WaitForNextFrame
        WaitForNextFrame = function() end
        SaveLoad_SkipToEpisode(n)
        WaitForNextFrame = wait
      end
      if IsLicensed() then
        SaveLoad_SetEpisode(n)
      end
      local slot = SaveLoad_GetSlot()
      EventLog_Start(slot)
      EventLog_SetNonPurgable(slot, true)
      CreateEventLogEvent("Begin Episode", n, true)
      EventLog_Save()
      return skipped and tostring(SaveLoad_GetSlotValue("Generated Choices ID")) or ""
    ''');
    final id = double.tryParse(r.isEmpty ? '' : r[0])?.toInt() ?? 0;
    final set = id == 1
        ? 'A'
        : id == 2
        ? 'B'
        : '';
    log(
      'episode start: $episodeSet, previous season from $save'
      '${set.isEmpty ? '' : ', skipped episodes from set $set'}',
    );
    return '${picked == null ? 'startnow' : '$number'}$set';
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
