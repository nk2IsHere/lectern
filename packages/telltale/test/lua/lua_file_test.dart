import 'dart:convert';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final cipher = Blowfish(List.generate(55, (i) => i + 1), telltale: true);
  Uint8List cat(List<int> a, List<int> b) => Uint8List.fromList([...a, ...b]);
  final bytecode = Uint8List.fromList([
    ...lua52Header,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
  ]);
  final source = Uint8List.fromList(
    utf8.encode('local set = {}\r\nset.name = "Boot"\r\n'),
  );

  test('LEn: decrypt body, restore \\x1bLua header, same size', () {
    final file = cat([
      0x1B,
      0x4C,
      0x45,
      0x6E,
    ], cipher.encrypt(Uint8List.sublistView(bytecode, 4)));
    final d = decodeLua(file, cipher);
    expect(d.encryption, LuaEncryption.len);
    expect(d.form, LuaForm.bytecode);
    expect(d.bytes, bytecode);
  });

  test('LEo: decrypt body, drop magic', () {
    final file = cat([0x1B, 0x4C, 0x45, 0x6F], cipher.encrypt(source));
    final d = decodeLua(file, cipher);
    expect(d.encryption, LuaEncryption.leo);
    expect(d.form, LuaForm.source);
    expect(utf8.decode(d.bytes), utf8.decode(source));
  });

  test('plain source and plain bytecode pass through', () {
    expect(decodeLua(source, cipher).form, LuaForm.source);
    expect(decodeLua(bytecode, cipher).form, LuaForm.bytecode);
  });

  test('garbage LEo is a format error', () {
    // Encrypted zeros decrypt back to zeros: NUL bytes are neither bytecode nor text.
    final file = cat([0x1B, 0x4C, 0x45, 0x6F], cipher.encrypt(Uint8List(64)));
    expect(
      () => decodeLua(file, cipher, source: 'x.lua'),
      throwsA(
        isA<TelltaleFormatError>().having((e) => e.source, 'source', 'x.lua'),
      ),
    );
  });

  test('LEn that does not decrypt to Lua 5.2 is a format error', () {
    final file = cat([0x1B, 0x4C, 0x45, 0x6E], Uint8List(32));
    expect(() => decodeLua(file, cipher), throwsA(isA<TelltaleFormatError>()));
  });
}
