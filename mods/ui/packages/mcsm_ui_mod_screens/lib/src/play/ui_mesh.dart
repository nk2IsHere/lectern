// A UI mesh of a season overlay (`meshes/<name>.glb`) as the play screens
// draw it: each textured primitive flattened to the mesh's x and y, the
// faces of a part with depth that turn away from the UI camera left out and
// the rest drawn far to near.
import 'dart:convert';
import 'dart:typed_data';

/// The texture of S2's reticle verb's icon, and the units it draws nearer
/// the pill than the mesh at rest. The shipped S2 verb draws its pill and
/// its text where the mesh at rest and the Text Offset have them, and its
/// icon 0.15 units towards the pill [LOCAL Ep202 shipped frames at
/// 157.98 s, 393.9 s and 682.4 s].
const _verbIcon = 'ui_icon_default';

/// The textures of the reticle's face buttons, which keep their side as the
/// verb's icon does.
const _faceButton = 'ui_reticle_expanddefaultfacebutton';
const _verbIconNearer = -0.15;

/// One textured part of a [UiMesh].
final class UiMeshPart {
  UiMeshPart(
    this.texture,
    this.positions,
    this.uvs,
    this.indices, {
    required this.solid,
    required this.faces,
    this.image,
    int occurrence = 0,
  }) : textureKey = _keyOf('tex.', texture, occurrence),
       lowerName = texture == null
           ? null
           : occurrence == 0
           ? texture.toLowerCase()
           : '${texture.toLowerCase()}#$occurrence',
       sharedTextureKey = _keyOf('tex.', texture, 0),
       colorKey = _keyOf('col.', texture, occurrence),
       sharedColorKey = _keyOf('col.', texture, 0),
       moveKeys = texture == null
           ? null
           : ['mu.$texture', 'mv.$texture', 'su.$texture', 'sv.$texture'],
       keepsSide =
           texture == _verbIcon ||
           (texture?.toLowerCase().startsWith(_faceButton) ?? false),
       middleX = _middleX(positions, indices);

  /// The item key after [prefix] of the [occurrence]-th material of a mesh
  /// that draws [texture], the binding's key of that material (the agent
  /// binding's `_keysOf`).
  static String? _keyOf(String prefix, String? texture, int occurrence) =>
      texture == null
      ? null
      : occurrence == 0
      ? '$prefix$texture'
      : '$prefix$texture#$occurrence';

  /// The middle of the x extent of the vertices that [faces] draw.
  static double _middleX(Float32List xy, Uint16List faces) {
    var lo = double.infinity, hi = -double.infinity;
    for (final i in faces) {
      final x = xy[i * 2];
      if (x < lo) lo = x;
      if (x > hi) hi = x;
    }
    return lo.isFinite ? (lo + hi) / 2 : 0;
  }

  /// The texture's file stem, such as `ui_heartFull`, or null for a part
  /// drawn in a plain colour.
  final String? texture;

  /// The picture that the part draws while the game shows [texture], for a
  /// prompt that shows another input than the game's own. Null draws
  /// [texture].
  final String? image;

  /// The key of an item that gives the texture this part's material draws
  /// with now (a `texture` binding), '' while the game hides it. A later
  /// material of the mesh that draws the same texture has a key of its own
  /// (S2's recipe holders).
  final String? textureKey;

  /// The texture in lower case, and `#n` for the n-th later material that
  /// draws it, as the screens' texture maps name it ([SceneScreen.textures]).
  final String? lowerName;

  /// The key of the texture that every material drawing it shares, which
  /// gives it where the binding keys the texture alone (S1's material
  /// keys).
  final String? sharedTextureKey;

  /// The key of an item that gives the runtime Diffuse Color of this
  /// part's material (a `texture` binding), and the one of its texture.
  final String? colorKey, sharedColorKey;

  /// The texture that [v], a drawn agent's item, gives this part.
  Object? textureIn(Map<String, Object?> v) =>
      v[textureKey] ?? v[sharedTextureKey];

  /// The material's Diffuse Color that [v] gives this part.
  Object? colorIn(Map<String, Object?> v) => v[colorKey] ?? v[sharedColorKey];

  /// The keys of an item that give the moves along u and v and the scales
  /// along u and v of this part's texture coordinates, which S1's chores
  /// key on its material (S1's heart losing its fill).
  final List<String>? moveKeys;

  /// The part shows its picture unmirrored on a mirrored agent, as S2's
  /// verb icon does on a verb turned half round about y [LOCAL Ep202
  /// shipped frames at 157.97 s and 682.4 s].
  final bool keepsSide;

  /// The middle of its x extent, in the mesh's units.
  final double middleX;

  /// x and y of each vertex in the mesh's units, y up.
  final Float32List positions;

