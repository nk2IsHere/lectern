import 'dart:convert';
import 'dart:typed_data';

import 'package:flat_buffers/flat_buffers.dart' as fb;
import 'package:mcsm_tool/src/slice/shader_bundle_split.dart';
import 'package:test/test.dart';

/// A bundle of one shader with a backend in every slot, each carrying a
/// uniform struct with a field, a texture, an input and some code.
Uint8List _bundle() {
  final b = fb.Builder();
  int backend(int tag) {
    final fname = b.writeString('data');
    b.startTable(8);
    b.addOffset(0, fname);
    b.addUint32(1, 10);
    b.addUint64(4, 16 * tag);
    final field = b.endTable();
    final fields = b.writeList([field]);
    final sname = b.writeString('BufferPost');
    b.startTable(6);
    b.addOffset(0, sname);
    b.addUint64(4, 16 * tag);
    b.addOffset(5, fields);
    final st = b.writeList([b.endTable()]);
    final tname = b.writeString('Sampler_sPostInput0');
    b.startTable(4);
    b.addOffset(0, tname);
    b.addUint64(3, tag);
    final tex = b.writeList([b.endTable()]);
    final iname = b.writeString('vsi0');
    b.startTable(9);
    b.addOffset(0, iname);
    b.addUint64(1, 0);
    b.addUint32(4, 9);
    final input = b.writeList([b.endTable()]);
    final code = b.writeListUint8([for (var k = 0; k < 8; k++) tag]);
    final entry = b.writeString('main');
    b.startTable(10);
    b.addUint8(0, 1);
    b.addOffset(1, entry);
    b.addOffset(2, input);
    b.addOffset(3, st);
    b.addOffset(4, tex);
    b.addOffset(5, code);
    return b.endTable();
  }

  final backends = [for (var t = 1; t <= 5; t++) backend(t)];
  final name = b.writeString('g0123');
  b.startTable(6);
  b.addOffset(0, name);
  for (var t = 0; t < 5; t++) {
    b.addOffset(t + 1, backends[t]);
  }
  final shaders = b.writeList([b.endTable()]);
  b.startTable(2);
  b.addOffset(0, shaders);
  b.addUint32(1, 2);
  b.finish(b.endTable(), 'IPSB');
  return b.buffer;
}

void main() {
  test('keeping every backend changes nothing', () {
    final x = _bundle();
    final all = keepShaderBundleBackends(x, shaderBundleBackends.keys.toSet());
    expect(
      jsonEncode(decodeShaderBundle(all)),
      jsonEncode(decodeShaderBundle(x)),
    );
  });

  test('a split keeps one backend whole and drops the rest', () {
    final x = _bundle();
    final whole = decodeShaderBundle(x) as List;
    final one =
        decodeShaderBundle(keepShaderBundleBackends(x, {'vulkan'})) as List;
    final shader = (one[0] as List)[0] as List;
    final orig = (whole[0] as List)[0] as List;
    expect(shader[0], orig[0]);
    expect([shader[1], shader[2], shader[3], shader[4]], everyElement(isNull));
    expect(jsonEncode(shader[5]), jsonEncode(orig[5]));
    expect(one[1], 2);
  });
}
