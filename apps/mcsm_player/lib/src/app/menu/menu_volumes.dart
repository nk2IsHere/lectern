// The game's volume prefs as the main menu, its setup and its live backdrop
// play them. The seasons' prefs hold the values. A
// value set in the first start's setup waits in the launcher's settings
// until the menu writes it into every season's prefs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show PlayerVolume;
import 'package:mcsm_game/mcsm_game.dart'
    show InputOp, PrefOp, hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../launch/launcher_settings.dart';
import '../launch/season_store.dart';
import 'menu_look.dart';

/// The volumes that the menu's sounds and music play at now. Listeners
/// are called when one changes.
final class MenuVolumes extends ChangeNotifier {
  MenuVolumes({LauncherSettings? settings}) : _settings = settings;

  /// The volumes of the player's menu, its setup and its backdrop.
  static final shared = MenuVolumes();

  LauncherSettings? _settings;
  LauncherSettings get settings =>
      _settings ??= LauncherSettings(mcsmPath('launcher.json'));

  final _values = [for (final _ in PlayerVolume.values) 1.0];
  bool _menuRead = false;

  double operator [](PlayerVolume v) => _values[v.index];

  /// Takes the stored volumes for the player's saves folder [saves] before
  /// the menu or the setup shows.
  void read(String? saves) {
    _menuRead = false;
    final stores = [
      for (final s in MenuLook.seasons)
        seasonStoreOf(saves, gameDeclarations().seasonAt(s)!.id),
    ];
    final stored = storedVolumes(settings, stores);
    for (final v in PlayerVolume.values) {
      _set(v, stored[v] ?? 1);
    }
  }

  /// Sets [v] to [value] from the setup's row. The launcher's settings
  /// keep it until the menu writes it into the seasons' prefs.
  void keep(PlayerVolume v, double value) {
    settings.volumes = {...settings.volumes, v.pref: value};
    _set(v, value);
  }

  /// Writes the stored volumes into the seasons' prefs that the menu read
  /// from [stores], each through [setPref] when a season's [prefs] differ.
  /// The menu's prefs give the volumes from then on ([follow]).
  void settle({
    required Iterable<String?> stores,
    required Iterable<Map<String, Object?>> prefs,
    required void Function(String key, Object value) setPref,
  }) {
    final stored = storedVolumes(settings, stores);
    if (settings.volumes.isNotEmpty) settings.volumes = const {};
    for (final MapEntry(key: v, value: x) in stored.entries) {
      if (prefs.any((p) => p[v.pref] != x)) setPref(v.pref, x);
    }
    _menuRead = true;
  }

  /// Takes the volumes of the menu's prefs, read by [pref], once [settle]
  /// has run.
  void follow(Object? Function(String key) pref) {
    if (!_menuRead) return;
    for (final v in PlayerVolume.values) {
      if (pref(v.pref) case final num x) _set(v, x.toDouble());
    }
  }

  void _set(PlayerVolume v, double value) {
    if (_values[v.index] == value) return;
    _values[v.index] = value;
    notifyListeners();
  }
}

/// The volumes that wait in [settings], else the ones in the prefs of the
/// newest of [stores] that holds each. A volume that none holds is left
/// out.
Map<PlayerVolume, double> storedVolumes(
  LauncherSettings settings,
  Iterable<String?> stores,
) {
  final out = <PlayerVolume, double>{};
  final saved = [
    for (final s in {...stores}) ?savedPrefs(s),
  ]..sort((a, b) => b.at.compareTo(a.at));
  final kept = settings.volumes;
  for (final v in PlayerVolume.values) {
    final x =
        kept[v.pref] ??
        saved.map((s) => s.volumes[v]).whereType<double>().firstOrNull;
    if (x != null) out[v] = x;
  }
  return out;
}

/// The volumes saved in [store]'s prefs and the time of their file, or null
/// without the file.
({DateTime at, Map<PlayerVolume, double> volumes})? savedPrefs(String? store) {
  final f = File('${store ?? ''}/props/prefs.prop.json');
  if (store == null || !f.existsSync()) return null;
  try {
    final props = (jsonDecode(f.readAsStringSync())['set'] as Map)['props'];
    final volumes = <PlayerVolume, double>{};
    for (final v in PlayerVolume.values) {
      final sym = hex64(symbolOfLua(v.pref));
      for (final p in props as List) {
        if (p case {
          'key': {r'$sym': final String k},
          'value': final num x,
        } when k == sym) {
          volumes[v] = x.toDouble();
        }
      }
    }
    return (at: f.lastModifiedSync(), volumes: volumes);
  } on Object {
    return null;
  }
}

/// Keeps a game session's volume prefs at [volumes]' values through
/// [post], sending each value when it changed.
final class SessionVolumes {
  SessionVolumes(this.volumes, this.post) {
    volumes.addListener(send);
    send();
  }

  final MenuVolumes volumes;
  final void Function(InputOp op) post;
  final _sent = [for (final _ in PlayerVolume.values) double.nan];

  void send() {
    for (final v in PlayerVolume.values) {
      final x = volumes[v];
      if (x == _sent[v.index]) continue;
      _sent[v.index] = x;
      post(PrefOp(v.pref, x));
    }
  }

  void dispose() => volumes.removeListener(send);
}

/// The rows of Volume Master and Volume Music, and with [all] of the other
/// volumes, with [value] and [onChanged]. [text] gives their labels and
/// descriptions from the season's texts, which has none for the others.
List<UiSetting> volumeRows({
  required double Function(PlayerVolume v) value,
  required void Function(PlayerVolume v, double value) onChanged,
  String Function(String node, String fallback)? text,
  bool all = false,
}) {
  String t(String node, String fallback) =>
      text?.call(node, fallback) ?? fallback;
  return [
    for (final (v, id, label, name, tooltip, about) in const [
      (
        PlayerVolume.master,
        'master',
        'label_volume_master',
        'Master Volume',
        'tooltip_volumeMaster',
        'The volume of all the sounds and the music.',
      ),
      (
        PlayerVolume.music,
        'music',
        'label_volume_music',
        'Music Volume',
        'tooltip_volumeMusic',
        'The volume of the music.',
      ),
      (
        PlayerVolume.voice,
        'voice',
        'label_volume_voice',
        'Voice Volume',
        'tooltip_volumeVoice',
        'The volume of what the characters say.',
      ),
      (
        PlayerVolume.sound,
        'sound',
        'label_volume_sound',
        'Effects Volume',
        'tooltip_volumeSound',
        'The volume of steps, blows and other effects. A lower value brings the voices forward.',
      ),
      (
        PlayerVolume.ambient,
        'ambient',
        'label_volume_ambient',
        'Ambience Volume',
        'tooltip_volumeAmbient',
        'The volume of the background, such as wind, water and crowds. A lower value brings the voices forward.',
      ),
    ])
      if (all || v == PlayerVolume.master || v == PlayerVolume.music)
        UiSettingSlider(
          id,
          t(label, name),
          value: value(v),
          // The game's own defaults [LOCAL S1 and S2 _project.lua].
          defaultValue: 1,
          onChanged: (x) => onChanged(v, x),
          description: t(tooltip, about),
        ),
  ];
}
