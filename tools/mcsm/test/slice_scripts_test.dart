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
    'every mounted .lua: bytecode as .luac with its view, source as .lua, with an index',
    () {
      // print("hi")
      final chunk = buildLua52Chunk(
        code: [
          iABC(6, 0, 0, 0x100),
          iABx(1, 1, 1),
          iABC(29, 0, 2, 1),
          iABC(31, 0, 1, 0),
        ],
        constants: ['print', 'hi'],
        lineInfo: true,
      );
      final stripped = buildLua52Chunk(
        code: [iABC(31, 0, 1, 0)],
        constants: ['x'],
      );
      final src = Uint8List.fromList(utf8.encode('return 1\n'));
      final inst = buildFakeInstall(
        '${dir.path}/game',
        archives: {
          'base.ttarch2': {
            'A.lua': chunk,
            'B.lua': src,
            'C.lua': stripped,
            'c.prop': src,
          },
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
      final r = writeSliceScripts(vfs, inst.cipher, out, views: true);
      expect(r.count, 3);
      expect(
        File('$out/scripts/view/A.lua').readAsStringSync(),
        'print("hi")\n',
      );
      expect(File('$out/scripts/view/C.lua').existsSync(), isFalse);
      expect(r.warnings, [startsWith('C.lua: no decompiled view')]);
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

  test('the x64 registration scan finds mov rdx; lea r9 name; lea r8 fn; '
      'lea rcx rec; jmp register', () {
    const textVa = 0x140001000;
    final text = BytesBuilder();
    // rip-relative displacement of a 7-byte instruction at [at] to [va].
    List<int> rel(int at, int va) => _le(va - (at + 7));
    void site(int name, int target) {
      final at = textVa + text.length;
      text.add([0x48, 0x8B, 0x15, ..._le(0x100)]);
      text.add([0x4C, 0x8D, 0x0D, ...rel(at + 7, name)]);
      text.add([0x4C, 0x8D, 0x05, ...rel(at + 14, 0x140400000)]);
      text.add([0x48, 0x8D, 0x0D, ...rel(at + 21, 0x141000000)]);
      text.add([0xE9, ..._le(target - (at + 33))]);
    }

    site(0x140d00000, 0x140150000);
    site(0x140d00010, 0x140150000);
    site(0x140d00020, 0x140160000);
    final strings = {
      0x140d00000: 'SceneAddWithOptions',
      0x140d00010: 'AgentFindInScene',
      0x140d00020: 'Decoy',
    };
    final names = scanRegistrationsX64(
      text.toBytes(),
      textVa,
      (va) => strings[va],
    );
    expect(names, ['AgentFindInScene', 'SceneAddWithOptions']);
  });
}

List<int> _le(int v) => [
  v & 0xff,
  (v >> 8) & 0xff,
  (v >> 16) & 0xff,
  (v >> 24) & 0xff,
];
