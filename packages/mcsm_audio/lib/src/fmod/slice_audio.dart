import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio/prismarine_audio.dart';

import '../bridge/sound_rules.dart';
import 'bank.dart';
import 'extra_buses.dart';
import 'fmod_model.dart';
import 'player_volume.dart';

/// A slice's converted audio (`<slice>/audio/`): its banks, the strings
/// bank's names (GUID → path), and the Master Bank mixer. The bank folders
/// [extraBanks], of any overlay, load after the slice's banks, and the
/// buses that their events feed join the mixer ([extraBuses]). The events
/// that the player's mods borrow from the banks of other episodes come
/// between ([SliceOverlays.borrows]).
class SliceAudio {
  SliceAudio.load(String slice, {List<String> extraBanks = const []})
    : dir = sliceDiskPath(slice, 'audio') {
    final events =
        sliceGameFile(slice, 'audio/events.json') ??
        (throw FileSystemException('no audio', '$slice/audio/events.json'));
    names = (jsonDecode(events.readAsString()) as Map).cast<String, String>();
    final sym = sliceGameFile(slice, 'audio/event_symbols.json');
    symbols = sym != null
        ? (jsonDecode(sym.readAsString()) as Map).cast<String, String>()
        : const {};
    banks = [for (final d in _bankDirs(slice)) EventBank.load(d)];
    addLowLevelVoice(
      banks,
      [
        for (final MapEntry(:key, :value) in names.entries)
          if (value == 'bus:/Voice') key,
      ].firstOrNull,
    );
    final borrowed = borrowedBanks(slice);
    this.extraBanks = [...borrowed.keys, ...extraBanks];
    banks.addAll([
      for (final MapEntry(:key, :value) in borrowed.entries)
        EventBank.load(key, name: _extraName(key), only: value),
    ]);
    final extra = [
      for (final d in extraBanks) EventBank.load(d, name: _extraName(d)),
    ];
    banks.addAll(extra);
    // A joined bus whose path the slice's mixer already has stays nameless:
    // the mixer finds buses by path for the game's bus volumes and
    // snapshots, and the last bus of a path wins there, so S2's `bus:/Voice`
    // would take over S1's.
    final own = {...names.values};
    for (final b in extraBuses(mixerBank?.mixer, extra)) {
      _joined.add(b);
      if (b['path'] case final String path when !own.contains(path)) {
        names[b['guid']! as String] = path;
      }
    }
  }

  // alloc-cold: once per load of the slice's audio.
  /// The bank folders that the player's mods borrow events from, with the
  /// paths of the events. A bank that the game folder lacks is left out.
  static Map<String, Set<String>> borrowedBanks(String slice) {
    final out = <String, Set<String>>{};
    for (final (b, dirs) in SliceOverlays.of(slice).borrows) {
      if (b.bank == null) continue;
      final rel = 'audio/banks/${b.bank}';
      for (final d in dirs) {
        if (overlayGameFile(d, '$rel/events.json') == null) continue;
        (out['$d/$rel'] ??= {}).addAll(b.events);
        break;
      }
    }
    return out;
  }

