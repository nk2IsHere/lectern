@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:test/test.dart';

/// A duster pass's read-back as the runner delivers it (the frame builder's
/// enlightenDustBuffer: one name per system, scene and light, whatever the
/// update): the words, then the words' bytes and the update in the buffer's
/// last two words. The player's reader posts the words alone with that
/// update, as it did when the update was in the name.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no S2 slice at $slice'
      : false;

  test('the read-back gives its words and the update it was due at', () {
    final view = GameView(SliceIndex(slice));
    final got = <InputOp>[];
    view.onInput = got.add;
    final words = Uint8List.fromList([for (var i = 0; i < 12; i++) i + 1]);
    final bytes = Uint8List(words.length + 8)..setAll(0, words);
    ByteData.sublistView(bytes)
      ..setUint32(words.length, words.length, Endian.little)
      ..setUint32(words.length + 4, 4321, Endian.little);
    enlightenReadBack(view)('enlightenDust|2|adv_x.scene|light|a', bytes);
    expect(got, hasLength(1));
    final op = got.single as DusterOp;
    expect(op.system, 2);
    expect(op.scene, 'adv_x.scene');
    expect(op.light, 'light|a');
    expect(op.at, 4321);
    expect(op.words, words);
  }, skip: skip);
}
