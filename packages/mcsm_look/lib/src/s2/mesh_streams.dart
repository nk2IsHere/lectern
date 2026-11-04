import 'dart:convert';
import 'dart:typed_data';

/// One vertex attribute of an S2 mesh as stored (formats/telltale/visual/
/// meshes.md "Vertex attributes"): semantic name (`position`, `normal`,
/// `tangent`, `blendWeight`, `blendIndex`, `color`, `texCoord`), stored
/// format (`f32x3`, `sn16x2`, …), set, buffer and byte offset.
class S2MeshAttribute {
  S2MeshAttribute(
    this.semantic,
    this.format,
    this.set,
    this.buffer,
    this.offset,
  );
  final String semantic, format;
  final int set, buffer, offset;

  /// The D3D semantic the exe's input layout names it by
  /// (formats/s2/shaders.md: a shader's attributes carry these).
  String get d3dSemantic => switch (semantic) {
    'position' => 'POSITION',
    'normal' => 'NORMAL',
    'tangent' => 'TANGENT',
    'blendWeight' => 'BLENDWEIGHT',
    'blendIndex' => 'BLENDINDICES',
    'color' => 'COLOR',
    _ => 'TEXCOORD',
  };
}

class S2MeshBatch {
  S2MeshBatch(this.json)
    : shadow = json['shadow'] as bool,
      startIndex = json['startIndex'] as int,
      numIndices = json['numIndices'] as int,
      minVert = json['minVert'] as int,
      maxVert = json['maxVert'] as int,
      material = json['material'] as int;
  final Map<String, Object?> json;
  final bool shadow;
  final int startIndex, numIndices, minVert, maxVert, material;
}

/// An S2 mesh's vertex state as shipped (`meshes/<stem>.s2vtx`, written by
/// mcsm_convert's encodeMeshStreamsS2).
class S2MeshStreams {
  S2MeshStreams._(this.header, this._bytes, this._payload);

  final Map<String, Object?> header;
  final Uint8List _bytes;
  final int _payload;

  static const _magic = 0x5632534d;

  static S2MeshStreams parse(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    if (bytes.length < 12 || bd.getUint32(0, Endian.little) != _magic) {
      throw const FormatException('not an S2 mesh-stream file');
    }
    final n = bd.getUint32(8, Endian.little);
    final header =
        jsonDecode(utf8.decode(Uint8List.sublistView(bytes, 12, 12 + n)))
            as Map<String, Object?>;
    final payload = (12 + n + 15) & ~15;
    return S2MeshStreams._(header, bytes, payload);
  }

  String get name => header['name'] as String;
  int get vertexCount => header['vertexCount'] as int;

  late final List<S2MeshAttribute> attributes = [
    for (final a in (header['attributes'] as List).cast<Map>())
      S2MeshAttribute(
        a['semantic'] as String,
        a['format'] as String,
        a['set'] as int,
        a['buffer'] as int,
        a['offset'] as int,
      ),
  ];

  late final List<S2MeshBatch> batches = [
    for (final b in (header['batches'] as List).cast<Map<String, Object?>>())
      S2MeshBatch(b),
  ];

  /// Each mesh material's internal-resource handle (hex), by material index.
  late final List<String> materialHandles = [
    for (final m in (header['materials'] as List).cast<Map>())
      m['handle'] as String,
  ];

  late final List<String> bones = (header['bones'] as List).cast<String>();
  bool get skinned => bones.isNotEmpty;

  /// Texture coordinate set → (scale x, scale y, offset x, offset y).
  late final Map<int, List<double>> uvTransforms = {
    for (final MapEntry(key: k, value: v)
        in (header['uvTransforms'] as Map).entries)
      int.parse(k as String): [
        for (final x in v as List) (x as num).toDouble(),
      ],
  };

  List<double> _vec(String k) => [
    for (final x in header[k] as List) (x as num).toDouble(),
  ];
  List<double> get positionScale => _vec('positionScale');
  List<double> get positionOffset => _vec('positionOffset');
  List<double> get positionWScale => _vec('positionWScale');

  /// The mesh's bounds as its T3MeshData stores them: box min then max,
  /// sphere centre then radius; null in slices made before they were kept.
  List<double>? get boundingBox =>
      header['boundingBox'] == null ? null : _vec('boundingBox');
  List<double>? get boundingSphere =>
      header['boundingSphere'] == null ? null : _vec('boundingSphere');

  /// Vertex buffer [k]: (stride, bytes as stored).
  (int, Uint8List) vertexBuffer(int k) {
    final v = (header['vertexBuffers'] as List)[k] as Map;
    final at = _payload + (v['offset'] as int);
    return (
      v['stride'] as int,
      Uint8List.sublistView(_bytes, at, at + (v['size'] as int)),
    );
  }

  int get vertexBufferCount => (header['vertexBuffers'] as List).length;

  /// Index buffer [k] (0 default batches, 1 shadow batches) as stored U16.
  Uint8List indexBuffer(int k) {
    final v = (header['indexBuffers'] as List)[k] as Map;
    final at = _payload + (v['offset'] as int);
    return Uint8List.sublistView(_bytes, at, at + 2 * (v['count'] as int));
  }

  S2MeshAttribute? attribute(String d3dSemantic, int index) {
    for (final a in attributes) {
      if (a.d3dSemantic == d3dSemantic && a.set == index) return a;
    }
    return null;
  }
}
