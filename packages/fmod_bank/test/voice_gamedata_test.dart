@Tags(['gamedata'])
library;

import 'package:fmod_bank/fmod_bank.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

void main() {
  final dir = gameDir('s1');
  late GameVfs vfs;
  // Without an install the tests skip and these do nothing.
  setUpAll(() {
    if (dir != null) {
      vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
    }
  });
  tearDownAll(() {
    if (dir != null) vfs.close();
  });

  test('S1 voice: single-sample FSB5 MPEG remuxes to whole frames', () {
    final voices = [
      for (final c in vfs.allCopies())
        if (c.first.name.toLowerCase().endsWith('.wav')) c.first.name,
    ]..sort();
    expect(voices.length, greaterThan(100));
    final step = voices.length ~/ 20;
    for (var i = 0; i < voices.length; i += step) {
      final e = vfs.resolve(voices[i])!;
      final src = e.open();
      final f = Fsb5.parse(src.read(0, e.entry.size));
      expect(f.codec, 11, reason: voices[i]);
      expect(f.samples, hasLength(1), reason: voices[i]);
      final s = f.samples.single;
      final r = mpegToMp3(s.data);
      expect(
        r.frames * r.samplesPerFrame,
        greaterThanOrEqualTo(s.numSamples),
        reason: voices[i],
      );
      expect(
        (r.frames - 2) * r.samplesPerFrame,
        lessThan(s.numSamples),
        reason: voices[i],
      );
    }
  }, skip: dir == null ? 'no s1 install' : false);
}
