// The game's Volume Master and Volume Music on the menu's audio, the
// setup's audio and its rows, and the backdrop's session, over a temporary
// saves folder and launcher settings.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart' show PlayerVolume;
import 'package:mcsm_game/mcsm_game.dart'
    show InputOp, PrefOp, hex64, symbolOfLua;
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/menu_kit.dart';
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/menu/menu_volumes.dart';
import 'package:mcsm_player/src/app/menu/settings_tabs.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup/setup_fixtures.dart';

late Directory _tmp;
late LauncherSettings _settings;

/// Writes the prefs.prop of the store [dir] with [volumes] by pref key.
void _savePrefs(String dir, Map<String, double> volumes, {DateTime? at}) {
  final f = File('$dir/props/prefs.prop.json')
    ..parent.createSync(recursive: true);
  f.writeAsStringSync(
    jsonEncode({
      'name': 'prefs.prop',
      'set': {
        'flags': 0,
        'parents': [],
        'props': [
          {
            'type': 'bool',
            'key': {r'$sym': hex64(symbolOfLua('Windowed'))},
            'value': true,
          },
          for (final MapEntry(:key, :value) in volumes.entries)
            {
              'type': 'float',
              'key': {r'$sym': hex64(symbolOfLua(key))},
              'value': value,
            },
        ],
      },
    }),
  );
  if (at != null) f.setLastModifiedSync(at);
}

/// A setup look of S2 with its sound files in place.
String _setupLook() {
  final dir = '${_tmp.path}/setup/ui/s2';
  Directory('$dir/audio').createSync(recursive: true);
  File('$dir/ui.json').writeAsStringSync(
    '{"season": "s2", "textures": "ktx2", "menu": $menuFilesVersion}',
  );
  File('$dir/audio/events.json').writeAsStringSync('{}');
  return dir;
}

T _row<T extends UiSetting>(List<UiSetting> rows, String id) =>
    rows.firstWhere((r) => r.id == id) as T;

