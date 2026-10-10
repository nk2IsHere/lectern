import 'package:mcsm_audio/mcsm_audio.dart';

import 'decode/decode.dart';

/// A slice's decoded audio, cached: bank waveforms (`<bank dir>/<file>`) and
/// voice lines (`<slice>/audio/voice/<file>`). A file that won't decode is
/// null (the player names it as a problem).
class SliceSamples {
  SliceSamples(this.slice);
  final String slice;
  final _cache = <String, PcmSource?>{};

  PcmSource? waveform(EventBank bank, WaveformDef w) {
    final f = w.file;
    if (f == null || bank.dir == null) return null;
    return _load('${bank.dir}/$f');
  }

  PcmSource? voice(String file) => _load('$slice/audio/voice/$file');

  PcmSource? _load(String path) => _cache.putIfAbsent(path, () {
    try {
      return decodeAudioFile(path);
    } on FormatException {
      return null;
    }
  });
}
