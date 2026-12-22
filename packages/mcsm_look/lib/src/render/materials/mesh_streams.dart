import 'dart:typed_data';

import 'json_members.dart';

/// One vertex attribute of an S2 mesh as stored (formats/telltale/visual/
/// meshes.md "Vertex attributes"): semantic name (`position`, `normal`,
/// `tangent`, `blendWeight`, `blendIndex`, `color`, `texCoord`), stored
/// format (`f32x3`, `sn16x2`, …), set, buffer and byte offset.
class MeshAttribute {
  MeshAttribute(this.semantic, this.format, this.set, this.buffer, this.offset);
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

class MeshBatch {
  MeshBatch(this.json)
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

/// An S2 mesh's vertex state as shipped: the buffers as stored, in the mesh's
/// glb under the mesh no node uses (mcsm_convert's withMeshStreams), read
/// back into the header the renderer works from.
class MeshStreams {
  MeshStreams._(this.header, this._head, this._payload, this._rest);

  /// Streams held in memory: [header] as a glb's (its buffers' offsets into
  /// [payload]), for meshes the renderer packs itself (S1's glTF meshes, as
  /// flutter_scene packs them for the look: the merge's M2).
  MeshStreams.packed(this.header, Uint8List payload)
    : _head = payload,
      _payload = 0,
      _rest = null;

  final Map<String, Object?> header;
  final int _payload;

  /// The glb as read: the whole file, or its head with [_rest] reading the
  /// whole file at the first buffer asked for.
  Uint8List _head;
  Uint8List Function()? _rest;

  /// Reads the glb again once [dropBytes] let its bytes go.
  Uint8List Function()? _reread;

  /// Lets the bytes go (a copy on the GPU holds the streams): a buffer
  /// asked for later is read again with [reread]; [dropBytes] again after
  /// such a read lets them go once more.
  void dropBytes([Uint8List Function()? reread]) {
    final r = reread ?? _reread;
    if (r == null) return;
    _reread = r;
    _rest = r;
    _head = Uint8List(0);
    _vertexBuffers.clear();
  }

  /// The glb bytes held now (the memory census).
  int get heldBytes => _head.length;

  Uint8List get _bytes {
    if (_rest case final rest?) {
      _rest = null;
      _head = rest();
    }
    return _head;
  }

  static const _glb = 0x46546c67;

  /// The members of a glb's JSON that [_header] reads. A mesh's materials
  /// are most of its JSON and are not decoded here.
  static const _headKeys = {'meshes', 'bufferViews', 'accessors'};
  static final _spent = Uint8List(0);

  /// The streams in [bytes], a glb or just its head (then [rest] reads the
  /// whole glb when a buffer is first asked for). [json]: the head's JSON
  /// when the caller decoded it already. [header]: the bytes' [headerOf]
  /// when the caller made it already.
  static MeshStreams parse(
    Uint8List bytes, {
    Map<String, Object?>? json,
    Map<String, Object?>? header,
    Uint8List Function()? rest,
  }) {
    final n = _jsonLength(bytes);
    // A head is spent once decoded: the first buffer asked for reads the
    // whole glb, and most meshes' never are (their bounds are stored).
    return MeshStreams._(
      header ??
          _header(json ?? decodeJsonMembers(bytes, 20, 20 + n, _headKeys)),
      rest == null ? bytes : _spent,
      28 + n,
      rest,
    );
  }

  /// The header of the streams in [bytes], a glb or its [headOf]. Holds only
  /// lists, maps, strings, numbers and booleans.
  static Map<String, Object?> headerOf(Uint8List bytes) {
    final n = _jsonLength(bytes);
    return _header(decodeJsonMembers(bytes, 20, 20 + n, _headKeys));
  }

  /// The head of glb [bytes], its first 20 bytes and its JSON, as a view.
  static Uint8List headOf(Uint8List bytes) =>
      Uint8List.sublistView(bytes, 0, 20 + _jsonLength(bytes));

