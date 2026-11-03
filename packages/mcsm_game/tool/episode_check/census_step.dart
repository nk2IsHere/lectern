part of 'check.dart';

extension _CensusStep on EpisodeCheck {
  // --- census: unbound engine names the episode calls ---
  void _censusStep() {
    say('census: unbound names in scripts and dialogs');
    final s = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..initEngine();
    final unbound = {
      for (final e in s.lua.api.coverage().entries)
        if (!e.value.$2) e.key,
    };
    final call = RegExp(r'(?<![.:\w])([A-Za-z_][A-Za-z0-9_]*)\s*\(');
    final sites = <String, Set<String>>{};
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        for (final m in call.allMatches(f.readAsStringSync())) {
          if (unbound.contains(m[1])) {
            sites.putIfAbsent(m[1]!, () => {}).add(name);
          }
        }
      }
    }
    final episode = {
      for (final MapEntry(key: n, value: from) in sites.entries)
        if (from.any(
          (f) =>
              f.endsWith('.flow.json') ||
              sceneScripts.contains(f.toLowerCase()),
        ))
          n: (from.toList()..sort()),
    };
    report['census'] = {
      'unboundReferenced': sites.length,
      'episode': episode,
      'shared': {
        for (final MapEntry(:key, :value) in sites.entries)
          if (!episode.containsKey(key)) key: (value.toList()..sort()),
      },
    };
    for (final MapEntry(key: n, value: from) in episode.entries) {
      check.add('unbound $n called by ${from.join(', ')} (static)');
    }
  }
}