  /// u and v of each vertex, 0 to 1 across the texture.
  final Float32List uvs;

  /// Three vertices a face, far faces first.
  final Uint16List indices;

  /// x, y and z of each vertex, for a mesh drawn turned out of the view
  /// plane.
  final Float32List solid;

  /// Every face, three vertices each, in the mesh's order.
  final Uint16List faces;
}

/// A UI mesh: its textured parts and their bounds in its own units. A mesh
/// without parts that the play screens can draw has only its bounds.
final class UiMesh {
  UiMesh(
    this.parts,
    this.minX,
    this.minY,
    this.maxX,
    this.maxY, {
    this.depth = 0,
  });

  final List<UiMeshPart> parts;
  final double minX, minY, maxX, maxY;

  /// The extent of its parts along z, 0 for a flat mesh.
  final double depth;

  /// Whether it has a body along z (a key, an arrow, a crafted item) more
  /// than a twentieth of its larger side.
  bool get solid => depth > 0.05 * (width > height ? width : height);
  double get width => maxX - minX;
  double get height => maxY - minY;

  /// Reads the glTF binary [bytes]. Returns null for bytes of another form.
  /// [materials] is the text of the mesh's material file
  /// (`materials/<name>.d3dmesh.gltf`), which gives the textures of a batch
  /// of S2's own vertex streams.
  static UiMesh? parse(Uint8List bytes, {String? materials}) {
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
    return _Reader(json, bin, _texturesOf(materials)).mesh();
  }
}

final class _Reader {
  _Reader(this.json, this.bin, this.textures);
  final Map json;

  /// The diffuse texture of each material by its resource handle.
  final Map<String, String> textures;
  final ByteData bin;

  List get _accessors => json['accessors'] as List? ?? const [];
  List get _views => json['bufferViews'] as List? ?? const [];

