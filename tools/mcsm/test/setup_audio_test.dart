import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_tool/src/slice/slice_audio.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_bank_reuse'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final bank = Uint8List.fromList([1, 2, 3]);
  final strings = Uint8List.fromList([4, 5]);

  /// A converted bank's folder with two samples, one that failed, and its
  /// event model.
  String folder({String? source}) {
    final d = '${tmp.path}/Common';
    File('$d/b.ogg').createSync(recursive: true);
    File('$d/b.ogg').writeAsBytesSync([9]);
    File('$d/a.ogg').writeAsBytesSync([8]);
    File('$d/model.json').writeAsStringSync('{}');
    File('$d/events.json').writeAsStringSync('{"events": []}');
    File('$d/bank.json').writeAsStringSync(
      jsonEncode({
        'source': 'Common.bank',
        'samples': [
          {'index': 0, 'file': 'b.ogg'},
          {'index': 1, 'error': 'codec'},
          {'index': 2, 'file': 'a.ogg'},
        ],
        'eventModel': {'events': 0, 'problems': 2},
      }),
    );
    File(
      '$d/source.json',
    ).writeAsStringSync(source ?? bankSourceJson(bank, strings));
    return d;
  }

  test('a folder made from the same bank and strings is taken in the '
      "converter's order", () {
    final r = reusedBank(folder(), bank, strings)!;
    expect(
      [for (final (n, _) in r.files) n],
      ['b.ogg', 'a.ogg', 'model.json', 'events.json'],
    );
    expect(r.files.first.$2, [9]);
    expect(r.sampleErrors, 1);
    expect(r.eventProblems, 2);
    expect(r.modelError, isNull);
    expect(r.json['source'], 'Common.bank');
  });

  test('a folder made from other bytes or another converter is not taken', () {
    final d = folder();
    expect(reusedBank(d, Uint8List.fromList([1, 2]), strings), isNull);
    expect(reusedBank(d, bank, null), isNull);
    final old = jsonEncode({
      ...jsonDecode(bankSourceJson(bank, strings)) as Map,
      'converter': bankConverterVersion - 1,
    });
    expect(reusedBank(folder(source: old), bank, strings), isNull);
    expect(reusedBank('${tmp.path}/none', bank, strings), isNull);
  });
}
