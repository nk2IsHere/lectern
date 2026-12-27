import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show JsonScan, jsonFromBytes;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio/prismarine_audio.dart';

import 'fmod_model.dart';

/// One bank's `events.json` (fmod_bank `resolveEvents`) as the engine's
/// model, with its directory for waveform files.
class EventBank {
  factory EventBank.fromJson(
    Json json, {
    required String name,
    String? dir,
    int formatVersion = 0x3F,
    void Function(String message)? problem,
  }) {
    final bank = EventBank._(
      (json['mixer'] as Map?)?.cast<String, Object?>(),
      name: name,
      dir: dir,
      formatVersion: formatVersion,
      problem: problem,
    );
    for (final e in (json['events'] as List? ?? const []).cast<Map>()) {
      bank._add(e.cast<String, Object?>(), null);
    }
    return bank;
  }

  EventBank._(
    this.mixer, {
    required this.name,
    this.dir,
    this.formatVersion = 0x3F,
    void Function(String message)? problem,
  }) : fmod = FmodModel(
         bank: name,
         dir: dir,
         v109: formatVersion >= fmod109Version,
         problem: problem,
       );

  // alloc-cold: a bank's load.
  /// Loads `<dir>/events.json`, and the bank's format version from
  /// `<dir>/bank.json` when there is one. The bank's [name] is its
  /// folder's by default. Each event is decoded on its own, and its record
  /// stays the file's text ([jsonByPath]). With [only] the bank has the events
  /// of these paths alone.
  factory EventBank.load(
    String dir, {
    String? name,
    Set<String>? only,
    void Function(String)? problem,
  }) {
    final events =
        diskGameFile('$dir/events.json') ??
        (throw FileSystemException('no bank', '$dir/events.json'));
    final text = events.bytes();
    final scan = JsonScan(text);
    Object? mixer;
    var at = -1;
    scan.members(scan.skipWs(0), (key, s, e) {
      if (key == 'mixer') mixer = scan.decode(s, e);
      if (key == 'events') at = scan.isNull(s) ? -1 : s;
    });
    final bank = EventBank._(
      (mixer as Map?)?.cast<String, Object?>(),
      name: name ?? dir.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).last,
      dir: dir,
      formatVersion: formatVersionOf(dir),
      problem: problem,
    );
    if (at >= 0) {
      scan.elements(at, (s, e) {
        if (only != null && !only.contains(_pathAt(text, scan, s))) return;
        bank._add(
          (scan.decode(s, e)! as Map).cast<String, Object?>(),
          Uint8List.sublistView(text, s, e),
        );
      });
    }
    return bank;
  }

  /// The path of the event record that starts at [at] of [text]. It is the
  /// record's second key, after the GUID.
  static String? _pathAt(Uint8List text, JsonScan scan, int at) {
    final head = latin1.decode(
      Uint8List.sublistView(text, at, math.min(at + 512, text.length)),
    );
    final near = _path.matchAsPrefix(head)?.group(1);
    if (near != null && !near.contains(r'\')) return near;
    String? path;
    scan.members(at, (key, s, e) {
      if (key == 'path') path = scan.decode(s, e) as String?;
    });
    return path;
  }

  static final _path = RegExp(r'\{\s*"guid":\s*"[^"]*",\s*"path":\s*"([^"]*)"');

  /// Adds event record [j], whose JSON text is [text] when it has one.
  void _add(Json j, Uint8List? text) {
    final d = fmod.event(j);
    byGuid[d.guid] = d;
    if (d.path != null) {
      byPath[d.path!] = d;
      jsonByPath._put(d.path!, text ?? j);
    }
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
  final jsonByPath = EventRecords._();

  bool get fmod109 => formatVersion >= fmod109Version;
}

/// A bank's event records by path, in the bank's order. A record that the
/// bank's file holds is kept as its JSON text and decoded anew at each read.
final class EventRecords {
  EventRecords._();

  /// Each path's record, a decoded one or its text.
  final _by = <String, Object>{};

  void _put(String path, Object record) => _by[path] = record;

  // alloc-cold: a read of a record.
  static Json _record(Object r) => r is Uint8List
      ? (jsonFromBytes(r)! as Map).cast<String, Object?>()
      : r as Json;

  /// [path]'s record, or null.
  Json? operator [](String path) => switch (_by[path]) {
    final r? => _record(r),
    null => null,
  };

  /// Sets [path]'s record.
  void operator []=(String path, Json record) => _by[path] = record;

  bool containsKey(String path) => _by.containsKey(path);

  Iterable<String> get keys => _by.keys;

  /// The records, each decoded as it is reached.
  Iterable<Json> get values => _by.values.map(_record);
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
