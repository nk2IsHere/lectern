part of 'check.dart';

extension _BootStep on EpisodeCheck {
  // --- boot: the set config, the recap, the choice hand-over ---
  void _bootStep() {
    say('boot: config, recap, choice hand-over');
    final config = readJsonOr('$slice/json/prop/$set.prop.json') as Map?;
    final local = <String, Object?>{
      for (final p in ((config?['root'] as Map?)?['props'] as List? ?? []))
        keyName((p as Map)['key']): p['value'],
    };
    final first = local['Episode - First Script'];
    final recap = [
      for (final s in scenes3d)
        if (s.toLowerCase().startsWith('adv_previouslyon')) s,
    ];
    // The shipped choice logs episode n reads (slice_choice_logs.dart).
    final estores = {
      if (Directory('$slice/estores').existsSync())
        for (final f in Directory('$slice/estores').listSync())
          f.uri.pathSegments.last.toLowerCase(),
    };
    final wantLogs = [
      for (var i = 1; i < number % 100; i++)
        for (final x in ['A', 'B'])
          'generatedLog${number - number % 100 + i}$x',
    ];
    final missingLogs = [
      for (final l in wantLogs)
        if (!estores.contains('${l.toLowerCase()}.estore.json')) l,
    ];
    // persistent.prop: per episode set ("String Value"), the logic keys
    // ("Logic Keys") PersistentLogic sets from the choice logs, for every
    // set up to this episode (PersistentLogic.lua's own walk, so the keys
    // come back by the names the Lua knows).
    final luaNames = <BigInt, String>{};
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        for (final m in RegExp(
          r'\\?"(Episode \d+ - [^"\\]+)\\?"',
        ).allMatches(f.readAsStringSync())) {
          luaNames[BigInt.from(symbolOfLua(m[1]!)).toUnsigned(64)] = m[1]!;
        }
      }
    }
    // The earlier episodes' slices name their own keys.
    for (var i = 1; i < number % 100; i++) {
      final f = File(
        '${convertedSlice('ep${number - number % 100 + i}', season: season)}'
        '/symbols.json',
      );
      if (!f.existsSync()) continue;
      for (final MapEntry(:key, :value)
          in (jsonDecode(f.readAsStringSync()) as Map).entries) {
        final crc = BigInt.tryParse('$key', radix: 16);
        if (crc != null) luaNames.putIfAbsent(crc, () => '$value');
      }
    }
    final keys = <String, List<String>>{};
    final values = <String, Map<String, String>>{};
    final sets = <String, String?>{};
    if (number % 100 > 1) {
      for (final choices in ['A', 'B']) {
        final log = <String>[];
        final s = GameSession(slice, log: log.add, timeSeed: fixedTimeSeed);
        sets[choices] = s.bootEpisode(set, choices: choices);
        s.controls.focused = true;
        // Past the first script's PersistentLogic_SetGameLogic.
        while (s.runtime.time < 5) {
          s.tick(1 / 30);
        }
        final r = s.lua.sm.doString(r'''
          local out = {}
          for _, key in ipairs(PropertyGetKeys("persistent.prop") or {}) do
            local ps = PropertyGet("persistent.prop", key)
            if PropertyExists(ps, "String Value")
                and SubProject_GetEpisodeNumber(PropertyGet(ps, "String Value"))
                  <= SubProject_GetEpisodeNumber()
                and PropertyExists(ps, "Logic Keys") then
              local lk = PropertyGet(ps, "Logic Keys")
              for _, k in ipairs(PropertyGetKeys(lk) or {}) do
                table.insert(out, PropertyGet(ps, "String Value") .. "\1"
                  .. tostring(k) .. "\1" .. tostring(LogicGet(k)))
              end
            end
          end
          return table.concat(out, "\2")
        ''');
        final text = r.isEmpty ? '' : r.first.toString();
        // Symbols the Lua can't name: by the slice's symbols and the
        // strings the scripts and dialogs hold ("Episode 104 - Took Cake").
        String named(String k) {
          final m = RegExp(r'^symbol: "(\d+)"$').firstMatch(k);
          if (m == null) return k;
          final crc = BigInt.parse(m[1]!).toUnsigned(64);
          return luaNames[crc] ??
              symbols[crc.toRadixString(16).padLeft(16, '0')] ??
              k;
        }

        for (final row in text.split('\u0002')) {
          final f = row.split('\u0001');
          if (f.length != 3) continue;
          final k = named(f[1]);
          final owned = keys.putIfAbsent(f[0], () => []);
          if (!owned.contains(k)) owned.add(k);
          values.putIfAbsent(k, () => {})[choices] = f[2];
        }
        for (final l in log.where((l) => l.startsWith('ScriptError'))) {
          broken.add('boot ($choices): $l');
        }
      }
    }
    report['boot'] = {
      'config': {
        for (final MapEntry(:key, :value) in local.entries) key: '$value',
      },
      'firstScript': first,
      'recapCopies': recap,
      'choiceLogs': {'want': wantLogs, 'missing': missingLogs},
      'persistentKeys': keys,
      'choiceSets': sets,
      'values': values,
    };
    if (config == null) broken.add('no $set.prop in the slice');
    if (first == 'PreviouslyOn' && recap.isEmpty) {
      broken.add('first script PreviouslyOn but no adv_previouslyOn* scene');
    }
    for (final r in recap) {
      final fs = (manifest['scenes'] as List).cast<Map>().firstWhere(
        (s) => s['name'] == r,
      )['fscene'];
      if (fs == null || !File('$slice/$fs').existsSync()) {
        broken.add('recap copy $r has no .fscene');
      }
    }
    for (final l in missingLogs) {
      broken.add('choice log $l missing from estores/');
    }
    for (final MapEntry(key: k, value: v) in values.entries) {
      for (final MapEntry(key: c, value: x) in v.entries) {
        if (x == 'nil' || x == '?') {
          broken.add('hand-over: "$k" is $x after choice set $c');
        }
      }
    }
  }
}
