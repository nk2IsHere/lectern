import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio/prismarine_audio.dart';

import 'fmod_model.dart';

/// One bank's `events.json` (fmod_bank `resolveEvents`) as the engine's
/// model, with its directory for waveform files.
class EventBank {
  EventBank.fromJson(
    Json json, {
    required this.name,
    this.dir,
    this.formatVersion = 0x3F,
    void Function(String message)? problem,
  }) : mixer = (json['mixer'] as Map?)?.cast<String, Object?>(),
       fmod = FmodModel(
         bank: name,
         dir: dir,
         v109: formatVersion >= fmod109Version,
         problem: problem,
       ) {
    for (final e in (json['events'] as List? ?? const []).cast<Map>()) {
      final j = e.cast<String, Object?>();
      final d = fmod.event(j);
      byGuid[d.guid] = d;
      if (d.path != null) {
        byPath[d.path!] = d;
        jsonByPath[d.path!] = j;
      }
    }
  }

  /// Loads `<dir>/events.json`, and the bank's format version from
  /// `<dir>/bank.json` when there is one. The bank's [name] is its
  /// folder's by default.
  factory EventBank.load(
    String dir, {
    String? name,
    void Function(String)? problem,
  }) {
    final events =
        diskGameFile('$dir/events.json') ??
        (throw FileSystemException('no bank', '$dir/events.json'));
    final json = jsonDecode(events.readAsString()) as Json;
    return EventBank.fromJson(
      json,
      name: name ?? dir.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last,
      dir: dir,
      formatVersion: formatVersionOf(dir),
      problem: problem,
    );
  }

  /// The format version of the bank in [dir], from its `bank.json`, or
  /// 0x3F when it has none.
  static int formatVersionOf(String dir) {
    if (diskGameFile('$dir/bank.json') case final info?) {
      final v = (jsonDecode(info.readAsString()) as Json)['formatVersion'];
      if (v is List && v.isNotEmpty) return (v.first as num).toInt();
    }
    return 0x3F;
  }

  /// The bank's FileVersion: 0x3F for S1's FMOD 1.06 banks, 0x58 for S2's
  /// 1.09 ones (formats/telltale/fmod-bank.md).
  final int formatVersion;
  final String name;

  /// The mixer graph (buses, VCAs, sidechains) this bank defines; the
  /// Master Bank's is the game's mixer.
  final Json? mixer;

  /// The bank's directory (waveform `file`s are relative to it).
  final String? dir;

  /// The bank's reader into the model.
  final FmodModel fmod;
  final byPath = <String, EventDef>{};
  final byGuid = <String, EventDef>{};

  /// The records of the events by path, as exported.
  final jsonByPath = <String, Json>{};

  bool get fmod109 => formatVersion >= fmod109Version;
}

/// The events of [banks] by path. FMOD keeps the first loaded bank's
/// description of an event.
Map<String, EventDef> eventsOf(List<EventBank> banks) {
  final out = <String, EventDef>{};
  for (final b in banks) {
    for (final MapEntry(:key, :value) in b.byPath.entries) {
      out.putIfAbsent(key, () => value);
    }
  }
  return out;
}

/// The event a LanguageRes plays when its speaker has no `Voice Speaker -
/// Dialog Event` (nor a 3D one in use). GameApp.exe then plays the line's sound
/// as a low-level 2D FMOD channel in the channel group of `bus:/Voice` (see
/// formats/telltale/sound-runtime.md, "Empty Dialog Event: a low-level
/// channel"). The port plays it as this synthetic event:
/// `event:/Langs/Character 2D`'s programmer instrument on its LangRes Trigger
/// sheet, with no effects, sends or parameters of its own, its input bus
/// feeding `bus:/Voice` (not `bus:/Voice/Langs`), so the line is mixed as the
/// low-level channel is: mono upmixed at √½ a side, the channel volume as the
/// fader, then bus:/Voice and on.
const lowLevelVoicePath = 'event:/~low-level/Voice';

/// Adds the [lowLevelVoicePath] event to the bank holding `event:/Langs/
/// Character 2D`, its input bus feeding the bus [voiceBus] (`bus:/Voice`'s
/// GUID). Does nothing when either is missing.
void addLowLevelVoice(List<EventBank> banks, String? voiceBus) {
  if (voiceBus == null) return;
  for (final b in banks) {
    final c2d = b.jsonByPath['event:/Langs/Character 2D'];
    if (c2d == null || b.byPath.containsKey(lowLevelVoicePath)) continue;
    final c = jsonDecode(jsonEncode(c2d)) as Json;
    List<Json> list(Object? v) => [
      for (final e in (v as List?) ?? const [])
        (e as Map).cast<String, Object?>(),
    ];
    const ibus = 'f1000000-0000-4000-8000-00000000107b';
    const master = 'f2000000-0000-4000-8000-00000000107b';
    final tracks = list(c['tracks']);
    // The instrument's track (Character 2D's carries its 2D panner) without
    // effects; with no track, the master.
    final track = tracks.isEmpty
        ? master
        : 'f3000000-0000-4000-8000-00000000107b';
    final lang = [
      for (final p in list(c['parameters']))
        if (p['name'] == 'LangRes Trigger')
          {
            ...p,
            'instruments': [
              for (final i in list(p['instruments']))
                {
                  ...i,
                  'instrument': {
                    ...(i['instrument']! as Map).cast<String, Object?>(),
                    'output': {
                      ...((i['instrument']! as Map)['output'] as Map)
                          .cast<String, Object?>(),
                      'bus': track,
                    },
                  },
                },
            ],
          },
    ];
    Json bus(Object? from, String guid, Json more) => {
      ...(from! as Map).cast<String, Object?>(),
      'guid': guid,
      'effects': const <Object?>[],
      'sends': const <Object?>[],
      'properties': const <Object?>[],
      ...more,
    };
    final j = <String, Object?>{
      ...c,
      'guid': 'f0000000-0000-4000-8000-00000000107b',
      'path': lowLevelVoicePath,
      'userProperties': const <Object?>[],
      'inputBus': bus(c['inputBus'], ibus, {
        'output': voiceBus,
        'outputPath': 'bus:/Voice',
      }),
      'masterTrack': bus(c['masterTrack'], master, {}),
      'tracks': [
        if (tracks.isNotEmpty) bus(tracks.first, track, {'output': master}),
      ],
      'returns': const <Object?>[],
      'properties': const <Object?>[],
      'parameters': lang,
    };
    final d = b.fmod.event(j);
    b.byPath[lowLevelVoicePath] = d;
    b.byGuid[d.guid] = d;
    b.jsonByPath[lowLevelVoicePath] = j;
    return;
  }
}
