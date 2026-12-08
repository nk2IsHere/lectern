import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  test('keys are 55 bytes and differ only at 9, 21, 33, 45', () {
    final a = baseProfile('s1').key, b = baseProfile('s2').key;
    expect(a.length, 55);
    expect(b.length, 55);
    final diff = [
      for (var i = 0; i < 55; i++)
        if (a[i] != b[i]) i,
    ];
    expect(diff, [9, 21, 33, 45]);
  });

  test('among finds a profile by its id in any case', () {
    expect(GameProfile.among(baseProfiles(), 'S2'), same(baseProfile('s2')));
    expect(() => GameProfile.among(baseProfiles(), 's9'), throwsArgumentError);
  });

  test('a record with an engine of no traced exe is refused', () {
    expect(TracedExe.of('minecraft2.exe'), TracedExe.minecraft2);
    expect(() => TracedExe.of('Other.exe'), throwsArgumentError);
    expect(baseProfile('s1').engine, TracedExe.gameApp);
    expect(baseProfile('s2').enlighten, isTrue);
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
      final inst = GameInstall.open(dir.path, seasons: baseProfiles());
      expect(inst.profile, same(baseProfile('s2')));
      expect(inst.archivePaths().map(baseName), ['a.ttarch2', 'b.ttarch2']);
      expect(inst.resdescPaths().map(baseName), ['_resdesc_50_X.lua']);
      expect(inst.luaPaths(), hasLength(2));
    });

    test('takes an explicit season when its exe is there', () {
      File('${dir.path}/Minecraft2.exe').writeAsBytesSync([0]);
      expect(
        GameInstall.open(dir.path, season: baseProfile('s2')).profile,
        same(baseProfile('s2')),
      );
      expect(
        () => GameInstall.open(dir.path, season: baseProfile('s1')),
        throwsArgumentError,
      );
    });

    test('rejects a directory without a known executable', () {
      expect(
        () => GameInstall.open(dir.path, seasons: baseProfiles()),
        throwsArgumentError,
      );
    });
  });
}
