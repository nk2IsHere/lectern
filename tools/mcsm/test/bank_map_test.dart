import 'package:mcsm_tool/src/slice/bank_map.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  const file = '_Project.soundeventbankmap';
  const mountedBanks = {'Master Bank.bank', 'Common.bank'};
  String? mounted(String b) => mountedBanks.contains(b) ? b : null;
  MetaObject map(List<(Object?, Object?)> entries) => MetaObject(
    'SoundEventBankMap',
    fields: {'mBankMap': MetaMap(entries), 'mbLoadAllBanksGlobally': true},
  );
  ({Set<String> banks, List<String> warnings}) run(Object? root) =>
      projectBanks(file, () => root, mounted);

  test('lists every mounted bank of every entry, once', () {
    final r = run(
      map([
        ('Minecraft', ['Master Bank', 'Common']),
        ('Other', ['Common']),
      ]),
    );
    expect(r.banks, {'Master Bank.bank', 'Common.bank'});
    expect(r.warnings, isEmpty);
  });

  test('no bank map in the mount: a warning, no banks', () {
    final r = projectBanks(null, () => fail('not read'), mounted);
    expect(r.banks, isEmpty);
    expect(r.warnings.single, contains('no $file'));
  });

  test('an unreadable bank map is a warning, not a throw', () {
    final r = projectBanks(
      file,
      () => throw const FormatException('bad'),
      mounted,
    );
    expect(r.banks, isEmpty);
    expect(r.warnings.single, allOf(contains(file), contains('unreadable')));
  });

  test('a wrong root class or a missing mBankMap is a warning', () {
    for (final root in [
      MetaObject('PropertySet'),
      MetaObject('SoundEventBankMap'),
      'text',
    ]) {
      final r = run(root);
      expect(r.banks, isEmpty);
      expect(r.warnings.single, contains('mBankMap'), reason: '$root');
    }
  });

  test('an empty map, or entries with empty lists, warn: no banks', () {
    for (final m in [
      map([]),
      map([('Minecraft', <Object?>[])]),
    ]) {
      final r = run(m);
      expect(r.banks, isEmpty);
      expect(r.warnings.single, contains('lists no mounted banks'));
    }
  });

  test('a listed bank missing from the mount is a warning per bank', () {
    final r = run(
      map([
        ('Minecraft', ['Master Bank', 'Common', 'Common Streaming']),
      ]),
    );
    expect(r.banks, {'Master Bank.bank', 'Common.bank'});
    expect(r.warnings, [
      '$file lists Common Streaming.bank, which isn\'t in this mount',
    ]);
  });
}
