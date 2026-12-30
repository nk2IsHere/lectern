import 'dart:convert';
import 'dart:typed_data';

/// The name and the place of an agent, `x y z`.
typedef ScenePlace = ({String name, List<double> at});

/// A texture at a small size, four bytes a texel with the colour in the sRGB
/// encoding.
final class SceneTexture {
  const SceneTexture(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;
}

/// The triangles of a scene that share a material, in the units of the world.
final class ScenePart {
  const ScenePart({
    required this.positions,
    required this.indices,
    this.normals,
    this.uvs,
    this.texture,
    this.color = const [1, 1, 1, 1],
    this.alphaCutoff = 0,
    this.blends = false,
    this.doubleSided = false,
  });

  /// Three numbers per vertex, and the corners of the triangles.
  final Float32List positions;
  final Uint32List indices;

  /// Three numbers and two numbers per vertex, or null without them.
  final Float32List? normals, uvs;

  /// The name of the base texture, or null.
  final String? texture;

  /// The factor of the texture in linear light with its alpha.
  final List<double> color;

  /// The alpha under which a texel is a hole, 0 for none.
  final double alphaCutoff;

  /// Whether what is behind the surface shows through it.
  final bool blends;
  final bool doubleSided;
}

/// The still things of a scene, as Lectern reads them from the game's files.
final class SceneGeometry {
  const SceneGeometry({
    required this.parts,
    required this.textures,
    required this.places,
  });
  final List<ScenePart> parts;

  /// The textures of the parts by their name. One that cannot be read is not
  /// there.
  final Map<String, SceneTexture> textures;

  /// The places that the scene's file gives its agents. A running game moves
  /// them.
  final List<ScenePlace> places;

  // alloc-cold: once per scene
  /// The geometry as bytes one behind the other: the length of a text, the text
  /// and the lists that it names by their places, each on four bytes.
  List<TypedData> toBytes() {
    final lists = <TypedData>[];
    var at = 0;
    List<int>? list(TypedData? of, int size) {
      if (of == null) return null;
      final from = at;
      lists.add(of);
      at += of.lengthInBytes;
      return [from, of.lengthInBytes ~/ size];
    }

    final text = jsonEncode({
      'parts': [
        for (final p in parts)
          {
            'positions': list(p.positions, 4),
            'indices': list(p.indices, 4),
            'normals': ?list(p.normals, 4),
            'uvs': ?list(p.uvs, 4),
            'texture': ?p.texture,
            'color': p.color,
            'cutoff': p.alphaCutoff,
            'blends': p.blends,
            'doubleSided': p.doubleSided,
          },
      ],
      'textures': {
        for (final MapEntry(:key, value: t) in textures.entries)
          key: [t.width, t.height, ...list(t.rgba, 1)!],
      },
      'places': [
        for (final p in places) [p.name, ...p.at],
      ],
    });
    final head = utf8.encode(text), padded = (head.length + 3) & ~3;
    return [
      Uint32List.fromList([head.length]),
      Uint8List(padded)..setAll(0, head),
      ...lists,
    ];
  }

  // alloc-cold: once per scene
  /// Reads what [toBytes] wrote. The lists share the memory of [bytes].
  static SceneGeometry fromBytes(Uint8List bytes) {
    final length = Uint32List.sublistView(bytes, 0, 4)[0];
    final json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 4, 4 + length)),
    ) as Map<String, Object?>;
    final from = 4 + ((length + 3) & ~3);
    Float32List? floats(Object? at) => switch (at) {
      [final int start, final int count] => Float32List.sublistView(
        bytes,
        from + start,
        from + start + count * 4,
      ),
      _ => null,
    };
    Uint32List ints(Object? at) {
      final [start as int, count as int] = at! as List;
      return Uint32List.sublistView(
        bytes,
        from + start,
        from + start + count * 4,
      );
    }

    return SceneGeometry(
      parts: [
        for (final p in (json['parts']! as List).cast<Map<String, Object?>>())
          ScenePart(
            positions: floats(p['positions'])!,
            indices: ints(p['indices']),
            normals: floats(p['normals']),
            uvs: floats(p['uvs']),
            texture: p['texture'] as String?,
            color: [for (final v in p['color']! as List) (v as num).toDouble()],
            alphaCutoff: (p['cutoff']! as num).toDouble(),
            blends: p['blends']! as bool,
            doubleSided: p['doubleSided']! as bool,
          ),
      ],
      textures: {
        for (final MapEntry(:key, :value)
            in (json['textures']! as Map<String, Object?>).entries)
          if (value case [
            final int width,
            final int height,
            final int start,
            final int count,
          ])
            key: SceneTexture(
              width,
              height,
              Uint8List.sublistView(bytes, from + start, from + start + count),
            ),
      },
      places: [
        for (final p in json['places']! as List)
          if (p case [final String name, final num x, final num y, final num z])
            (name: name, at: [x.toDouble(), y.toDouble(), z.toDouble()]),
      ],
    );
  }
}