  /// The name of the extra bank [dir], its overlay's and its own for a
  /// bank of an overlay's `audio/banks/`. Its waveforms' keys then differ
  /// from those of the slice's bank of the same name.
  static String _extraName(String dir) {
    final s = dir.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).toList();
    final n = s.length;
    return n >= 4 && s[n - 3] == 'audio' && s[n - 2] == 'banks'
        ? '${s[n - 4]} ${s[n - 1]}'
        : dir;
  }

  /// [slice]'s bank folders in load order, as paths in their overlays'
  /// folders.
  static List<String> _bankDirs(String slice) {
    final order = _loadOrder(slice);
    int rank(String name) {
      final i = order.indexOf(name.toLowerCase());
      return i < 0 ? order.length : i;
    }

    final dirs = [
      for (final e in sliceEntries(slice, 'audio/banks'))
        if (e.file == null)
          if (sliceDiskPath(slice, e.rel) case final d
              when diskGameFile('$d/events.json') != null)
            d,
    ];
    String nameOf(String d) =>
        d.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last;
    dirs.sort((a, b) {
      final k = rank(nameOf(a)).compareTo(rank(nameOf(b)));
      return k != 0 ? k : a.compareTo(b);
    });
    return dirs;
  }

  /// The buses that the extra banks' events feed, added to the mixer.
  final _joined = <Json>[];

  /// The banks in the order GameApp.exe loads them: its `.soundeventbankmap`s
  /// (all loaded globally), `_Project`'s at boot (Master Bank, its strings,
  /// Common, Common Streaming), then `Menu`'s, then the episode's
  /// (`Minecraft10<n>`), each in its listed order; banks no map lists after
  /// them. FMOD 1.06 keeps an event's description from the first loaded bank
  /// that holds it, so a path resolves to the first bank in this order (see
  /// formats/telltale/audio.md, "Bank maps and load order"). _Project before
  /// Menu is [INF] (both load before any episode).
  static List<String> _loadOrder(String slice) {
    final maps = <(String, List<String>)>[];
    for (final f in sliceFiles(slice, 'json/soundeventbankmap')) {
      final name = f.baseName.split('.').first;
      try {
        final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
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

  /// The bank folders loaded after the slice's, those of the borrowed events
  /// and those that [load] got.
  late final List<String> extraBanks;
  late final Map<String, String> names;

  /// SoundEventName Symbols → event paths (`event_symbols.json`).
  late final Map<String, String> symbols;
  late final List<EventBank> banks;

  /// The bank holding the game's mixer: the one with buses.
  EventBank? get mixerBank => banks
      .where((b) => (b.mixer?['buses'] as List?)?.isNotEmpty ?? false)
      .firstOrNull;

  /// The Master Bank's mixer.
  MixerDef mixerDef({void Function(String)? problem}) {
    final m = mixerBank;
    return FmodModel(
      bank: m?.name ?? '',
      dir: m?.dir,
      v109: m?.fmod109 ?? false,
      problem: problem,
    ).mixer(_withJoined(m?.mixer), names);
  }

  Json _withJoined(Json? mixer) => _joined.isEmpty
      ? mixer ?? const {}
      : {
          ...?mixer,
          'buses': [...?(mixer?['buses'] as List?), ..._joined],
        };

  /// The snapshots by path, the first bank in load order holding each.
  Map<String, EventDef> get snapshots => {
    for (final MapEntry(:key, :value) in events.entries)
      if (value.isMixState) key: value,
  };

  /// The model for the native mixer.
  Uint8List blob() => projectBlob(
    events: events,
    mixStates: snapshots,
    mixer: mixerDef(),
    defaultBus: fmodRootBus,
  );

  /// A fresh mixer with every bank's snapshots.
  MixerGraph mixer({void Function(String)? log}) {
    final found = <String>[];
    final g = MixerGraph(mixerDef(problem: found.add), log: log);
    found.forEach(g.problem);
    for (final b in banks) {
      g.addMixStates(b.byPath.values);
    }
    g.addMixStates(_playerVolumes.values);
    return g;
  }

  /// Event [path]'s record as exported, from the first bank in load order
  /// that holds it.
  Map<String, Object?>? eventJson(String path) {
    for (final b in banks) {
      if (b.jsonByPath[path] case final j?) return j;
    }
    return null;
  }

  /// The events by path, the first bank in load order holding each, and
  /// the mix states of the player's volumes.
  late final Map<String, EventDef> events = {
    ...eventsOf(banks),
    ..._playerVolumes,
  };

  late final _playerVolumes = playerVolumeStates(mixerDef());

  EventPlayer player(
    SampleLoader loader, {
    int seed = 0,
    void Function(String)? log,
  }) => EventPlayer(
    events,
    loader,
    seed: seed,
    log: log,
    defaultBus: fmodRootBus,
  );

  /// The Dart engine over this slice with Telltale's sound rules, its mixer
  /// made by [mixer].
  AudioEngine engine(
    SampleLoader samples, {
    SoundLoader? voices,
    int seed = 0,
    void Function(String)? log,
    MixerGraph? mixer,
  }) => AudioEngine(
    events,
    mixer ?? this.mixer(log: log),
    samples,
    sounds: voices,
    seed: seed,
    log: log,
    rules: telltaleRules,
    defaultBus: fmodRootBus,
  );
}

/// A mixer over the Master Bank record [mixer] (events.json `mixer`), with
/// the strings bank's [paths]; [fmod109] for an FMOD 1.09 bank (S2).
MixerGraph fmodMixerGraph(
  Map<String, Object?> mixer, {
  required Map<String, String> paths,
  bool fmod109 = false,
  void Function(String)? log,
}) => MixerGraph(
  FmodModel(bank: '', v109: fmod109, problem: log).mixer(mixer, paths),
  log: log,
);

/// The Dart engine over [banks] with Telltale's sound rules.
AudioEngine fmodEngine(
  List<EventBank> banks,
  MixerGraph mixer,
  SampleLoader samples, {
  SoundLoader? voices,
  int seed = 0,
  void Function(String)? log,
}) => AudioEngine(
  eventsOf(banks),
  mixer,
  samples,
  sounds: voices,
  seed: seed,
  log: log,
  rules: telltaleRules,
  defaultBus: fmodRootBus,
);
