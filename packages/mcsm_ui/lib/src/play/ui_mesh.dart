// A UI mesh of a season overlay (`meshes/<name>.glb`) as the play screens
// draw it: each textured primitive flattened to the mesh's x and y, the
// faces of a part with depth that turn away from the UI camera left out and
// the rest drawn far to near.
import 'dart:convert';
import 'dart:typed_data';

/// One textured part of a [UiMesh].
final class UiMeshPart {
  UiMeshPart(this.texture, this.positions, this.uvs, this.indices)
    : textureKey = texture == null ? null : 'tex.$texture';

  /// The texture's file stem, such as `ui_heartFull`, or null for a part
  /// drawn in a plain colour.
  final String? texture;

  /// The key of an item that gives the texture this part draws with now
  /// (a `texture` binding), '' while the game hides it.
  final String? textureKey;

  /// x and y of each vertex in the mesh's units, y up.
  final Float32List positions;

  /// u and v of each vertex, 0 to 1 across the texture.
  final Float32List uvs;

  /// Three vertices a face, far faces first.
  final Uint16List indices;
}

/// A UI mesh: its textured parts and their bounds in its own units. A mesh
/// without parts that the play screens can draw has only its bounds.
final class UiMesh {
  UiMesh(this.parts, this.minX, this.minY, this.maxX, this.maxY);

  final List<UiMeshPart> parts;
  final double minX, minY, maxX, maxY;
  double get width => maxX - minX;
  double get height => maxY - minY;

  /// Reads the glTF binary [bytes]. Returns null for bytes of another form.
  static UiMesh? parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 20 || data.getUint32(0, Endian.little) != 0x46546c67) {
      return null;
    }
    final jsonLength = data.getUint32(12, Endian.little);
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes.sublist(20, 20 + jsonLength)));
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final binAt = 20 + jsonLength + 8;
    if (binAt > bytes.length) return null;
    final bin = ByteData.sublistView(bytes, binAt);
    return _Reader(json, bin).mesh();
  }
}

final class _Reader {
  _Reader(this.json, this.bin);
  final Map json;
  final ByteData bin;

  List get _accessors => json['accessors'] as List? ?? const [];
  List get _views => json['bufferViews'] as List? ?? const [];

  UiMesh? mesh() {
    final parts = <UiMeshPart>[];
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final m in json['meshes'] as List? ?? const []) {
      for (final p in (m as Map)['primitives'] as List? ?? const []) {
        final prim = p as Map;
        final material = prim['material'];
        // A material without a texture is a plain colour, unless it only
        // masks (an alpha-tested one with nothing to test).
        if (material is! int || _masksOnly(material)) continue;
        final texture = _textureOf(material);
        final attrs = prim['attributes'] as Map? ?? const {};
        final pos = _floats(attrs['POSITION'], 3);
        if (pos == null) continue;
        final n = pos.length ~/ 3;
        final uv = _floats(attrs['TEXCOORD_0'], 2) ?? Float32List(n * 2);
        final idx = _indices(prim['indices'], n);
        for (final i in idx) {
          final x = pos[i * 3], y = pos[i * 3 + 1];
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
        final xy = Float32List(n * 2);
        for (var i = 0; i < n; i++) {
          xy[i * 2] = pos[i * 3];
          xy[i * 2 + 1] = pos[i * 3 + 1];
        }
        parts.add(UiMeshPart(texture, xy, uv, _facing(pos, idx)));
      }
    }
    if (minX > maxX && parts.isEmpty) {
      // A skinned mesh of S2's own vertex streams (the QTE arrows) has no
      // material here; its batches' boxes still give its bounds.
      for (final m in json['meshes'] as List? ?? const []) {
        for (final p in (m as Map)['primitives'] as List? ?? const []) {
          if ((p as Map)['extras'] case {
            'box': final List b,
          } when b.length == 6) {
            final v = [for (final e in b) (e as num).toDouble()];
            if (v[0] < minX) minX = v[0];
            if (v[1] < minY) minY = v[1];
            if (v[3] > maxX) maxX = v[3];
            if (v[4] > maxY) maxY = v[4];
          }
        }
      }
    }
    if (minX > maxX) return null;
    return UiMesh(parts, minX, minY, maxX, maxY);
  }

