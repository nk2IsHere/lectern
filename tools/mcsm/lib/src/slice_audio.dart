import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';

import 'util.dart';

/// A Telltale sound-event symbol: `crc64("{guid}")` (docs/formats/audio.md).
int telltaleEventSymbol(String guid) => crc64OfName('{$guid}');

/// A voice `.wav` (single-sample FSB5) → (extension, bytes): MPEG → mp3, Vorbis → ogg.
(String, Uint8List) convertVoice(Uint8List wav, String name) {
  final fsb = Fsb5.parse(wav);
  if (fsb.samples.length != 1) {
    throw FormatException('voice $name holds ${fsb.samples.length} samples');
  }
  return _sample(fsb.codec, fsb.samples.single, name);
}

(String, Uint8List) _sample(int codec, Fsb5Sample s, String name) =>
    switch (codec) {
      11 => ('mp3', mpegToMp3(s.data).bytes),
      15 => ('ogg', vorbisToOgg(s, name: name)),
      _ => throw FormatException('$name: FSB5 codec $codec is not converted'),
    };

/// A bank's sample files and its `bank.json` record (events named through [strings]).
({Map<String, Object?> json, List<(String, Uint8List)> files}) convertBank(
  Uint8List bytes,
  String bankName,
  StringTable? strings,
) {
  final bank = FevBank.parse(bytes);
  final fsb = bank.fsb;
  final files = <(String, Uint8List)>[];
  final samples = <Map<String, Object?>>[];
  final used = <String>{};
  for (final s in fsb?.samples ?? const <Fsb5Sample>[]) {
    final base = safeFileName(s.name ?? 'sample_${s.index}');
    var file = base;
    for (var k = 2; !used.add(file.toLowerCase()); k++) {
      file = '${base}_$k';
    }
    final entry = <String, Object?>{
      'index': s.index,
      'name': s.name,
      'channels': s.channels,
      'rate': s.frequency,
      'numSamples': s.numSamples,
    };
    try {
      final (ext, data) = _sample(
        fsb!.codec,
        s,
        '$bankName#${s.name ?? s.index}',
      );
      files.add(('$file.$ext', data));
      entry['file'] = '$file.$ext';
    } on FormatException catch (e) {
      entry['error'] = e.message;
    }
    samples.add(entry);
  }
  final (major, minor) = bank.formatVersion;
  return (
    json: {
      'source': bankName,
      'formatVersion': [major, minor],
      'guid': bank.bankGuid,
      'path': bank.bankGuid == null ? null : strings?.pathOf(bank.bankGuid!),
      'events': [
        for (final g in bank.eventGuids)
          {'guid': g, 'path': strings?.pathOf(g)},
      ],
      'samples': samples,
    },
    files: files,
  );
}
