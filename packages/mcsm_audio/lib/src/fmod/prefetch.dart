import 'package:mcsm_paths/mcsm_paths.dart';

import 'bank.dart';
import 'fmod_model.dart';

/// The folder in which the native mixer, the decoded-audio cache and the
/// decoders find [slice]'s voice lines as `<folder>/<file>`: the nearest
/// overlay's `audio/voice/`. A line that an overlay beneath holds has that
/// path mapped to its bytes (`mapSliceAudio` of mcsm_audio_out).
String sliceVoiceDir(String slice) => sliceDiskPath(slice, 'audio/voice');

/// The decoded files an event or a voice line will need, asked for ahead of
/// play. The game's preload package loads the sample data of the sound
/// events in its window (`QueueSoundEventDataForPreload` →
/// `EventDescription::loadSampleData`) and pre-opens the voice lines'
/// SoundData; FMOD streams are never preloaded (see
/// formats/telltale/sound-runtime.md, "Preloading"). So an event asks for
/// its in-memory waveforms (WAIB loading mode 0), through multi playlists,
/// scatterers and nested events, and a voice line for its file.
class AudioPrefetch {
  AudioPrefetch(
    List<EventBank> banks, {
    required this.slice,
    required this.want,
  }) {
    for (final b in banks) {
      for (final MapEntry(:key, :value) in b.jsonByPath.entries) {
        _events.putIfAbsent(key, () => (b, value));
      }
    }
  }

  /// The slice directory, its voice lines in [sliceVoiceDir].
  final String slice;
  late final String _voiceDir = sliceVoiceDir(slice);

  /// Asks for a file (an absolute path) to be decoded.
  final void Function(String path) want;

  final _events = <String, (EventBank, Json)>{};
  final _files = <String, List<String>>{};

  /// Paths asked for since the last [sceneChanged] (each is asked once per
  /// scene; asking again only re-marks it for the scene).
  final _asked = <String>{};

  /// Files asked for (diagnostics).
  int asked = 0;

  bool _ask(String path) {
    if (!_asked.add(path)) return false;
    asked++;
    want(path);
    return true;
  }

  /// Event [path]'s in-memory waveforms. False for an unknown event.
  bool event(String path) {
    final files = _files[path] ??= _waveforms(path);
    for (final f in files) {
      _ask(f);
    }
    return _events.containsKey(path);
  }

  /// Voice line [file] (`<id>.mp3`, `.ogg` on S2).
  void voice(String file) => _ask('$_voiceDir/$file');

  /// A scene change: the next asks reach the cache again (it keeps what a
  /// scene asked for until the change after).
  void sceneChanged() => _asked.clear();

  List<String> _waveforms(String path) {
    final hit = _events[path];
    final dir = hit?.$1.dir;
    if (hit == null || dir == null) return const [];
    final out = <String>{};
    void walk(Object? o) {
      if (o is Map) {
        if (o['kind'] == 'single' && o['legacyLoadingMode'] != 2) {
          if (o['waveform'] case {'file': final String f}) out.add('$dir/$f');
        }
        for (final v in o.values) {
          if (v is Map || v is List) walk(v);
        }
      } else if (o is List) {
        for (final v in o) {
          if (v is Map || v is List) walk(v);
        }
      }
    }

    walk(hit.$2);
    return out.toList();
  }
}