  static int _jsonLength(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    if (bytes.length < 20 || bd.getUint32(0, Endian.little) != _glb) {
      throw const FormatException('not a glb');
    }
    return bd.getUint32(12, Endian.little);
  }

  static const _semantics = {
    'POSITION': 'position',
    'NORMAL': 'normal',
    'TANGENT': 'tangent',
    'BLENDWEIGHT': 'blendWeight',
    'BLENDINDEX': 'blendIndex',
    'COLOR': 'color',
    'TEXCOORD': 'texCoord',
  };

  /// The stored format's name from its glTF component type and width.
  static String _format(Map a) {
    final width = switch (a['type']) {
      'VEC2' => 2,
      'VEC3' => 3,
      _ => 4,
    };
    final norm = a['normalized'] == true;
    final base = switch (a['componentType']) {
      5126 => 'f32',
      5122 => norm ? 'sn16' : 's16',
      5123 => norm ? 'un16' : 'u16',
      5120 => norm ? 'sn8' : 's8',
      5121 => norm ? 'un8' : 'u8',
      _ => throw FormatException('component type ${a['componentType']}'),
    };
    return '${base}x$width';
  }

  static Map<String, Object?> _header(Map<String, Object?> json) {
    final meshes = (json['meshes'] as List? ?? const []).cast<Map>();
    final mesh = meshes.firstWhere(
      (m) => (m['name'] as String? ?? '').endsWith(' streams'),
      orElse: () => throw const FormatException('no stored streams'),
    );
    // A mesh with no batches (Ep205's skM1_lawrence_armor.d3dmesh) stores
    // no buffers: it reads as no streams and draws nothing.
    final views = (json['bufferViews'] as List? ?? const []).cast<Map>();
    final accessors = (json['accessors'] as List? ?? const []).cast<Map>();
    final extras = (mesh['extras'] as Map).cast<String, Object?>();
    final primitives = (mesh['primitives'] as List).cast<Map>().toList()
      ..sort(
        (a, b) =>
            ((a['extras'] as Map)['batch'] as int) -
            ((b['extras'] as Map)['batch'] as int),
      );

    final attributes = primitives.isEmpty
        ? const <String, int>{}
        : (primitives.first['attributes'] as Map).cast<String, int>();
    final vertexViews = {
      for (final i in attributes.values) accessors[i]['bufferView'] as int,
    }.toList()..sort();
    final indexViews = <bool, int>{
      for (final p in primitives)
        (p['extras'] as Map)['shadow'] as bool:
            accessors[p['indices'] as int]['bufferView'] as int,
    };
    return {
      ...extras,
      'vertexCount': attributes.isEmpty
          ? 0
          : accessors[attributes.values.first]['count'],
      'indexBuffers': [
        for (final shadow in const [false, true])
          if (indexViews[shadow] case final int v)
            {
              'offset': views[v]['byteOffset'] ?? 0,
              'count': (views[v]['byteLength'] as int) ~/ 2,
            },
      ],
      'vertexBuffers': [
        for (final v in vertexViews)
          {
            'offset': views[v]['byteOffset'] ?? 0,
            'stride': views[v]['byteStride'],
            'size': views[v]['byteLength'],
          },
      ],
      'attributes': [
        for (final MapEntry(:key, :value) in attributes.entries)
          () {
            final m = key == 'POSITION'
                ? RegExp(r'^(POSITION)()$').firstMatch(key)!
                : RegExp(r'^_STORED_([A-Z]+)_(\d+)$').firstMatch(key)!;
            final a = accessors[value];
            return {
              'semantic': _semantics[m[1]]!,
              'format': _format(a),
              'set': m[2]!.isEmpty ? 0 : int.parse(m[2]!),
              'buffer': vertexViews.indexOf(a['bufferView'] as int),
              'offset': a['byteOffset'] ?? 0,
            };
          }(),
      ],
      'batches': [
        for (final p in primitives)
          () {
            final e = (p['extras'] as Map).cast<String, Object?>();
            final i = accessors[p['indices'] as int];
            return {
              ...e,
              'startIndex': ((i['byteOffset'] as int?) ?? 0) ~/ 2,
              'numIndices': i['count'],
            };
          }(),
      ],
    };
  }

