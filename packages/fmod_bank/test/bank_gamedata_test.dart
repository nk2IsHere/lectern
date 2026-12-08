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
  FevBank bank(String name) {
    final e = vfs.resolve(name)!;
    return FevBank.parse(e.open().read(0, e.entry.size));
  }

  test('S1 strings bank: 8,799 paths by kind; its own GUID names it', () {
    final b = bank('Master Bank.strings.bank');
    final t = b.strings!;
    expect(t.entries, hasLength(8799));
    final kinds = <String, int>{};
    for (final e in t.entries) {
      final k = e.path.substring(0, e.path.indexOf(':/'));
      kinds[k] = (kinds[k] ?? 0) + 1;
    }
    expect(kinds, {
      'event': 8498,
      'snapshot': 175,
      'bus': 87,
      'bank': 30,
      'vca': 9,
    });
    expect(t.pathOf(b.bankGuid!), 'bank:/Master Bank.strings');
    expect(b.formatVersion, (63, 59));
  }, skip: dir == null ? 'no s1 install' : false);

  test('S1 101.bank: SNDH locates the FSB5; events listed; GUID named', () {
    final strings = bank('Master Bank.strings.bank').strings!;
    final b = bank('101.bank');
    expect(b.fsb!.codec, 15);
    expect(b.fsb!.samples, isNotEmpty);
    expect(strings.pathOf(b.bankGuid!), 'bank:/101');
    expect(b.eventGuids, isNotEmpty);
    final named = b.eventGuids.where((g) => strings.pathOf(g) != null).length;
    expect(named, greaterThan(b.eventGuids.length * 0.9));
  }, skip: dir == null ? 'no s1 install' : false);
}
