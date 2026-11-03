import 'dart:convert';
import 'dart:typed_data';

/// A malformed or unsupported shader.
class DxbcError implements Exception {
  DxbcError(this.message);
  final String message;
  @override
  String toString() => 'DxbcError: $message';
}

/// The component type of a signature element.
enum DxComponentType { unknown, uint, sint, float }

/// One element of an input or output signature (`ISGN`, `OSGN`, `OSG5`).
class DxSignatureElement {
  const DxSignatureElement({
    required this.name,
    required this.semanticIndex,
    required this.systemValue,
    required this.componentType,
    required this.register,
    required this.mask,
    required this.usedMask,
    this.stream = 0,
  });
  final String name;
  final int semanticIndex;

  /// D3D_NAME: 0 none, 1 position, 2 clip distance, 6 vertex id, 8 instance
  /// id, 9 front face, 64 target, 65 depth, 66 coverage, …
  final int systemValue;
  final DxComponentType componentType;
  final int register;
  final int mask;

  /// For inputs the components read, for outputs those never written.
  final int usedMask;
  final int stream;

  @override
  String toString() => '$name$semanticIndex(r$register)';
}

/// A DXBC container: its chunks, signatures and the shader's token stream.
///
/// Layout [SRC d3d11TokenizedProgramFormat.hpp] [SRC D3D11 functional
/// specification]: `DXBC`, a 16-byte checksum, `u32 1, u32 size, u32 count`,
/// the chunk offsets, then chunks of `fourcc, u32 size, data`.
class DxbcContainer {
  DxbcContainer._(this.chunks, this.inputs, this.outputs, this.tokens);
  final Map<String, Uint8List> chunks;
  final List<DxSignatureElement> inputs;
  final List<DxSignatureElement> outputs;

  /// The `SHEX`/`SHDR` program as 32-bit tokens.
  final Uint32List tokens;

  static DxbcContainer parse(Uint8List bytes) {
    if (bytes.length < 32 || ascii.decode(bytes.sublist(0, 4)) != 'DXBC') {
      throw DxbcError('not a DXBC container');
    }
    final d = ByteData.sublistView(bytes);
    final count = d.getUint32(28, Endian.little);
    final chunks = <String, Uint8List>{};
    for (var k = 0; k < count; k++) {
      final o = d.getUint32(32 + 4 * k, Endian.little);
      final tag = ascii.decode(bytes.sublist(o, o + 4));
      final size = d.getUint32(o + 4, Endian.little);
      chunks[tag] = Uint8List.sublistView(bytes, o + 8, o + 8 + size);
    }
    final shex = chunks['SHEX'] ?? chunks['SHDR'];
    if (shex == null) throw DxbcError('no SHEX chunk');
    final tokens = Uint32List(shex.length ~/ 4);
    final sd = ByteData.sublistView(shex);
    for (var i = 0; i < tokens.length; i++) {
      tokens[i] = sd.getUint32(4 * i, Endian.little);
    }
    return DxbcContainer._(
      chunks,
      _signature(chunks['ISGN'], false),
      chunks.containsKey('OSG5')
          ? _signature(chunks['OSG5'], true)
          : _signature(chunks['OSGN'], false),
      tokens,
    );
  }

  /// `u32 count, u32 8`, then per element (OSG5 starts with `u32 stream`)
  /// `u32 nameOffset, u32 semanticIndex, u32 systemValue, u32 componentType,
  /// u32 register, u8 mask, u8 usedMask, u16 0`; names are offsets into the
  /// chunk.
  static List<DxSignatureElement> _signature(Uint8List? c, bool withStream) {
    if (c == null) return const [];
    final d = ByteData.sublistView(c);
    final n = d.getUint32(0, Endian.little);
    final size = withStream ? 28 : 24;
    return [
      for (var k = 0; k < n; k++)
        () {
          var o = 8 + size * k;
          final stream = withStream ? d.getUint32(o, Endian.little) : 0;
          if (withStream) o += 4;
          final nameAt = d.getUint32(o, Endian.little);
          var end = nameAt;
          while (c[end] != 0) {
            end++;
          }
          return DxSignatureElement(
            name: ascii.decode(c.sublist(nameAt, end)),
            semanticIndex: d.getUint32(o + 4, Endian.little),
            systemValue: d.getUint32(o + 8, Endian.little),
            componentType:
                DxComponentType.values[d.getUint32(o + 12, Endian.little) & 3],
            register: d.getUint32(o + 16, Endian.little),
            mask: c[o + 20],
            usedMask: c[o + 21],
            stream: stream,
          );
        }(),
    ];
  }
}
