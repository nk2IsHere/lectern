import 'dart:io';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('keys are 55 bytes and differ only at 9, 21, 33, 45', () {
    final a = GameProfile.s1.key, b = GameProfile.s2.key;
    expect(a.length, 55);
    expect(b.length, 55);
    final diff = [
      for (var i = 0; i < 55; i++)
        if (a[i] != b[i]) i,
    ];
    expect(diff, [9, 21, 33, 45]);
  });

  group('GameInstall.open', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('inst'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('detects S2 by executable and lists archives/lua sorted', () {
      File('${dir.path}/Minecraft2.exe').writeAsBytesSync([0]);
      Directory('${dir.path}/Archives').createSync();
      for (final n in [
        'b.ttarch2',
        'a.ttarch2',
        '_resdesc_50_X.lua',
        '_rescdesc_50_version_1.lua',
        'n.txt',
      ]) {
        File('${dir.path}/Archives/$n').writeAsBytesSync([0]);
      }
      final inst = GameInstall.open(dir.path);
      expect(inst.profile, same(GameProfile.s2));
      expect(inst.archivePaths().map(baseName), ['a.ttarch2', 'b.ttarch2']);
      expect(inst.resdescPaths().map(baseName), ['_resdesc_50_X.lua']);
      expect(inst.luaPaths(), hasLength(2));
    });

    test('rejects a directory without a known executable', () {
      expect(() => GameInstall.open(dir.path), throwsArgumentError);
    });
  });
}
