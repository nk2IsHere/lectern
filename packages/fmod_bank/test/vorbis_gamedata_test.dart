@Tags(['gamedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  final ffprobe = Process.runSync('which', ['ffprobe']).exitCode == 0;

  test(
    'S1 bank Vorbis samples remux to Ogg that ffmpeg decodes at the right length',
    () {
      final vfs = GameVfs.mount(
        GameInstall.open(dir!, seasons: baseProfiles()),
      );
      final e = vfs.resolve('101.bank')!;
      final bank = e.open().read(0, e.entry.size);
      vfs.close();
      var at = -1;
      for (var o = 0; o + 4 <= bank.length; o++) {
        if (bank[o] == 0x46 &&
            bank[o + 1] == 0x53 &&
            bank[o + 2] == 0x42 &&
            bank[o + 3] == 0x35) {
          at = o;
          break;
        }
      }
      final fsb = Fsb5.parse(Uint8List.sublistView(bank), offset: at);
      expect(fsb.codec, 15);
      final tmp = Directory.systemTemp.createTempSync('ogg');
      try {
        for (final s in fsb.samples.take(5)) {
          final ogg = vorbisToOgg(s, name: s.name ?? '${s.index}');
          if (!ffprobe) continue;
          final f = File('${tmp.path}/${s.index}.ogg')..writeAsBytesSync(ogg);
          final decode = Process.runSync('ffmpeg', [
            '-v',
            'error',
            '-i',
            f.path,
            '-f',
            'null',
            '-',
          ]);
          expect(decode.exitCode, 0, reason: '${s.name}: ${decode.stderr}');
          expect(
            '${decode.stderr}'.trim(),
            isEmpty,
            reason: '${s.name} decode errors',
          );
          final probe = Process.runSync('ffprobe', [
            '-v',
            'error',
            '-show_entries',
            'format=duration',
            '-of',
            'csv=p=0',
            f.path,
          ]);
          expect(
            double.parse('${probe.stdout}'.trim()),
            closeTo(s.numSamples / s.frequency, 0.05),
            reason: '${s.name}',
          );
        }
      } finally {
        tmp.deleteSync(recursive: true);
      }
    },
    skip: dir == null ? 'no s1 install' : false,
  );
}
