import 'dart:convert';
import 'dart:io';

import '../events/model.dart';
import '../events/player.dart';
import '../mixer/graph.dart';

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
    final order = _loadOrder(slice);
    int rank(String name) {
      final i = order.indexOf(name.toLowerCase());
      return i < 0 ? order.length : i;
    }

    final dirs = [
      for (final d in Directory('$dir/banks').listSync())
        if (d is Directory && File('${d.path}/events.json').existsSync()) d,
    ];
    String nameOf(Directory d) =>
        d.path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last;
    dirs.sort((a, b) {
      final k = rank(nameOf(a)).compareTo(rank(nameOf(b)));
      return k != 0 ? k : a.path.compareTo(b.path);
    });
    banks = [for (final d in dirs) EventBank.load(d.path)];
    addLowLevelVoice(
      banks,
      [
        for (final MapEntry(:key, :value) in names.entries)
          if (value == 'bus:/Voice') key,
      ].firstOrNull,
    );
  }

  /// The banks in the order GameApp.exe loads them: its `.soundeventbankmap`s
  /// (all loaded globally), `_Project`'s at boot (Master Bank, its strings,
  /// Common, Common Streaming), then `Menu`'s, then the episode's
  /// (`Minecraft10<n>`), each in its listed order; banks no map lists after
  /// them. FMOD 1.06 keeps an event's description from the first loaded bank
  /// that holds it [ORACLE 2026-11-01, the game's FMOD under Wine:
  /// `event:/Music/101/mus_noMoreCreeperslinear`, an empty stub in `107
  /// Music` and the full event in `Common`, plays with Common loaded first
  /// and is silent with 107 Music first], so the port resolves a path to the
  /// first bank in this order. Until fix-ep107b the banks went by folder
  /// name, `107 Music` before `Common`, and Ep107's closing-credits music
  /// played the stub: silence (run 20261101-181456 dump 15). _Project before
  /// Menu is INFERRED (both load before any episode).
  static List<String> _loadOrder(String slice) {
    final d = Directory('$slice/json/soundeventbankmap');
    if (!d.existsSync()) return const [];
    final maps = <(String, List<String>)>[];
    for (final f in d.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last.split('.').first;
      try {
        final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
        final banks = <String>[];
        for (final e in ((root['mBankMap'] as Map)[r'$map'] as List)) {
          for (final b in ((e as List)[1] as List)) {
            banks.add('$b'.toLowerCase());
          }
        }
        maps.add((name, banks));
      } on Object {
        continue;
      }
    }
    int rank(String m) => switch (m.toLowerCase()) {
      '_project' => 0,
      'menu' => 1,
      _ => 2,
    };
    maps.sort((a, b) {
      final k = rank(a.$1).compareTo(rank(b.$1));
      return k != 0 ? k : a.$1.compareTo(b.$1);
    });
    return [for (final (_, banks) in maps) ...banks];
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
