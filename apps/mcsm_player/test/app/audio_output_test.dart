import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/launch/audio_output.dart';
import 'package:mcsm_player/src/app/menu/audio_rows.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

AudioDevice _device(
  String id,
  String name,
  String short,
  int channels, {
  bool isDefault = false,
}) => AudioDevice(
  id: id,
  name: name,
  shortName: short,
  isDefault: isDefault,
  format: AudioFormat(channels, 48000, 'F32'),
  layouts: const [2, 6, 8],
);

final _devices = [
  _device(
    'w:hda',
    'Speakers (High Definition Audio Device)',
    'Speakers',
    2,
    isDefault: true,
  ),
  _device('w:tv', 'LG TV (NVIDIA High Definition Audio)', 'LG TV', 8),
  _device('w:steam', 'Speakers (Steam Streaming Speakers)', 'Speakers', 6),
];

AudioOpened _opened(AudioDevice d, {bool missing = false}) => AudioOpened(
  id: d.id,
  name: d.name,
  format: d.format,
  missing: missing,
  follows: missing,
  error: '',
);

void main() {
  test('the choice keeps its device, layout and upmix across launches', () {
    const c = AudioOutputChoice(
      device: 'w:tv',
      deviceName: 'LG TV (NVIDIA High Definition Audio)',
      channels: 8,
      upmix: true,
    );
    expect(AudioOutputChoice.fromJson(c.toJson()), c);
    expect(AudioOutputChoice.fromJson(null), const AudioOutputChoice());
    // A layout that the player does not offer reads as Automatic.
    expect(AudioOutputChoice.fromJson({'channels': 4}).channels, 0);
    expect(c.withDefault().device, isNull);
    expect(c.withDefault().channels, 8);
  });

  test('devices show their short name unless two share it', () {
    expect(deviceLabels(_devices), [
      'Speakers (High Definition Audio Device)',
      'LG TV',
      'Speakers (Steam Streaming Speakers)',
    ]);
  });

  test('the rows follow the choice and set a new one', () {
    final picks = <AudioOutputChoice>[];
    var rows = audioOutputRows(
      choice: const AudioOutputChoice(),
      devices: _devices,
      opened: _opened(_devices[0]),
      onChanged: picks.add,
    );
    final device = rows[0] as UiSettingChoice;
    expect(device.values.first, 'System Default');
    expect(device.index, 0);
    expect(device.description, endsWith('Now playing on ${_devices[0].name}.'));
    final format = rows[1] as UiSettingChoice;
    expect(format.values, [
      'Automatic (Stereo)',
      'Stereo',
      '5.1 Surround',
      '7.1 Surround',
    ]);
    expect(
      format.description,
      endsWith('Now playing 2 channels (stereo) at 48 kHz.'),
    );
    // No upmix row on a stereo output.
    expect(rows, hasLength(2));
    device.onChanged(2);
    expect(picks.last.device, 'w:tv');
    rows = audioOutputRows(
      choice: picks.last,
      devices: _devices,
      opened: _opened(_devices[1]),
      onChanged: picks.add,
    );
    expect((rows[0] as UiSettingChoice).index, 2);
    expect((rows[1] as UiSettingChoice).values.first, 'Automatic (7.1)');
    final upmix = rows[2] as UiSettingCheck;
    expect(upmix.value, isFalse);
    upmix.onChanged(true);
    expect(picks.last.upmix, isTrue);
    expect(picks.last.device, 'w:tv');
    (rows[1] as UiSettingChoice).onChanged(2);
    expect(picks.last.channels, 6);
  });

  test('a saved device that is gone shows as not connected', () {
    const gone = AudioOutputChoice(
      device: 'w:old',
      deviceName: 'Old TV (NVIDIA High Definition Audio)',
    );
    final rows = audioOutputRows(
      choice: gone,
      devices: _devices,
      opened: _opened(_devices[0], missing: true),
      onChanged: (_) {},
    );
    final device = rows[0] as UiSettingChoice;
    expect(device.values.last, 'Old TV (not connected)');
    expect(device.index, device.values.length - 1);
    expect(
      device.description,
      contains(
        'Old TV (NVIDIA High Definition Audio) is not connected. The game '
        'plays on System Default (${_devices[0].name}) until you connect it '
        'again.',
      ),
    );
  });

  test('a saved device of another audio system shows as System Default', () {
    const alsa = AudioOutputChoice(
      device: 'alsa:front:CARD=Generic,DEV=0',
      deviceName: 'HD-Audio Generic, ALC897 Analog',
    );
    final o = _opened(_devices[0], missing: false);
    final rows = audioOutputRows(
      choice: alsa,
      devices: _devices,
      opened: AudioOpened(
        id: o.id,
        name: o.name,
        format: o.format,
        missing: false,
        follows: true,
        foreign: true,
        error: '',
      ),
      onChanged: (_) {},
    );
    final device = rows[0] as UiSettingChoice;
    expect(device.index, 0);
    expect(device.values, isNot(contains(endsWith('(not connected)'))));
  });
}
