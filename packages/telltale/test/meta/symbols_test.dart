import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  group('demangleRtti', () {
    final cases = {
      '.?AVD3DMesh@@': 'class D3DMesh',
      '.?AUT3MeshBatch@@': 'struct T3MeshBatch',
      '.?AV?\$Handle@VD3DMesh@@@@': 'class Handle<class D3DMesh>',
      '.?AV?\$DCArray@H@@': 'class DCArray<int>',
      '.?AVSample@?\$KeyframedValue@M@@': 'class KeyframedValue<float>::Sample',
      '.?AW4Mode@Foo@@': 'enum Foo::Mode',
      '.?AV?\$SArray@H\$02@@': 'class SArray<int,3>',
      '.?AV?\$Map@VString@@V1@U?\$less@VString@@@std@@@@':
          'class Map<class String,class String,struct std::less<class String>>',
      '.?AV?\$DCArray@_N@@': 'class DCArray<bool>',
      '.?AV?\$DCArray@PEAVFoo@@@@': 'class DCArray<class Foo *>',
    };
    cases.forEach(
      (input, expected) =>
          test(input, () => expect(demangleRtti(input), expected)),
    );
    test(
      'unsupported returns null',
      () => expect(demangleRtti('.?AV?\$X@\$\$A6AXXZ@@'), isNull),
    );
  });

  test('normalizeTypeName', () {
    expect(normalizeTypeName('class Handle<class D3DMesh>'), 'Handle<D3DMesh>');
    expect(
      normalizeTypeName(
        'class Map<class String,class String,struct std::less<class String>>',
      ),
      'Map<String,String,less<String>>',
    );
    expect(normalizeTypeName('unsigned __int64'), 'unsigned__int64');
  });

  test('fromExecutable harvests RTTI names and plain strings', () {
    final exe = Uint8List.fromList([
      ...'xx.?AV?\$Handle@VD3DMesh@@@@'.codeUnits, 0, //
      ...'..PropertySet'.codeUnits, 0,
    ]);
    final t = SymbolTable.fromExecutable(exe);
    expect(t.lookup(crc64OfName('Handle<D3DMesh>')), 'Handle<D3DMesh>');
    expect(t.lookup(crc64OfName('PropertySet')), 'PropertySet');
    expect(t.lookup(crc64OfName('int')), 'int');
  });
}
