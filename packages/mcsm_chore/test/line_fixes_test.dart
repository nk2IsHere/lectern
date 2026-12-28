import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show GameFile;
import 'package:test/test.dart';

/// A line from [from] to [to] that was timed for a recording of [length].
Map<String, Object?> _line(
  double from,
  double to, {
  double? length,
  String name = 'bbbb000000000007',
}) => resource(
  resName: name,
  typeCrc: TypeCrc.languageRes,
  resLength: length ?? to - from,
  blocks: [(from, to)],
  values: [
    kv('float', 'Time', [sample(from, 0.0), sample(to, 1.0)]),
    kv('float', 'contribution', [
      sample(from, 0.0),
      sample(from + 1e-4, 1.0),
      sample(to - 1e-4, 1.0),
      sample(to, 0.0),
    ]),
  ],
);

ChoreData _chore(
  List<Map<String, Object?>> lines, {
  List<String> by = const ['Jesse', 'Petra', 'Jesse'],
}) => ChoreData.fromJson(
  chore('c.chore', 10, lines, [
    for (final (i, _) in lines.indexed) (by[i], [i]),
  ]),
);

List<(double, double)> _keys(ResourceData r, String track) => [
  for (final k in r.controls[track]!.values.keys) (k.time, k.value! as double),
];

void main() {
  test('a line whose recording is longer than its time gets all of it', () {
    final c = _chore([_line(1, 3)]);
    expect(giveLinesTheirRecordings(c, (_) => 3), 1);
    final r = c.resources.single;
    expect(r.resLength, 3);
    expect(r.blocks, [(1.0, 4.0)]);
    expect(r.playsOut, isTrue);
    expect(_keys(r, 'Time'), [(1.0, 0.0), (4.0, 1.0)]);
    expect(_keys(r, 'contribution').last, (4.0, 0.0));
    expect(_keys(r, 'contribution')[2].$1, closeTo(4, 2e-4));
    expect(giveLinesTheirRecordings(c, (_) => 3), 0, reason: 'done once');
  });

  test('a line that loses half a second, one that was trimmed and one without '
      'words stay', () {
    expect(giveLinesTheirRecordings(_chore([_line(1, 3)]), (_) => 2.5), 0);
    final trimmed = _chore([_line(1, 3, length: 3)]);
    expect(giveLinesTheirRecordings(trimmed, (_) => 3), 0);
    expect(giveLinesTheirRecordings(_chore([_line(1, 3)]), (_) => null), 0);
  });

  test('a line fades out under the next one of another speaker', () {
    final c = _chore([_line(1, 3), _line(3.2, 5, name: 'bbbb000000000008')]);
    final n = giveLinesTheirRecordings(
      c,
      (name) => name.endsWith('7') ? 5 : 1.8,
    );
    expect(n, 1);
    final r = c.resources.first;
    expect(r.blocks.single.$2, closeTo(3.2 + lineOverlap, 1e-9));
    expect(r.resLength, 5);
    final keys = _keys(r, 'contribution');
    expect(keys.last.$1, closeTo(4, 1e-9));
    expect(keys[keys.length - 2].$1, closeTo(3.85, 1e-9));
    expect(_keys(r, 'Time').last, (6.0, 1.0));
  });

  test('a line ends as the next one of its speaker begins', () {
    final c = _chore(
      [_line(1, 3), _line(3.5, 5, name: 'bbbb000000000008')],
      by: ['Jesse', 'Jesse'],
    );
    giveLinesTheirRecordings(c, (name) => name.endsWith('7') ? 5 : 1.5);
    expect(c.resources.first.blocks.single.$2, 3.5);
  });

  group('the length of a recording', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('voice_seconds'));
    tearDown(() => dir.deleteSync(recursive: true));
    GameFile file(List<int> bytes) =>
        GameFile.file((File('${dir.path}/v')..writeAsBytesSync(bytes)).path);

    test('of an MP3 file comes from its bit rate', () {
      // MPEG 1, layer 3, 48 kbit/s, 44.1 kHz.
      final b = Uint8List(12000)..setAll(0, [0xff, 0xfb, 0x30, 0xc4]);
      expect(voiceSeconds(file(b)), 2);
    });

    test('of an Ogg file comes from its last page', () {
      final b = Uint8List(300);
      final d = ByteData.sublistView(b);
      b.setAll(0, 'OggS'.codeUnits);
      d.setUint32(40, 48000, Endian.little);
      b.setAll(200, 'OggS'.codeUnits);
      d.setInt64(206, 72000, Endian.little);
      expect(voiceSeconds(file(b)), 1.5);
    });

    test('of another file is not known', () {
      expect(voiceSeconds(file(Uint8List(300))), isNull);
      expect(voiceSeconds(file(Uint8List(10))), isNull);
    });
  });
}
