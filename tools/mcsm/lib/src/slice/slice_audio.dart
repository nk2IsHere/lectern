import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';

/// A Telltale sound-event symbol: `crc64("{guid}")` (docs/formats/audio.md).
int telltaleEventSymbol(String guid) => crc64OfName('{$guid}');

/// A voice `.wav` (single-sample FSB5) → mp3 (MPEG) or ogg (Vorbis), plus what the
/// container can't carry exactly: the original sample count, rate and channels (an mp3
/// is padded to whole frames), and the bytes dropped at the end of the stream.
({
  String ext,
  Uint8List bytes,
  int numSamples,
  int rate,
  int channels,
  int trailingBytes,
})
convertVoice(Uint8List wav, String name) {
  final fsb = Fsb5.parse(wav);
  if (fsb.samples.length != 1) {
    throw FormatException('voice $name holds ${fsb.samples.length} samples');
  }
  final s = fsb.samples.single;
  final (ext, bytes, trailing) = _sample(fsb.codec, s, name);
  return (
    ext: ext,
    bytes: bytes,
    numSamples: s.numSamples,
    rate: s.frequency,
    channels: s.channels,
    trailingBytes: trailing,
  );
}

(String, Uint8List, int) _sample(int codec, Fsb5Sample s, String name) {
  switch (codec) {
    case 11:
      final r = mpegToMp3(s.data, numSamples: s.numSamples);
      return ('mp3', r.bytes, r.trailingBytes);
    case 15:
      return ('ogg', vorbisToOgg(s, name: name), 0);
    default:
      throw FormatException('$name: FSB5 codec $codec is not converted');
  }
}

/// A bank converted by [convertBank]: its `bank.json` record, its files and
/// what did not convert.
typedef ConvertedBank = ({
  Map<String, Object?> json,
  List<(String, Uint8List)> files,
  int sampleErrors,
  String? modelError,
  int eventProblems,
});

/// The version of what [convertBank] writes. A change of its output raises
/// it, so that a bank converted before is converted again.
const bankConverterVersion = 1;

/// The record of a converted bank's source, `source.json` beside its files.
/// It holds the SHA-256 of the [bank] and of the [strings] bank that named
/// its events, and [bankConverterVersion].
String bankSourceJson(Uint8List bank, Uint8List? strings) => jsonEncode({
  'sha256': sha256.convert(bank).toString(),
  'strings': strings == null ? null : sha256.convert(strings).toString(),
  'converter': bankConverterVersion,
});

/// The bank converted before into [dir], when its `source.json` records
/// [bank], [strings] and this converter. Its files come in the order that
/// [convertBank] gives them. Null when the folder is missing or made from
/// other bytes.
ConvertedBank? reusedBank(String dir, Uint8List bank, Uint8List? strings) {
  try {
    if (File('$dir/source.json').readAsStringSync() !=
        bankSourceJson(bank, strings)) {
      return null;
    }
    final json = (jsonDecode(File('$dir/bank.json').readAsStringSync()) as Map)
        .cast<String, Object?>();
    final samples = (json['samples'] as List).cast<Map<String, Object?>>();
    final model = (json['eventModel'] as Map).cast<String, Object?>();
    final names = [
      for (final e in samples)
        if (e['file'] case final String f) f,
      if (!model.containsKey('error')) ...['model.json', 'events.json'],
    ];
    return (
      json: json,
      files: [for (final n in names) (n, File('$dir/$n').readAsBytesSync())],
      sampleErrors: samples.where((e) => e.containsKey('error')).length,
      modelError: model['error'] as String?,
      eventProblems: (model['problems'] as num?)?.toInt() ?? 0,
    );
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// A bank's sample files and its `bank.json` record (events named through [strings]).
({
  Map<String, Object?> json,
  List<(String, Uint8List)> files,
  int sampleErrors,
  String? modelError,
  int eventProblems,
})
convertBank(Uint8List bytes, String bankName, StringTable? strings) {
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
      final (ext, data, _) = _sample(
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
  // The event model (docs/formats/fmod-bank.md): the lossless chunk tree and the
  // resolved events. A model that fails leaves the samples in place.
  String? modelError;
  var eventProblems = 0;
  Map<String, Object?> eventModel;
  final fileOf = <int, String>{
    for (final e in samples)
      if (e['file'] case final String f) e['index'] as int: f,
  };
  try {
    final model = BankModel.parse(bytes);
    final resolved = resolveEvents(
      model,
      pathOf: strings?.pathOf,
      // No FSB: every waveform reference is then a problem, not silently fine.
      samples: fsb?.samples ?? const [],
      sampleFile: (i) => fileOf[i],
    );
    eventProblems = resolved.problems.length;
    files
      ..add(('model.json', utf8.encode(_json(model.toJson()))))
      ..add((
        'events.json',
        utf8.encode(
          _json({
            'events': resolved.events,
            'mixer': resolved.mixer,
            'problems': resolved.problems,
          }),
        ),
      ));
    eventModel = {
      'events': resolved.events.length,
      'tally': resolved.tally,
      'problems': eventProblems,
    };
  } on FormatException catch (e) {
    modelError = e.message;
    eventModel = {'error': e.message};
  } catch (e) {
    // Anything else from the model stage (a resolver bug, deep recursion) must not
    // cost the bank its samples either.
    modelError = '$e';
    eventModel = {'error': '$e'};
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
      'eventModel': eventModel,
    },
    files: files,
    sampleErrors: samples.where((e) => e.containsKey('error')).length,
    modelError: modelError,
    eventProblems: eventProblems,
  );
}

String _json(Object? v) => const JsonEncoder.withIndent(' ').convert(v);
