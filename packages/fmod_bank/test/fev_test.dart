import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

import 'support/fev_writer.dart';
import 'support/fsb5_writer.dart';

void main() {
  final bankGuid = guidBytes(0x981d20d4, 0x717b, 0x4c42, [
    0x86,
    0x49,
    0x8a,
    0xfe,
    0xf1,
    0xf3,
    0x06,
    0x98,
  ]);
  final eventGuid = guidBytes(0x01020304, 0x0506, 0x0708, [
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
  ]);

  Uint8List bank({required bool withFsb}) {
    final fsb = writeFsb5(
      codec: 15,
      samples: [
        (
          rate: 48000,
          channels: 1,
          numSamples: 10,
          data: Uint8List(32),
          chunks: [],
          name: 'snd',
        ),
      ],
    );
    // Build once to learn where the SND body lands, then point SNDH at it.
    Uint8List build(int fsbOffset) => riff([
      chunk('FMT ', [...u32(63), ...u32(59)]),
      list('PROJ', [
        chunk('BNKI', [...bankGuid, 0, 0, 0, 0]),
        chunk('SNDH', [
          ...u32(0x00080003),
          ...u32(fsbOffset),
          ...u32(withFsb ? fsb.length : 0),
        ]),
        chunk('STDT', [1, 2, 3]), // odd size: a pad byte follows
        chunk('STBL', []),
      ]),
      list('EVNT', [
        chunk('EVTB', [...eventGuid, 0, 0]),
      ]),
      if (withFsb) chunk('SND ', [0, 0, 0, 0, ...fsb]),
    ]);
    final probe = build(0);
    if (!withFsb) return probe;
    final at = String.fromCharCodes(probe).indexOf('SND ') + 8 + 4;
    return build(at);
  }

  test('FEV walk honours RIFF padding; FMT, BNKI, EVTB read', () {
    final b = FevBank.parse(bank(withFsb: false));
    expect(b.formatVersion, (63, 59));
    expect(b.bankGuid, '981d20d4-717b-4c42-8649-8afef1f30698');
    expect(b.eventGuids, ['01020304-0506-0708-090a-0b0c0d0e0f10']);
    expect(b.chunk('LIST(PROJ)/STDT'), [1, 2, 3]);
    expect(
      b.chunk('LIST(PROJ)/STBL'),
      isEmpty,
      reason: 'found after the odd STDT',
    );
    expect(b.fsb, isNull);
  });

  test('SNDH locates the FSB5 in the SND chunk', () {
    final b = FevBank.parse(bank(withFsb: true));
    expect(b.fsb!.samples.single.name, 'snd');
  });

  test('not a FEV RIFF throws', () {
    expect(() => FevBank.parse(Uint8List(16)), throwsFormatException);
  });

  test('a LIST shorter than its type tag throws FormatException', () {
    expect(
      () => FevBank.parse(
        riff([
          chunk('LIST', [1, 2]),
        ]),
      ),
      throwsFormatException,
    );
  });
}
