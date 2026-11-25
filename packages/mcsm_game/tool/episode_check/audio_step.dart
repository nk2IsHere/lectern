part of 'check.dart';

extension _AudioStep on EpisodeCheck {
  // --- audio: banks and the events the episode plays ---
  void _audioStep() {
    say('audio: banks and events');
    // The banks the game loads: every mounted *.soundeventbankmap's lists
    // (_Project, Menu, Minecraft10<n>; mbLoadAllBanksGlobally) and the
    // scenes' "Scene Audio Event Banks".
    final sliced = <String>{
      if (Directory('$slice/audio/banks').existsSync())
        for (final d in Directory('$slice/audio/banks').listSync())
          if (d is Directory) d.uri.pathSegments.reversed.skip(1).first,
    };
    final wanted = <String, String>{};
    final maps = Directory('$slice/json/soundeventbankmap');
    if (maps.existsSync()) {
      for (final f in maps.listSync().whereType<File>()) {
        final root = (readJson(f.path) as Map)['root'] as Map;
        for (final e in ((root['mBankMap'] as Map)[r'$map'] as List)) {
          for (final b in (e as List)[1] as List) {
            if (!'$b'.endsWith('.strings')) {
              wanted['$b'] = f.uri.pathSegments.last.replaceAll('.json', '');
            }
          }
        }
      }
    }
    final sceneBanks = RegExp(r'"name": "([^"]+)\.bank"');
    final scenesDir = Directory('$slice/json/scene');
    if (scenesDir.existsSync()) {
      for (final f in scenesDir.listSync().whereType<File>()) {
        for (final m in sceneBanks.allMatches(f.readAsStringSync())) {
          wanted.putIfAbsent(m[1]!, () => f.uri.pathSegments.last);
        }
      }
    }
    // Every event a sliced bank defines.
    final defined = <String>{};
    for (final b in sliced) {
      final f = File('$slice/audio/banks/$b/bank.json');
      if (!f.existsSync()) continue;
      for (final e in ((readJson(f.path) as Map)['events'] as List? ?? [])) {
        defined.add('${(e as Map)['path']}'.toLowerCase());
      }
    }
    // Every event the slice names: chore sound events (manifest
    // references), and any Symbol in the typed JSON (chores, props,
    // scenes, dialogs) or event path in the scripts that the strings bank
    // maps to an event.
    final symbolsFile = File('$slice/audio/event_symbols.json');
    final eventOf = symbolsFile.existsSync()
        ? (jsonDecode(symbolsFile.readAsStringSync()) as Map).map(
            (k, v) => MapEntry('$k'.toLowerCase(), '$v'),
          )
        : const <String, String>{};
    final used = <String, Set<String>>{};
    void use(String path, String from) {
      if (!path.startsWith('event:/')) return;
      used.putIfAbsent(path, () => {}).add(from);
    }

    for (final r in (manifest['references'] as List).cast<Map>()) {
      if (r['event'] case final String e) use(e, '${r['from']}');
    }
    final sym = RegExp(r'"\$sym": "([0-9a-f]{16})"');
    final jsonDir = Directory('$slice/json');
    if (jsonDir.existsSync() && eventOf.isNotEmpty) {
      for (final f in jsonDir.listSync(recursive: true).whereType<File>()) {
        final text = f.readAsStringSync();
        for (final m in sym.allMatches(text)) {
          if (eventOf[m[1]!] case final e?) use(e, f.uri.pathSegments.last);
        }
      }
    }
    final lit = RegExp(r'event:/[^"\\]+');
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        for (final m in lit.allMatches(f.readAsStringSync())) {
          use(m[0]!, f.uri.pathSegments.last);
        }
      }
    }
    final unplayable = {
      for (final MapEntry(key: e, value: from) in used.entries)
        if (!defined.contains(e.toLowerCase())) e: (from.toList()..sort()),
    };
    // By the folder the event lives in (event:/105/105 SFX/…): one line per
    // missing bank's worth, not per event.
    final byFolder = <String, int>{};
    for (final e in unplayable.keys) {
      final parts = e.substring('event:/'.length).split('/');
      final k = parts.length > 2 ? parts.take(2).join('/') : parts.first;
      byFolder.update(k, (n) => n + 1, ifAbsent: () => 1);
    }
    final missingBanks = [
      for (final b in wanted.keys)
        if (!sliced.any((s) => s.toLowerCase() == b.toLowerCase())) b,
    ]..sort();
    report['audio'] = {
      'banks': (sliced.toList()..sort()),
      'wanted': wanted,
      'missingBanks': missingBanks,
      'eventsNamed': used.length,
      'eventsDefined': defined.length,
      'unplayable': unplayable,
      'unplayableByFolder': byFolder,
    };
    // Another episode's bank or events (`101 Music`, `event:/101/…`,
    // `event:/Music/101/…`): named by a recap copy, a shared chore or the
    // credits scene, but that episode's sets aren't mounted, so the game
    // can't load them either: To check, not broken.
    int? episodeOf(String s) => int.tryParse(
      RegExp(r'^(?:Music/)?(\d{3})\b').firstMatch(s)?.group(1) ?? '',
    );
    bool other(String s) => switch (episodeOf(s)) {
      final int e => e != number,
      null => false,
    };
    for (final b in missingBanks) {
      (other(b) ? check : broken).add(
        'bank $b (${wanted[b]}) is not in the slice'
        '${other(b) ? ' (another episode\'s, not mounted)' : ''}',
      );
    }
    // An event of a shared folder (event:/Music/…, event:/Common/…) that
    // only another episode's numbered bank defines (Ep106's next-time-on
    // names mus_fourHeroesC, which only 104/105 Music define): the
    // episode's bank maps don't mount that bank, so FMOD can't find the
    // event in the shipped game either. Looked up in the other episodes'
    // slices (their banks' events.json).
    final elsewhere = <String, String>{};
    // The season's episodes: the game folder's overlays on it, else the
    // season's slice folders.
    final game = Directory(gameDir());
    final slicesRoot = game.existsSync()
        ? game
        : Directory(convertedSlicesDir(season));
    if (slicesRoot.existsSync()) {
      for (final ep in slicesRoot.listSync().whereType<Directory>()) {
        if (identical(slicesRoot, game) &&
            SliceOverlays.of(ep.path).base?.endsWith('/$season') != true) {
          continue;
        }
        final name = ep.uri.pathSegments.reversed.skip(1).first;
        if (!RegExp(r'^ep\d{3}$').hasMatch(name) || name == 'ep$number') {
          continue;
        }
        for (final b in sliceListing(
          ep.path,
          'audio/banks',
        ).whereType<Directory>()) {
          final bank = b.uri.pathSegments.reversed.skip(1).first;
          if (!other(bank)) continue;
          final f = File('${b.path}/events.json');
          if (!f.existsSync()) continue;
          for (final e
              in ((readJson(f.path) as Map)['events'] as List? ?? [])) {
            elsewhere.putIfAbsent(
              '${(e as Map)['path']}'.toLowerCase(),
              () => bank,
            );
          }
        }
      }
    }
    for (final MapEntry(:key, :value) in byFolder.entries) {
      final events = [
        for (final e in unplayable.keys)
          if (e.contains('/$key/') || e.startsWith('event:/$key')) e,
      ];
      final banksOf = {for (final e in events) ?elsewhere[e.toLowerCase()]};
      final onlyElsewhere = events.every(
        (e) => elsewhere.containsKey(e.toLowerCase()),
      );
      (other(key) || onlyElsewhere ? check : broken).add(
        '$value events under event:/$key are named but no sliced bank '
        'defines them (e.g. ${events.first})'
        '${onlyElsewhere && !other(key) ? ' — defined only in ${(banksOf.toList()..sort()).join(', ')}, which this episode doesn\'t mount' : ''}',
      );
    }
  }
}
