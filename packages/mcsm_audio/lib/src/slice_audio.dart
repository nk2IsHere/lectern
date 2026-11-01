import 'dart:convert';
import 'dart:io';

import 'events/model.dart';
import 'events/player.dart';
import 'mixer/graph.dart';

/// A slice's converted audio (`<slice>/audio/`): its banks, the strings
/// bank's names (GUID → path), and the Master Bank mixer.
class SliceAudio {
  SliceAudio.load(String slice) : dir = '$slice/audio' {
    names = (jsonDecode(File('$dir/events.json').readAsStringSync()) as Map)
        .cast<String, String>();
    final sym = File('$dir/event_symbols.json');
    symbols = sym.existsSync()
        ? (jsonDecode(sym.readAsStringSync()) as Map).cast<String, String>()
        : const {};
    banks = [
      for (final d in Directory(
        '$dir/banks',
      ).listSync()..sort((a, b) => a.path.compareTo(b.path)))
        if (d is Directory && File('${d.path}/events.json').existsSync())
          EventBank.load(d.path),
    ];
    addLowLevelVoice(banks, [
      for (final MapEntry(:key, :value) in names.entries)
        if (value == 'bus:/Voice') key,
    ].firstOrNull);
  }

  final String dir;
  late final Map<String, String> names;

  /// SoundEventName Symbols → event paths (`event_symbols.json`).
  late final Map<String, String> symbols;
  late final List<EventBank> banks;

  /// The bank holding the game's mixer: the one with buses.
  EventBank? get mixerBank => banks
      .where((b) => (b.mixer?['buses'] as List?)?.isNotEmpty ?? false)
      .firstOrNull;

  /// A fresh mixer with every bank's snapshots.
  MixerGraph mixer({void Function(String)? log}) {
    final g = MixerGraph.fromJson(
      mixerBank?.mixer ?? const {},
      paths: names,
      log: log,
    );
    for (final b in banks) {
      g.addSnapshots(b.byPath.values);
    }
    return g;
  }

  EventPlayer player(
    SampleLoader loader, {
    int seed = 0,
    void Function(String)? log,
  }) => EventPlayer(banks, loader, seed: seed, log: log);
}
