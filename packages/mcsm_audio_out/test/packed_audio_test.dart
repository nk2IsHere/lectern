@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final slice = convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';

  test('a packed overlay plays its voice lines from its archive', () {
    final voice = sliceGameFile(slice, 'audio/voice/367345665.mp3')!;
    final tmp = Directory.systemTemp.createTempSync('packed_audio').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    for (final form in ['folder', 'packed']) {
      File('$tmp/$form/ep/metadata.yml')
        ..createSync(recursive: true)
        ..writeAsStringSync('# an episode\n');
      File('$tmp/$form/ep/audio/voice/Line.mp3')
        ..createSync(recursive: true)
        ..writeAsBytesSync(voice.bytes());
    }
    packOverlay('$tmp/packed/ep');
    final path = sliceDiskPath('$tmp/packed/ep', 'audio/voice/Line.mp3');
    expect(path, '$tmp/packed/ep/audio/voice/Line.mp3');
    expect(soundExists(path), isFalse);
    mapSliceAudio('$tmp/packed/ep');
    expect(soundExists(path), isTrue);
    expect(
      decodeAudioFile(path).samples,
      decodeAudioFile('$tmp/folder/ep/audio/voice/Line.mp3').samples,
    );
  }, skip: skip);

  test('a bank of another packed overlay plays its samples from its '
      'archive', () {
    final voice = sliceGameFile(slice, 'audio/voice/367345665.mp3')!;
    final tmp = Directory.systemTemp.createTempSync('packed_bank').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    for (final form in ['folder', 'packed']) {
      File('$tmp/$form/season/metadata.yml')
        ..createSync(recursive: true)
        ..writeAsStringSync('# a season\n');
      File('$tmp/$form/season/audio/banks/Common/Tutorial.mp3')
        ..createSync(recursive: true)
        ..writeAsBytesSync(voice.bytes());
    }
    packOverlay('$tmp/packed/season');
    final bank = sliceDiskPath('$tmp/packed/season', 'audio/banks/Common');
    final path = '$bank/Tutorial.mp3';
    expect(soundExists(path), isFalse);
    mapBankAudio(['$tmp/folder/season/audio/banks/Common', bank]);
    expect(soundExists(path), isTrue);
    expect(
      decodeAudioFile(path).samples,
      decodeAudioFile(
        '$tmp/folder/season/audio/banks/Common/Tutorial.mp3',
      ).samples,
    );
  }, skip: skip);
}
