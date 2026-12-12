// The rows of the audio output in Settings > Audio: the device, the format
// and the upmix.
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

import '../launch/audio_output.dart';

const _deviceText =
    'The device that plays the game\'s sound. System Default follows the '
    'output that you choose in your computer\'s sound settings.';

const _formatText =
    'The speaker setup of the output. Automatic uses the setup of the '
    'device. The game\'s sound is stereo and plays on the front left and '
    'right speakers.';

const _upmixText =
    'Spreads the game\'s stereo sound to the centre and surround speakers. '
    'The centre plays the sound that left and right have in common. The '
    'surround speakers play the rest with a short delay. The front speakers '
    'sound the same as without it. Off by default.';

/// The name of a layout of [channels].
String layoutName(int channels) => switch (channels) {
  1 => 'Mono',
  2 => 'Stereo',
  6 => '5.1 Surround',
  8 => '7.1 Surround',
  _ => '$channels Channels',
};

String _channelsText(int channels) => switch (channels) {
  1 => '1 channel (mono)',
  2 => '2 channels (stereo)',
  6 => '6 channels (5.1)',
  8 => '8 channels (7.1)',
  _ => '$channels channels',
};

String _rate(int hz) => hz % 1000 == 0
    ? '${hz ~/ 1000} kHz'
    : '${(hz / 1000).toStringAsFixed(1)} kHz';

/// The label of each device in the list: its short name where no other
/// device has it, else its whole name.
List<String> deviceLabels(List<AudioDevice> devices) {
  final count = <String, int>{};
  for (final d in devices) {
    count[d.shortName] = (count[d.shortName] ?? 0) + 1;
  }
  return [
    for (final d in devices) count[d.shortName] == 1 ? d.shortName : d.name,
  ];
}

/// The rows of the output device, its format and, while the output plays
/// on 5.1 or 7.1, the upmix. [devices] are the devices of the system and
/// [opened] the device that plays now, null before an output started.
/// [onChanged] gets each new choice.
List<UiSetting> audioOutputRows({
  required AudioOutputChoice choice,
  required List<AudioDevice> devices,
  required AudioOpened? opened,
  required void Function(AudioOutputChoice) onChanged,
}) {
  final at = devices.indexWhere((d) => d.id == choice.device);
  // A saved device of another audio system, such as an ALSA device where
  // PulseAudio plays, shows as System Default, which plays.
  final own = choice.device != null && !(opened?.foreign ?? false);
  final missing = own && at < 0;
  final gone = choice.deviceName.isEmpty
      ? 'The chosen device'
      : choice.deviceName;
  final labels = deviceLabels(devices);
  final values = [
    'System Default',
    ...labels,
    if (missing) '${_short(gone)} (not connected)',
  ];
  final playing = opened?.name;
  final deviceRow = UiSettingChoice(
    'output_device',
    'Output Device',
    values: values,
    index: !own ? 0 : (missing ? values.length - 1 : at + 1),
    defaultIndex: 0,
    onChanged: (i) {
      if (i == 0) return onChanged(choice.withDefault());
      if (i <= devices.length) onChanged(choice.withDevice(devices[i - 1]));
    },
    description: missing
        ? '$_deviceText\n\n$gone is not connected. The game plays on System '
              'Default${playing == null ? '' : ' ($playing)'} until you '
              'connect it again.'
        : playing == null
        ? _deviceText
        : '$_deviceText\n\nNow playing on $playing.',
  );
  // The layouts of the device that plays the choice.
  final device = at >= 0
      ? devices[at]
      : devices.where((d) => d.isDefault).firstOrNull;
  final channels = device?.format?.channels;
  final layouts = device?.layouts ?? const [2];
  final formats = [0, ...layouts];
  final fi = formats.indexOf(choice.channels);
  final format = opened?.format;
  final formatRow = UiSettingChoice(
    'output_format',
    'Output Format',
    values: [
      channels == null ? 'Automatic' : 'Automatic (${_autoName(channels)})',
      for (final c in layouts) layoutName(c),
    ],
    index: fi < 0 ? 0 : fi,
    defaultIndex: 0,
    onChanged: (i) => onChanged(choice.withChannels(formats[i])),
    description: format == null
        ? _formatText
        : '$_formatText\n\nNow playing ${_channelsText(format.channels)} '
              'at ${_rate(format.rate)}.',
  );
  final surround =
      format != null && (format.channels == 6 || format.channels == 8);
  return [
    deviceRow,
    formatRow,
    if (surround)
      UiSettingCheck(
        'output_upmix',
        'Upmix',
        value: choice.upmix,
        defaultValue: false,
        onChanged: (v) => onChanged(choice.withUpmix(v)),
        description: _upmixText,
      ),
  ];
}

/// The layout name that Automatic shows, "7.1" for 8 channels.
String _autoName(int channels) => switch (channels) {
  6 => '5.1',
  8 => '7.1',
  _ => layoutName(channels),
};

/// The short form of a gone device's [name], its part before the adapter
/// in parentheses that Windows adds.
String _short(String name) {
  final cut = name.lastIndexOf(' (');
  return cut > 0 && name.endsWith(')') ? name.substring(0, cut) : name;
}
