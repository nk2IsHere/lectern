/// The check of cooked Vulkan shaders for uniform blocks that nothing reads.
library;

import 'dart:io';
import 'dart:typed_data';

/// Returns the shaders of the cooked bundles in [dir] (`*.shaderbundle.gz`
/// of a `vulkan` folder) whose SPIR-V declares a uniform block that it does
/// not read, by name. Such a block keeps its place in the pipeline's
/// descriptor layout while a draw binds only what the stage reads, and the
/// NVIDIA driver crashes on the missing dynamic offset.
List<String> unreadUniformBlocks(Directory dir) {
  final out = <String>[];
  for (final f in dir.listSync().whereType<File>()) {
    if (!f.path.endsWith('.shaderbundle.gz')) continue;
    final data = Uint8List.fromList(gzip.decode(f.readAsBytesSync()));
    final b = ByteData.sublistView(data);
    final root = _Table(b, b.getUint32(0, Endian.little));
    for (final shader in root.tables(0)) {
      final vulkan = shader.table(5);
      if (vulkan == null) continue;
      if (_unreadUniforms(vulkan.bytes(5)) > 0) out.add(shader.string(0));
    }
  }
  return out..sort();
}

/// The count of the uniform block variables of the SPIR-V [code] that no
/// instruction of a function reads.
int _unreadUniforms(Uint8List code) {
  if (code.length < 20) return 0;
  final w = ByteData.sublistView(code);
  final uniforms = <int>{}, used = <int>{};
  var inFunction = false;
  for (var p = 5 * 4; p + 4 <= code.length;) {
    final head = w.getUint32(p, Endian.little);
    final count = head >> 16, op = head & 0xffff;
    if (count == 0) break;
    int arg(int i) => w.getUint32(p + 4 * (1 + i), Endian.little);
    // OpVariable with the storage class Uniform.
    if (op == 59 && count > 3 && arg(2) == 2) uniforms.add(arg(1));
    // OpFunction.
    if (op == 54) inFunction = true;
    // OpLoad, OpStore, OpCopyMemory, OpAccessChain, OpInBoundsAccessChain,
    // OpPtrAccessChain, OpFunctionCall and OpInBoundsPtrAccessChain.
    if (inFunction && const {61, 62, 63, 65, 66, 67, 57, 70}.contains(op)) {
      for (var i = 0; i < count - 1; i++) {
        used.add(arg(i));
      }
    }
    p += 4 * count;
  }
  return uniforms.difference(used).length;
}

/// A table of a flatbuffer.
class _Table {
  _Table(this.b, this.at) : vtable = at - b.getInt32(at, Endian.little);
  final ByteData b;
  final int at, vtable;

  int? _field(int i) {
    final length = b.getUint16(vtable, Endian.little);
    final p = 4 + 2 * i;
    if (p >= length) return null;
    final offset = b.getUint16(vtable + p, Endian.little);
    return offset == 0 ? null : at + offset;
  }

  int _deref(int p) => p + b.getUint32(p, Endian.little);

  _Table? table(int i) {
    final p = _field(i);
    return p == null ? null : _Table(b, _deref(p));
  }

  List<_Table> tables(int i) {
    final p = _field(i);
    if (p == null) return const [];
    final v = _deref(p);
    final n = b.getUint32(v, Endian.little);
    return [for (var k = 0; k < n; k++) _Table(b, _deref(v + 4 + 4 * k))];
  }

  Uint8List bytes(int i) {
    final p = _field(i);
    if (p == null) return Uint8List(0);
    final v = _deref(p);
    final n = b.getUint32(v, Endian.little);
    return Uint8List.sublistView(b, v + 4, v + 4 + n);
  }

  String string(int i) => String.fromCharCodes(bytes(i));
}