void main() {
  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('menu_volumes_');
    _settings = LauncherSettings('${_tmp.path}/launcher.json');
  });
  tearDown(() => _tmp.deleteSync(recursive: true));

  group('stored volumes', () {
    test('a season store gives its saved volumes, the newest store first', () {
      final s1 = '${_tmp.path}/saves/default', s2 = '${_tmp.path}/saves/s2';
      _savePrefs(s1, {'Volume Music': 0.0}, at: DateTime(2026, 12, 2));
      _savePrefs(s2, {
        'Volume Music': 0.6,
        'Volume Master': 0.8,
      }, at: DateTime(2026, 12, 1));
      expect(storedVolumes(_settings, [s2, s1]), {
        PlayerVolume.music: 0.0,
        PlayerVolume.master: 0.8,
      });
    });

    test('a value that the setup kept beats the stores', () {
      final s1 = '${_tmp.path}/saves/default';
      _savePrefs(s1, {'Volume Music': 0.0});
      _settings.volumes = {'Volume Music': 0.4};
      expect(storedVolumes(_settings, [s1]), {PlayerVolume.music: 0.4});
    });

    test('no prefs and nothing kept stores nothing', () {
      expect(storedVolumes(_settings, ['${_tmp.path}/none', null]), isEmpty);
    });
  });

  group('the setup', () {
    test("its audio plays at the saved prefs' volumes", () {
      final saves = '${_tmp.path}/saves/default';
      _savePrefs(saves, {'Volume Music': 0.0, 'Volume Master': 0.5});
      final volumes = MenuVolumes(settings: _settings)..read(saves);
      final audio = setupLookAudio(dir: _setupLook(), volumes: volumes)!;
      expect(audio.volume(PlayerVolume.music), 0.0);
      expect(audio.volume(PlayerVolume.master), 0.5);
    });

    test('its rows set the volumes, which its audio and the launcher keep', () {
      final volumes = MenuVolumes(settings: _settings)..read(null);
      final audio = setupLookAudio(dir: _setupLook(), volumes: volumes)!;
      List<UiSetting> rows() => conversionRows(
        sounds,
        SetupActions(onTab: (_) {}, onBack: () {}),
        volumes: volumeRows(value: (v) => volumes[v], onChanged: volumes.keep),
      );
      final ids = [for (final r in rows()) r.id];
      expect(ids.indexOf('master'), ids.indexOf('sounds') + 1);
      final music = _row<UiSettingSlider>(rows(), 'music');
      expect(music.label, 'Music Volume');
      expect(music.value, 1.0);
      music.onChanged(0.3);
      _row<UiSettingSlider>(rows(), 'master').onChanged(0.7);
      expect(_row<UiSettingSlider>(rows(), 'music').value, 0.3);
      expect(audio.volume(PlayerVolume.music), 0.3);
      expect(audio.volume(PlayerVolume.master), 0.7);
      expect(LauncherSettings(_settings.path).volumes, {
        'Volume Music': 0.3,
        'Volume Master': 0.7,
      });
      // Its sounds stop following the volumes once they stop.
      audio.finish();
      volumes.keep(PlayerVolume.music, 0.9);
      expect(audio.volume(PlayerVolume.music), 0.3);
    });
  });

  group('the menu', () {
    test("writes the setup's volumes into the seasons' prefs once", () {
      final saves = '${_tmp.path}/saves/default';
      _savePrefs(saves, {'Volume Music': 0.0});
      _settings.volumes = {'Volume Music': 0.4};
      final volumes = MenuVolumes(settings: _settings)..read(saves);
      expect(volumes[PlayerVolume.music], 0.4);
      final set = <String, Object>{};
      volumes.settle(
        stores: [saves],
        prefs: [
          {'Volume Music': 0.0, 'Volume Master': 1.0},
        ],
        setPref: (k, v) => set[k] = v,
      );
      expect(set, {'Volume Music': 0.4});
      expect(LauncherSettings(_settings.path).volumes, isEmpty);
    });

    test("gives a season without saved prefs the other season's volume", () {
      final s1 = '${_tmp.path}/saves/default';
      _savePrefs(s1, {'Volume Music': 0.0});
      final set = <String, Object>{};
      MenuVolumes(settings: _settings).settle(
        stores: [s1, '${_tmp.path}/saves/s2'],
        prefs: [
          {'Volume Music': 0.0},
          {'Volume Music': 1.0},
        ],
        setPref: (k, v) => set[k] = v,
      );
      expect(set, {'Volume Music': 0.0});
    });

    testWidgets('its audio follows the prefs and their sliders', (
      tester,
    ) async {
      final volumes = MenuVolumes(settings: _settings);
      final audio = MenuAudio('none', volumes: volumes);
      await tester.pumpWidget(
        MaterialApp(
          home: UiTheme(
            kit: UiKit(UiAssets.empty(), sounds: audio),
            child: GameMenu(
              catalog: const {},
              stores: const {},
              seasons: const {
                2: MenuSeasonData(
                  texts: {},
                  saves: [],
                  prefs: {'Volume Music': 0.25, 'Volume Master': 0.5},
                ),
              },
              options: PlayerOptions(
                inputDevice: InputDevice.auto,
                pads: const [],
                renderPrefs: const {brightnessKey: '100'},
                onInputDevice: (_) {},
                onRenderPref: (_, _) {},
                bindings: InputBindings.defaults(),
                onBindings: (_) {},
              ),
              volumes: volumes,
              onStart: (_) {},
              onExit: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(audio.volume(PlayerVolume.music), 0.25);
      expect(audio.volume(PlayerVolume.master), 0.5);
      final m = tester.state<GameMenuState>(find.byType(GameMenu));
      // The slider of Settings, Audio, which the Game Setup's
      // Conversion tab shows too.
      _row<UiSettingSlider>(menuVolumeRows(m), 'music').onChanged(0.1);
      await tester.pump(const Duration(milliseconds: 100));
      expect(audio.volume(PlayerVolume.music), 0.1);
      expect(volumes[PlayerVolume.music], 0.1);
      expect(_row<UiSettingSlider>(menuVolumeRows(m), 'music').value, 0.1);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  test('Settings has a row for every volume, the setup those of the game', () {
    final set = <String>[];
    List<UiSetting> rows({required bool all}) => volumeRows(
      value: (_) => 1,
      onChanged: (v, x) => set.add('${v.pref} $x'),
      all: all,
    );
    List<String> labels(List<UiSetting> r) => [for (final x in r) x.label];
    expect(labels(rows(all: false)), ['Master Volume', 'Music Volume']);
    expect(labels(rows(all: true)), [
      'Master Volume', 'Music Volume', 'Voice Volume', //
      'Effects Volume', 'Ambience Volume',
    ]);
    for (final r in rows(all: true).cast<UiSettingSlider>()) {
      r.onChanged(0.5);
    }
    expect(set, [
      'Volume Master 0.5', 'Volume Music 0.5', 'Volume Voice 0.5', //
      'Volume Sound 0.5', 'Volume Ambient 0.5',
    ]);
  });

  test("the backdrop's session gets each changed volume as a pref", () {
    final volumes = MenuVolumes(settings: _settings);
    final posted = <InputOp>[];
    final s = SessionVolumes(volumes, posted.add);
    String ops() => [
      for (final o in posted.cast<PrefOp>()) '${o.key} ${o.value}',
    ].join(', ');
    expect(
      ops(),
      'Volume Master 1.0, Volume Music 1.0, Volume Voice 1.0, '
      'Volume Sound 1.0, Volume Ambient 1.0',
    );
    posted.clear();
    volumes.keep(PlayerVolume.music, 0.2);
    expect(ops(), 'Volume Music 0.2');
    s.dispose();
    volumes.keep(PlayerVolume.music, 0.5);
    expect(ops(), 'Volume Music 0.2');
  });
}
