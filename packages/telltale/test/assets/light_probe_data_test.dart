import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import '../support/probe_bytes.dart';

void main() {
  test('parses name, version, counts and the raw blob (72T + 80P)', () {
    final d = LightProbeData.parse(probeBytes(t: 2, p: 3));
    expect(d.version, 1);
    expect(d.tetrahedraCount, 2);
    expect(d.probeCount, 3);
    expect(d.blob.length, 72 * 2 + 80 * 3);
    expect(d.blob[1], 1);
  });

  test('a version other than 1, a short blob or non-zero trailing bytes is a '
      'format error', () {
    expect(
      () => LightProbeData.parse(probeBytes(version: 2)),
      throwsA(isA<TelltaleFormatError>()),
    );
    final short = probeBytes();
    expect(
      () => LightProbeData.parse(
        Uint8List.sublistView(short, 0, short.length - 1),
      ),
      throwsA(isA<TelltaleFormatError>()),
    );
    final tail = probeBytes(trailing: 2)
      ..[probeBytes(trailing: 2).length - 1] = 7;
    expect(
      () => LightProbeData.parse(tail),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
}