  Map? _material(int material) {
    final mats = json['materials'] as List? ?? const [];
    return material < mats.length ? mats[material] as Map : null;
  }

  bool _masksOnly(int material) {
    final m = _material(material);
    return m == null ||
        m['alphaMode'] == 'MASK' && _textureOf(material) == null;
  }

  String? _textureOf(int material) {
    final pbr = _material(material)?['pbrMetallicRoughness'] as Map?;
    final t = (pbr?['baseColorTexture'] as Map?)?['index'];
    if (t is! int) return null;
    final textures = json['textures'] as List? ?? const [];
    final source = t < textures.length ? (textures[t] as Map)['source'] : null;
    final images = json['images'] as List? ?? const [];
    if (source is! int || source >= images.length) return null;
    final uri = (images[source] as Map)['uri'];
    if (uri is! String) return null;
    final file = uri.split('/').last;
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }

  Float32List? _floats(Object? accessor, int width) {
    if (accessor is! int || accessor >= _accessors.length) return null;
    final a = _accessors[accessor] as Map;
    if (a['componentType'] != 5126) return null;
    final count = a['count'] as int;
    final view = _views[a['bufferView'] as int] as Map;
    final at =
        (view['byteOffset'] as int? ?? 0) + (a['byteOffset'] as int? ?? 0);
    final stride = view['byteStride'] as int? ?? width * 4;
    final out = Float32List(count * width);
    for (var i = 0; i < count; i++) {
      for (var c = 0; c < width; c++) {
        out[i * width + c] = bin.getFloat32(
          at + i * stride + c * 4,
          Endian.little,
        );
      }
    }
    return out;
  }

  Uint16List _indices(Object? accessor, int vertices) {
    if (accessor is! int || accessor >= _accessors.length) {
      return Uint16List.fromList([for (var i = 0; i < vertices; i++) i]);
    }
    final a = _accessors[accessor] as Map;
    final count = a['count'] as int;
    final view = _views[a['bufferView'] as int] as Map;
    final at =
        (view['byteOffset'] as int? ?? 0) + (a['byteOffset'] as int? ?? 0);
    final out = Uint16List(count);
    final wide = a['componentType'] == 5125;
    for (var i = 0; i < count; i++) {
      out[i] = wide
          ? bin.getUint32(at + i * 4, Endian.little)
          : bin.getUint16(at + i * 2, Endian.little);
    }
    return out;
  }

  /// The faces of [idx] that face the UI camera (+z, counter-clockwise),
  /// sorted far to near by their middle's z. All faces when none does, and
  /// all of a flat part, whose faces of either winding draw (the panic
  /// meter's squares right of the middle).
  static Uint16List _facing(Float32List pos, Uint16List idx) {
    var z0 = double.infinity, z1 = -double.infinity;
    for (final i in idx) {
      final z = pos[i * 3 + 2];
      if (z < z0) z0 = z;
      if (z > z1) z1 = z;
    }
    if (z1 - z0 <= 1e-6) return idx;
    final faces = <(double, int)>[];
    for (var f = 0; f + 2 < idx.length; f += 3) {
      final a = idx[f] * 3, b = idx[f + 1] * 3, c = idx[f + 2] * 3;
      final nz =
          (pos[b] - pos[a]) * (pos[c + 1] - pos[a + 1]) -
          (pos[b + 1] - pos[a + 1]) * (pos[c] - pos[a]);
      if (nz < 0) continue;
      faces.add(((pos[a + 2] + pos[b + 2] + pos[c + 2]) / 3, f));
    }
    if (faces.isEmpty) return idx;
    faces.sort((x, y) => x.$1.compareTo(y.$1));
    final out = Uint16List(faces.length * 3);
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i].$2;
      out[i * 3] = idx[f];
      out[i * 3 + 1] = idx[f + 1];
      out[i * 3 + 2] = idx[f + 2];
    }
    return out;
  }
}
