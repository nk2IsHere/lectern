// The sounds that the UI mod plays for chores of a season whose data has
// none, as the chore of the same name in another season keys them on its
// sound emitter (the Flutter UI design, decision 2a2). S1's notification
// show chores play S2's notification sounds.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

/// A sound that the chore [chore] plays as the other season's chore of its
/// name keys it on its emitter.
final class UiChoreSound {
  const UiChoreSound(this.chore, this.event, this.volume, this.at);

  /// The chore's file name in lower case, such as
  /// `ui_notification_tutorialshow.chore`.
  final String chore;

  /// The event's path in the other season's banks.
  final String event;

  /// The emitter's `Sound Event Emitter - Volume`.
  final double volume;

  /// The chore time of the key that turns the emitter's Play on.
  final double at;
}

/// The chore sounds of the sessions at a slice. The slice's stack holds
/// them in [file], which gives the other season's overlay as `from`, the
/// banks of its `audio/banks/` that hold their events as `banks` and the
/// chores as `chores`.
final class UiChoreSounds {
  UiChoreSounds._(this.banks, this.sounds);

  /// The file in a mod's folder of a season.
  static const file = 'ui_sounds.yml';

  /// The bank folders that the audio of a session at the slice loads.
  final List<String> banks;
  final List<UiChoreSound> sounds;

  static final _cache = <String, UiChoreSounds>{};

  /// The chore sounds of [slice], read once.
  // alloc-cold: once per slice.
  static UiChoreSounds of(String slice) => _cache[slice] ??= _read(slice);

  // alloc-cold: once per slice.
  static UiChoreSounds _read(String slice) {
    final f = File(sliceFile(slice, file));
    if (!f.existsSync()) return UiChoreSounds._(const [], const []);
    final y = loadYaml(f.readAsStringSync()) as YamlMap;
    final from = seasonOverlayOf(slice, '${y['from']}');
    if (from == null) return UiChoreSounds._(const [], const []);
    final symbols =
        (jsonDecode(
                  File(
                    sliceFile(from, 'audio/event_symbols.json'),
                  ).readAsStringSync(),
                )
                as Map)
            .cast<String, String>();
    return UiChoreSounds._(
      [
        for (final b in (y['banks'] as YamlList).cast<String>())
          sliceFile(from, 'audio/banks/$b'),
      ],
      [
        for (final c in (y['chores'] as YamlList).cast<String>())
          ?emitterSound(c, sliceFile(from, 'json/chore/$c.json'), symbols),
      ],
    );
  }
}

/// The emitter sound that the chore [chore], read from its JSON [path],
/// keys. Its event is the first `Sound Event Emitter - Event Name` key's,
/// found in [symbols], its volume the first Volume key's and its time the
/// first Play key's that is true. Null when the chore keys no emitter
/// event.
// alloc-cold: once per chore.
UiChoreSound? emitterSound(
  String chore,
  String path,
  Map<String, String> symbols,
) {
  final f = File(path);
  if (!f.existsSync()) return null;
  final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
  String hex(String name) {
    final v = symbolOfLua(name);
    String half(int h) => h.toRadixString(16).padLeft(8, '0');
    return half((v >> 32) & 0xffffffff) + half(v & 0xffffffff);
  }

  final name = hex('Sound Event Emitter - Event Name');
  final play = hex('Sound Event Emitter - Play');
  final volume = hex('Sound Event Emitter - Volume');
  for (final r in ((root[r'$extra'] as Map)['resources'] as List).cast<Map>()) {
    final anim = (r['mControlAnimation'] as Map?)?[r'$extra'] as Map?;
    final values = (anim?['values'] as List? ?? const []).cast<Map>();
    List<Map> samples(String sym) => [
      for (final v in values)
        if (_nameOf(v) == sym) ...(v['mSamples'] as List).cast<Map>(),
    ];
    final events = samples(name);
    if (events.isEmpty) continue;
    final base =
        (events.first['mValue'] as Map)['Baseclass_SoundEventNameBase'] as Map;
    final event = symbols[(base['mEventGuid'] as Map)[r'$sym']];
    if (event == null) return null;
    final on = samples(play).where((s) => s['mValue'] == true).firstOrNull;
    final vol = samples(volume).firstOrNull;
    return UiChoreSound(
      chore.toLowerCase(),
      event,
      (vol?['mValue'] as num?)?.toDouble() ?? 1,
      (on?['mTime'] as num?)?.toDouble() ?? 0,
    );
  }
  return null;
}

String? _nameOf(Map value) {
  for (final v in value.values) {
    if (v is Map && v['Baseclass_AnimationValueInterfaceBase'] is Map) {
      final base = v['Baseclass_AnimationValueInterfaceBase'] as Map;
      return (base['mName'] as Map?)?[r'$sym'] as String?;
    }
  }
  return null;
}

/// Starts each chore sound one frame after its chore's time first reaches
/// its key, as Minecraft2.exe's sound frame starts an emitter's event in the
/// frame after the chore turned its Play on (docs/formats/s2/sound-frame.md
/// "The module play lists"). A chore that plays already when the watch
/// starts, past its key, as after a snapshot's restore, does not sound.
final class UiChoreSoundWatch {
  // alloc-cold: once per session.
  UiChoreSoundWatch(this.sounds)
    : _inst = List.filled(sounds.length, null),
      _armed = List.filled(sounds.length, false),
      _due = List.filled(sounds.length, false),
      _fire = List.filled(sounds.length, false);

  final List<UiChoreSound> sounds;
  final List<ChoreInst?> _inst;
  final List<bool> _armed, _due, _fire;
  int _version = -1;
  bool _started = false;

  /// Reads the chores as the tick of [s] left them.
  void update(GameSession s) {
    if (sounds.isEmpty) return;
    final engine = s.runtime.engine;
    final rescan = engine.playingVersion != _version;
    _version = engine.playingVersion;
    for (var i = 0; i < sounds.length; i++) {
      _fire[i] = _due[i];
      _due[i] = false;
      var inst = _inst[i];
      if (rescan) {
        inst = null;
        // alloc: the playing chores' iterator, when a chore starts or stops
        for (final c in engine.playing) {
          if (_sameName(c.data.name, sounds[i].chore)) inst = c;
        }
      }
      if (!identical(inst, _inst[i])) {
        _inst[i] = inst;
        _armed[i] =
            inst != null && (_started || inst.controller.time < sounds[i].at);
      }
      if (_armed[i] && inst != null && inst.controller.time >= sounds[i].at) {
        _armed[i] = false;
        _due[i] = true;
      }
    }
    _started = true;
  }

  /// Calls [play] for each sound that starts at the frame [update] read.
  void take(void Function(String event, double volume) play) {
    for (var i = 0; i < sounds.length; i++) {
      if (!_fire[i]) continue;
      _fire[i] = false;
      play(sounds[i].event, sounds[i].volume);
    }
  }
}

/// [a] equals the lower-case [lower], ignoring case, without a new string.
bool _sameName(String a, String lower) {
  if (a.length != lower.length) return false;
  for (var i = 0; i < a.length; i++) {
    var c = a.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5a) c += 0x20;
    if (c != lower.codeUnitAt(i)) return false;
  }
  return true;
}