  String get name => header['name'] as String;
  int get vertexCount => header['vertexCount'] as int;

  late final List<MeshAttribute> attributes = [
    for (final a in (header['attributes'] as List).cast<Map>())
      MeshAttribute(
        a['semantic'] as String,
        a['format'] as String,
        a['set'] as int,
        a['buffer'] as int,
        a['offset'] as int,
      ),
  ];

  late final List<MeshBatch> batches = [
    for (final b in (header['batches'] as List).cast<Map<String, Object?>>())
      MeshBatch(b),
  ];

  /// Each mesh material's internal-resource handle (hex), by material index.
  late final List<String> materialHandles = [
    for (final m in (header['materials'] as List).cast<Map>())
      m['handle'] as String,
  ];

  late final List<String> bones = (header['bones'] as List).cast<String>();
  bool get skinned => bones.isNotEmpty;

  /// T3MeshData's flags; bit 0 marks a deformable (skinned) mesh, every
  /// mesh with bones in Ep201 and none without.
  late final int flags = (header['flags'] as int?) ?? 0;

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
  /// Read once (every frame's shadow scene asks); unmodifiable.
  late final List<double>? boundingBox = header['boundingBox'] == null
      ? null
      : List.unmodifiable(_vec('boundingBox'));
  late final List<double>? boundingSphere = header['boundingSphere'] == null
      ? null
      : List.unmodifiable(_vec('boundingSphere'));

  /// Each T3MeshBoneEntry's bind-pose sphere with its bone (16 hex digits):
  /// what a rig's self-shadow volume poses; null in slices made before
  /// they were kept.
  late final List<({String bone, List<double> sphere})>? boneSpheres =
      switch (header['boneBounds']) {
        final List l => List.unmodifiable([
          for (final e in l.cast<Map>())
            if (e['sphere'] case final List s)
              (
                bone: e['bone'] as String,
                sphere: List<double>.unmodifiable([
                  for (final x in s) (x as num).toDouble(),
                ]),
              ),
        ]),
        _ => null,
      };

  /// Whether any batch is a shadow batch.
  late final bool hasShadowBatches = batches.any((b) => b.shadow);

  /// Vertex buffer [k]: (stride, bytes as stored).
  /// Made once per buffer (perf: the header read, a record and a view per
  /// call; skinning asks per mesh each frame).
  (int, Uint8List) vertexBuffer(int k) =>
      _vertexBuffers[k] ??= _newVertexBuffer(k);

  final _vertexBuffers = <int, (int, Uint8List)>{};

  (int, Uint8List) _newVertexBuffer(int k) {
    final v = (header['vertexBuffers'] as List)[k] as Map;
    final at = _payload + (v['offset'] as int);
    return (
      v['stride'] as int,
      Uint8List.sublistView(_bytes, at, at + (v['size'] as int)),
    );
  }

  /// The place in the glb of its binary chunk, from which the header counts
  /// the offsets of its buffers.
  int get payloadStart => _payload;

  int get vertexBufferCount => (header['vertexBuffers'] as List).length;

  /// Vertex buffer [k]'s stride (its bytes not read).
  int vertexStride(int k) =>
      ((header['vertexBuffers'] as List)[k] as Map)['stride'] as int;

  /// Index buffer [k] (0 default batches, 1 shadow batches) as stored U16.
  Uint8List indexBuffer(int k) {
    final v = (header['indexBuffers'] as List)[k] as Map;
    final at = _payload + (v['offset'] as int);
    return Uint8List.sublistView(_bytes, at, at + 2 * (v['count'] as int));
  }

  MeshAttribute? attribute(String d3dSemantic, int index) {
    for (final a in attributes) {
      if (a.d3dSemantic == d3dSemantic && a.set == index) return a;
    }
    return null;
  }
}
