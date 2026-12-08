part of 'session.dart';

/// Season 2's new game as its menus start one (docs/formats/s2/new-game.md):
/// Play (`Menu_Main_Episodes`) opens the save file creator, which copies the
/// previous season's choices into the slot's event log, then Episode
/// Select's Start begins the episode.
extension GameSessionSaveCreator on GameSession {
  /// The menu's steps between Play and the episode's reset, in a system
  /// script state (docs/formats/s2/new-game.md): Start Now with the
  /// Player Choice, then Episode Select's `Start <n>`, whose
  /// skipped-episode case copies `generatedLog<nnn>A/B` into the slot.
  /// [choices] is `[<nn>|startnow|save][A|B]`: `<nn>` copies
  /// `exampleGameSave<nn>.estore` (the creator's questions' outcome), else
  /// Start Now's save; `A` or `B` sets the Generated Choices ID, else
  /// SkipToEpisode draws it. With `save` a slot that holds the previous
  /// season's data skips the creator, as Play does. `import:<n>:<store>`
  /// imports the previous season's save slot `<n>` of the user store
  /// folder `<store>` ([_saveCreatorImport]). [jesse] is the character
  /// select's pick, else the slot's own. Returns what was used.
  String _saveCreatorStart(String episodeSet, String choices, int? jesse) {
    if (choices.startsWith('import:')) {
      return _saveCreatorImport(episodeSet, choices, jesse);
    }
    final n = episodeNumber(episodeSet);
    final startNow = season.need(season.newGameSave, 'the new game save');
    // The creator logs the number of the save that it copies.
    final startNumber = int.parse(
      RegExp(r'(\d+)\.estore$').firstMatch(startNow)![1]!,
    );
    final m = RegExp(
      r'^(startnow|save|\d+)?([ab])?$',
    ).firstMatch(choices.toLowerCase());
    final own = m?[1] == 'save';
    final picked = int.tryParse(m?[1] ?? '');
    final playset = switch (m?[2]) {
      'a' => 1,
      'b' => 2,
      _ => 0,
    };
    final number = picked ?? startNumber;
    // A pick of the creator's list is its `exampleGameSave%02d`
    // (Menu_SaveFileCreator.lua).
    final save = picked == null
        ? startNow
        : 'exampleGameSave${picked.toString().padLeft(2, '0')}.estore';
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
      -- Play opens the creator only for a slot without the previous
      -- season's data (Menu_Main_Episodes).
      local own = $own and SaveFileImporter_SlotContainsPreviousGameData(SaveLoad_GetSlot())
      if not own then
        CreateEventLogEvent("Save File Creator Button Executed", "label_startNow", true)
        PlayerChoice_Set(${jesse ?? 'PlayerChoice_Get()'})
        if ${picked == null} then
          SaveFileImporter_SavePreviousGameDataToSlot(save)
          CreateEventLogEvent("Save File Start Story", number, true)
        else
          SaveFileImporter_SavePreviousGameDataToSlot(save, save)
          CreateEventLogEvent("Save File Creator Success", "Customize", true)
        end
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
      return skipped and tostring(SaveLoad_GetSlotValue("Generated Choices ID")) or "", tostring(own)
    ''');
    final id = double.tryParse(r.isEmpty ? '' : r[0])?.toInt() ?? 0;
    final fromSlot = r.length > 1 && r[1] == 'true';
    final set = id == 1
        ? 'A'
        : id == 2
        ? 'B'
        : '';
    log(
      'episode start: $episodeSet, previous season from '
      '${fromSlot ? "the slot's own log" : save}'
      '${set.isEmpty ? '' : ', skipped episodes from set $set'}',
    );
    return '${fromSlot
        ? 'save'
        : picked == null
        ? 'startnow'
        : '$number'}$set';
  }

  /// The creator's Import of the previous season's local save slot, then
  /// Episode Select's `Start <n>` as [_saveCreatorStart] runs it
  /// (SaveFileImporter_ImportPreviousGameSaveData, which copies the slot's
  /// log `_saveslot<n>_id.estore` as "Local Save"). A slot without a log
  /// leaves the new slot without previous data, as the game's failed
  /// import.
  String _saveCreatorImport(String episodeSet, String choices, int? jesse) {
    final m = RegExp(r'^import:(\d+):(.+)$').firstMatch(choices);
    if (m == null) {
      throw ArgumentError('choices "$choices": the form is import:<n>:<store>');
    }
    final file = '_saveslot${m[1]}_id.estore';
    final source = File('${m[2]}/estores/$file.json');
    const name = 'previous_game_local_save.estore';
    final n = episodeNumber(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    if (source.existsSync()) {
      events.addStore(
        name,
        events.loadStore(
          jsonDecode(source.readAsStringSync()) as Map,
          origin: 'import:$file',
        ),
      );
    }
    final r = lua.sm.doString('''
      require("SaveLoad.lua")
      require("PlayerChoice.lua")
      require("SaveFileImporter.lua")
      require("Subtitle.lua")
      Subtitle_SetDefaultValue()
      PlayerChoice_Set(${jesse ?? 'PlayerChoice_Get()'})
      local imported = ResourceExists("$name") and SaveFileImporter_SavePreviousGameDataToSlot("$name", "Local Save") or false
      CreateEventLogEvent("Episodes Menu Player Command", "Start $n", true)
      local slot = SaveLoad_GetSlot()
      EventLog_Start(slot)
      EventLog_SetNonPurgable(slot, true)
      CreateEventLogEvent("Begin Episode", $n, true)
      EventLog_Save()
      return tostring(imported)
    ''');
    events.forgetStore(name);
    final imported = r.isNotEmpty && r[0] == 'true';
    log(
      'episode start: $episodeSet, previous season '
      '${imported ? 'from ${source.path}' : 'missing: ${source.path} has no choices'}',
    );
    return choices;
  }

  /// A debug start's previous season (docs/formats/s2/new-game.md "A debug
  /// start"): the slot holds a new game's, the save file creator's Start
  /// Now copy of `exampleGameSave<nn>`, and its choices go into the logic
  /// before the button's command, as the episode's first script's
  /// `PersistentLogic_SetGameLogic` does in a new game. [ORACLE2 ep201
  /// Order Hall Treasure Room: the slot's "Previous Game Data Begin" is
  /// exampleGameSave39.estore, "Episode 103 - Chose Magnus" true]
  void _debugPreviousSeasonSave() {
    final save = season.need(season.newGameSave, 'the new game save');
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
