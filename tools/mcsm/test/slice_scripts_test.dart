import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_tool/src/slice/exe_reg_table.dart';
import 'package:mcsm_tool/src/slice/slice_scripts.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('slicescripts'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'every mounted .lua: bytecode as .luac, source as .lua, with an index',
    () {
      final chunk = buildLua52Chunk(
        code: [iABC(31, 0, 1, 0)],
        constants: ['x'],
      );
      final src = Uint8List.fromList(utf8.encode('return 1\n'));
      final inst = buildFakeInstall(
        '${dir.path}/game',
        archives: {
          'base.ttarch2': {'A.lua': chunk, 'B.lua': src, 'c.prop': src},
        },
        resdescs: {
          '_resdesc_50_Base.lua': resdescSource(
            name: 'Base',
            priority: 0,
            mode: 'constant',
            archives: ['base.ttarch2'],
          ),
        },
      );
      final vfs = GameVfs.mount(inst, tolerant: true);
      addTearDown(vfs.close);
      final out = '${dir.path}/slice';
      final r = writeSliceScripts(vfs, inst.cipher, out);
      expect(r.count, 2);
      expect(File('$out/scripts/A.luac').readAsBytesSync(), chunk);
      expect(File('$out/scripts/B.lua').readAsBytesSync(), src);
      final index =
          jsonDecode(File('$out/scripts/index.json').readAsStringSync()) as Map;
      expect(index['A.lua'], {
        'file': 'A.luac',
        'chunkName': '=test',
        'archive': 'base.ttarch2',
        'sha256': sha256.convert(chunk).toString(),
      });
      expect((index['B.lua'] as Map)['file'], 'B.lua');
      expect((index['B.lua'] as Map)['chunkName'], isNull);
    },
  );

  test(
    'the registration scan finds push name; push fn; push eax; mov ecx; call register',
    () {
      // Two sites calling the register function and one decoy calling
      // elsewhere.
      final text = BytesBuilder();
      void site(int name, int fn, int target) {
        final at = 0x401000 + text.length;
        text.add([
          0x68,
          ..._le(name),
          0x68,
          ..._le(fn),
          0x50,
          0xB9,
          ..._le(0xe08318),
        ]);
        final callAt = 0x401000 + text.length;
        text.add([0xE8, ..._le(target - (callAt + 5))]);
        expect(at, isNonNegative);
      }

      site(0x500000, 0x4100aa, 0x401100);
      site(0x500010, 0x4100bb, 0x401100);
      site(0x500020, 0x4100cc, 0x402000);
      final strings = {
        0x500000: 'AgentFind',
        0x500010: 'Yield',
        0x500020: 'Decoy',
      };
      final names = scanRegistrations(
        text.toBytes(),
        0x401000,
        (va) => strings[va],
      );
      expect(names, ['AgentFind', 'Yield']);
    },
  );
}

List<int> _le(int v) => [
  v & 0xff,
  (v >> 8) & 0xff,
  (v >> 16) & 0xff,
  (v >> 24) & 0xff,
];