  UiMesh? mesh() {
    final parts = <UiMeshPart>[];
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    var minZ = double.infinity, maxZ = -double.infinity;
    // The materials that a primitive of the standard streams draws. A batch
    // of S2's own streams of one of them, in the file's second mesh, is the
    // same batch again (S2's inventory cell and reticle verb hold each batch
    // both ways).
    final drawn = <int>{
      for (final m in json['meshes'] as List? ?? const [])
        for (final p in (m as Map)['primitives'] as List? ?? const [])
          if ((p as Map)['material'] case final int i) i,
    };
    for (final m in json['meshes'] as List? ?? const []) {
      final streams = _StreamMesh.of(m as Map);
      for (final p in m['primitives'] as List? ?? const []) {
        final prim = p as Map;
        final material = prim['material'];
        final attrs = prim['attributes'] as Map? ?? const {};
        final String? texture;
        final Float32List? uvs;
        var occurrence = 0;
        if (material is int) {
          // A material without a texture is a plain colour, unless it only
          // masks (an alpha-tested one with nothing to test).
          if (_masksOnly(material)) continue;
          texture = _textureOf(material);
          for (var j = 0; j < material && texture != null; j++) {
            if (_textureOf(j) == texture) occurrence++;
          }
          uvs = _floats(attrs['TEXCOORD_0'], 2);
        } else {
          // A batch of S2's own vertex streams (the QTE arrow) draws with
          // the texture of the mesh's own name, its shadow batches not at
          // all.
          if (streams == null) continue;
          if (prim['extras'] case {'shadow': true}) continue;
          if (prim['extras'] case {
            'material': final int i,
          } when drawn.contains(i)) {
            continue;
          }
          texture = streams.textureOf(prim['extras'], textures);
          // A mesh of format 2 names S2's own streams _STORED_, one of
          // format 1 _S2_ (game_migrations.dart).
          uvs = streams.uvs(
            _floats(attrs['_STORED_TEXCOORD_0'] ?? attrs['_S2_TEXCOORD_0'], 2),
          );
          if (uvs == null) continue;
        }
        final pos = _floats(attrs['POSITION'], 3);
        if (pos == null) continue;
        final n = pos.length ~/ 3;
        final uv = uvs ?? Float32List(n * 2);
        final idx = _indices(prim['indices'], n);
        for (final i in idx) {
          final x = pos[i * 3], y = pos[i * 3 + 1];
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
        final xy = Float32List(n * 2);
        final dx = texture == _verbIcon ? _verbIconNearer : 0.0;
        for (var i = 0; i < n; i++) {
          xy[i * 2] = pos[i * 3] + dx;
          xy[i * 2 + 1] = pos[i * 3 + 1];
        }
        parts.add(
          UiMeshPart(
            texture,
            xy,
            uv,
            uiMeshFacing(pos, idx),
            solid: pos,
            faces: idx,
            occurrence: occurrence,
          ),
        );
        for (var i = 0; i < n; i++) {
          final z = pos[i * 3 + 2];
          if (z < minZ) minZ = z;
          if (z > maxZ) maxZ = z;
        }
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
    return UiMesh(
      parts,
      minX,
      minY,
      maxX,
      maxY,
      depth: maxZ > minZ ? maxZ - minZ : 0,
    );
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

  /// The values of [accessor], [width] a vertex: floats as they are,
  /// normalized 16-bit integers mapped to 0 to 1 or -1 to 1.
  Float32List? _floats(Object? accessor, int width) {
    if (accessor is! int || accessor >= _accessors.length) return null;
    final a = _accessors[accessor] as Map;
    final type = a['componentType'];
    final size = switch (type) {
      5126 => 4,
      5122 || 5123 when a['normalized'] == true => 2,
      _ => 0,
    };
    if (size == 0) return null;
    final count = a['count'] as int;
    final view = _views[a['bufferView'] as int] as Map;
    final at =
        (view['byteOffset'] as int? ?? 0) + (a['byteOffset'] as int? ?? 0);
    final stride = view['byteStride'] as int? ?? width * size;
    final out = Float32List(count * width);
    for (var i = 0; i < count; i++) {
      for (var c = 0; c < width; c++) {
        final o = at + i * stride + c * size;
        out[i * width + c] = switch (type) {
          5126 => bin.getFloat32(o, Endian.little),
          5123 => bin.getUint16(o, Endian.little) / 65535,
          _ => (bin.getInt16(o, Endian.little) / 32767).clamp(-1.0, 1.0),
        };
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
}

/// The faces of [idx] that face the UI camera (+z, counter-clockwise),
/// sorted far to near by their middle's z. All faces when none does. All
/// faces of a flat part, whose faces of either winding draw (the panic
/// meter's squares right of the middle). [pos] holds x, y and z of each
/// vertex.
Uint16List uiMeshFacing(Float32List pos, Uint16List idx) {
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

/// The name of a mesh of S2's own vertex streams and the scale and offset of
/// its first texture coordinates.
final class _StreamMesh {
  _StreamMesh(this.stem, this.scale, this.offset, this.materials);

  static _StreamMesh? of(Map mesh) {
    final extras = mesh['extras'];
    if (extras is! Map || extras['name'] is! String) return null;
    final name = (extras['name'] as String).split('/').last;
    final dot = name.lastIndexOf('.');
    final t = (extras['uvTransforms'] as Map?)?['0'];
    final v = t is List && t.length == 4
        ? [for (final e in t) (e as num).toDouble()]
        : const [1.0, 1.0, 0.0, 0.0];
    return _StreamMesh(
      dot < 0 ? name : name.substring(0, dot),
      v.sublist(0, 2),
      v.sublist(2),
      [
        for (final m in extras['materials'] as List? ?? const [])
          if (m case {'handle': final String h}) h else '',
      ],
    );
  }

  final String stem;
  final List<double> scale, offset;

  /// The resource handle of each material of the mesh, by its index.
  final List<String> materials;

  /// The texture of the batch with [extras]: its material's diffuse texture
  /// in [textures], else the texture of the mesh's own name.
  String textureOf(Object? extras, Map<String, String> textures) {
    if (extras case {'material': final int m} when m < materials.length) {
      if (textures[materials[m]] case final t?) return t;
    }
    return stem;
  }

  /// [raw] texture coordinates scaled and offset in place.
  Float32List? uvs(Float32List? raw) {
    if (raw == null) return null;
    for (var i = 0; i + 1 < raw.length; i += 2) {
      raw[i] = raw[i] * scale[0] + offset[0];
      raw[i + 1] = raw[i + 1] * scale[1] + offset[1];
    }
    return raw;
  }
}

/// The diffuse texture's stem of each material in the material file [text]
/// by its resource handle. The diffuse texture is the one of the key
/// `8648fa82d1dbee1a`, else the first [LOCAL S2 materials of
/// ui_quicktimeEvent_arrow and ui_dialog_timer].
Map<String, String> _texturesOf(String? text) {
  if (text == null) return const {};
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return const {};
  }
  final out = <String, String>{};
  for (final m
      in (json is Map ? json['materials'] as List? : null) ?? const []) {
    if (m case {
      'extensions': {
        'MCSM_telltale_material': {
          'resource': final String handle,
          'slots': {'0': {'textures': final List textures}},
        },
      },
    }) {
      String? file;
      for (final t in textures) {
        if (t case {'file': final String f, 'key': final String k}) {
          file ??= f;
          if (k == '8648fa82d1dbee1a') file = f;
        }
      }
      if (file != null) {
        final dot = file.lastIndexOf('.');
        out[handle] = dot < 0 ? file : file.substring(0, dot);
      }
    }
  }
  return out;
}
