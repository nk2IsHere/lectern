// The player's choice of the audio output, its device, its layout and the
// upmix, kept with the launcher's settings, and the devices that the
// settings list.
import 'dart:async';
import 'dart:isolate';

import 'package:prismarine_audio_out/prismarine_audio_out.dart';

/// The output device, layout and upmix that the player chose.
final class AudioOutputChoice {
  const AudioOutputChoice({
    this.device,
    this.deviceName = '',
    this.channels = 0,
    this.upmix = false,
  });

  factory AudioOutputChoice.fromJson(Object? j) {
    if (j is! Map) return const AudioOutputChoice();
    final c = j['channels'];
    return AudioOutputChoice(
      device: j['device'] is String ? j['device'] as String : null,
      deviceName: j['name'] is String ? j['name'] as String : '',
      channels: c is int && const [2, 6, 8].contains(c) ? c : 0,
      upmix: j['upmix'] == true,
    );
  }

  /// The id of the device, null for the system default.
  final String? device;

  /// The name of [device] when it was chosen, shown while it is gone.
  final String deviceName;

  /// The layout by its channels, 2, 6 or 8, or 0 for the layout of the
  /// device.
  final int channels;
  final bool upmix;

  Map<String, Object?> toJson() => {
    'device': device,
    'name': deviceName,
    'channels': channels,
    'upmix': upmix,
  };

  /// The choice with the system default as its device.
  AudioOutputChoice withDefault() =>
      AudioOutputChoice(channels: channels, upmix: upmix);

  AudioOutputChoice withDevice(AudioDevice d) => AudioOutputChoice(
    device: d.id,
    deviceName: d.name,
    channels: channels,
    upmix: upmix,
  );

  AudioOutputChoice withChannels(int c) => AudioOutputChoice(
    device: device,
    deviceName: deviceName,
    channels: c,
    upmix: upmix,
  );

  AudioOutputChoice withUpmix(bool on) => AudioOutputChoice(
    device: device,
    deviceName: deviceName,
    channels: channels,
    upmix: on,
  );

  /// Sets the choice for every output of the process. Running outputs open
  /// again on a change of the device or layout.
  void apply() {
    AudioDevices.choose(id: device, channels: channels);
    AudioDevices.upmix = upmix;
  }

  @override
  bool operator ==(Object other) =>
      other is AudioOutputChoice &&
      other.device == device &&
      other.deviceName == deviceName &&
      other.channels == channels &&
      other.upmix == upmix;

  @override
  int get hashCode => Object.hash(device, deviceName, channels, upmix);
}

/// The output devices and the device that played last, read again by
/// [refresh] while the settings show.
final class AudioOutputWatch {
  List<AudioDevice> devices = const [];
  AudioOpened? opened;
  String _seen = '';
  bool _reading = false;

  static String _key(List<AudioDevice> ds, AudioOpened? o) => [
    for (final d in ds) '${d.id}|${d.name}|${d.isDefault}|${d.format}',
    '${o?.id}|${o?.format}|${o?.missing}|${o?.error}',
  ].join(';');

  /// Lists the devices on a worker isolate, the system calls can take
  /// milliseconds. Returns true when the devices or the device that plays
  /// changed.
  Future<bool> refresh() async {
    if (_reading) return false;
    _reading = true;
    try {
      // alloc: a listing every two seconds while the menu shows
      final ds = await Isolate.run(AudioDevices.list);
      final o = AudioDevices.opened();
      final key = _key(ds, o);
      if (key == _seen) return false;
      _seen = key;
      devices = ds;
      opened = o;
      return true;
    } on Object {
      return false;
    } finally {
      _reading = false;
    }
  }
}
