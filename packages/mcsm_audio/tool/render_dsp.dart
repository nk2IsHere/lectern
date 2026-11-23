/// Plays a 48 kHz stereo WAV through one of our DSPs and writes the result,
/// the counterpart of the oracle's render_dsp.py (the game's FMOD 1.06 DSP
/// on the same input), for sample comparisons. Dev only.
///
/// usage: `dart run tool/render_dsp.dart out.wav in.wav dspType`
/// `[--f=index:value]...` (a mono WAV plays as a mono signal)
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio/mixer.dart';

var _inMono = false;

Float32List _readWav(String path) {
  final b = File(path).readAsBytesSync();
  final d = ByteData.sublistView(b);
  final fmt = d.getUint16(20, Endian.little);
  final ch = d.getUint16(22, Endian.little);
  _inMono = ch == 1;
  var i = 12;
  while (i < b.length) {
    final id = String.fromCharCodes(b.sublist(i, i + 4));
    final size = d.getUint32(i + 4, Endian.little);
    if (id == 'data') {
      final n = size ~/ (fmt == 3 ? 4 : 2) ~/ ch;
      final out = Float32List(n * 2);
      for (var k = 0; k < n; k++) {
        for (var c = 0; c < 2; c++) {
          final s = (k * ch + (c < ch ? c : 0));
          out[k * 2 + c] = fmt == 3
              ? d.getFloat32(i + 8 + s * 4, Endian.little)
              : d.getInt16(i + 8 + s * 2, Endian.little) / 32768;
        }
      }
      return out;
    }
    i += 8 + size + (size & 1);
  }
  throw FormatException('no data chunk in $path');
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final input = _readWav(pos[1]);
  final type = int.parse(pos[2]);
  final params = <Map<String, Object?>>[];
  for (final a in args.where((a) => a.startsWith('--f='))) {
    final [i, v] = a.substring(4).split(':');
    while (params.length <= int.parse(i)) {
      params.add({'type': -1});
    }
    params[int.parse(i)] = {'type': 0, 'value': double.parse(v)};
  }
  final fx = FmodModel(bank: '').effect({
    'kind': 'builtin',
    'guid': 'fx',
    'dspType': type,
    'parameters': params,
  });
  final dsp = fx is DspEffect ? createDsp(fx) : null;
  if (dsp == null) throw ArgumentError('no DSP for type $type');
  final w = WavWriter(pos[0]);
  for (var at = 0; at < input.length; at += 2048) {
    final n = ((input.length - at) ~/ 2).clamp(0, 1024);
    final block = Float32List.fromList(input.sublist(at, at + n * 2));
    dsp.process(block, n, mono: _inMono);
    w.add(block);
  }
  w.close();
}
