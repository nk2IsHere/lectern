import 'dart:convert';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

const boot = '''
local set = {}
set.name = "Boot"
set.setName = "Boot"
set.logicalName = "<Boot>"
set.logicalDestination = "<>"
set.priority = 10
set.localDir = _currentDirectory
set.enableMode = "bootable"
set.version = "trunk"
set.descriptionPriority = 0
set.gameDataPriority = 0
set.localDirIncludeOnly = nil
set.localDirIncludeBase = true
set.localDirExclude = 
{
    "_dev/"
}
set.gameDataArchives = 
{
    _currentDirectory .. "MCSM_pc_Boot_data.ttarch2",
    _currentDirectory .. "MCSM_pc_Boot_ms.ttarch2",
}
-- comment
RegisterSetDescription(set)
''';

void main() {
  final cipher = Blowfish(List.generate(55, (i) => i + 7), telltale: true);

  test('source descriptor becomes an ArchiveSet', () {
    final sets = readResdesc(
      Uint8List.fromList(utf8.encode(boot.replaceAll('\n', '\r\n'))),
      cipher,
      descriptor: '_resdesc_50_Boot.lua',
    );
    final s = sets.single;
    expect(s.name, 'Boot');
    expect(s.logicalName, '<Boot>');
    expect(s.logicalDestination, '<>');
    expect(s.priority, 10);
    expect(s.enableMode, EnableMode.bootable);
    expect(s.archives, [
      'MCSM_pc_Boot_data.ttarch2',
      'MCSM_pc_Boot_ms.ttarch2',
    ]);
    expect(s.descriptor, '_resdesc_50_Boot.lua');
  });

  test('setName names the resource set a description joins (patches)', () {
    final patch = boot
        .replaceFirst('set.name = "Boot"', 'set.name = "PC_P_J101"')
        .replaceFirst('set.setName = "Boot"', 'set.setName = "JesseMale101"')
        .replaceFirst(
          'set.logicalName = "<Boot>"',
          'set.logicalName = "<PC_P_J101>"',
        );
    final s = readResdesc(
      Uint8List.fromList(utf8.encode(patch)),
      cipher,
      descriptor: '_resdesc_50_PC_P_J101.lua',
    ).single;
    expect(s.name, 'PC_P_J101');
    expect(s.setName, 'JesseMale101');
    // Without setName (legacy), the set is named after the description.
    final legacy = readResdesc(
      Uint8List.fromList(
        utf8.encode(boot.replaceFirst('set.setName = "Boot"\n', '')),
      ),
      cipher,
      descriptor: '_resdesc_50_Boot.lua',
    ).single;
    expect(legacy.setName, 'Boot');
  });

  test('negative priorities and LEo-encrypted descriptors', () {
    final src = boot.replaceFirst('set.priority = 10', 'set.priority = -8888');
    final file = Uint8List.fromList([
      0x1B, 0x4C, 0x45, 0x6F, //
      ...cipher.encrypt(Uint8List.fromList(utf8.encode(src))),
    ]);
    expect(readResdesc(file, cipher, descriptor: 'x').single.priority, -8888);
  });

  test('unknown statement is a format error with the descriptor name', () {
    expect(
      () => evalResdescSource(
        'local set = {}\nfor i=1,2 do end',
        source: 'bad.lua',
      ),
      throwsA(
        isA<TelltaleFormatError>().having((e) => e.source, 'source', 'bad.lua'),
      ),
    );
  });

  test('missing gameDataArchives means a set with no archives', () {
    // Real descriptors (e.g. S1 _resdesc_50_Chinese102.lua) register sets
    // without game data.
    final sets = readResdesc(
      Uint8List.fromList(
        utf8.encode(
          boot.replaceAll(RegExp(r'set\.gameDataArchives[^}]*}'), ''),
        ),
      ),
      cipher,
      descriptor: 'd',
    );
    expect(sets.single.archives, isEmpty);
  });

  test('gameDataArchives of the wrong type is a format error', () {
    expect(
      () => readResdesc(
        Uint8List.fromList(
          utf8.encode(
            boot.replaceAll(
              RegExp(r'set\.gameDataArchives[^}]*}'),
              'set.gameDataArchives = "x"',
            ),
          ),
        ),
        cipher,
        descriptor: 'd',
      ),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
}
