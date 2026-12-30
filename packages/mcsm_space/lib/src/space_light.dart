// The light that a scene has baked into maps, on the places of its floors.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';

import 'mesh_parts.dart';
import 'space_floors.dart';

/// The baked light on each place of a scene's floors. A thing that is made while
/// the game runs has no light map and can take the light of the ground on which
/// it stands.
final class SpaceLight {
  SpaceLight(this.bytes);

  /// Three bytes for each place, the roots of red, green and blue as shares of
  /// that of [most]. A place without baked light has three times 0.
  final Uint8List bytes;
  static const most = 4.0;

  /// The mean of red, green and blue on the floors under a block whose lowest
  /// corner is at [x], [z], at or below the height [y], into [out]. A light of 1
  /// shows a texture as it is. False without any.
  bool under(
    SpaceFloors floors,
    double x,
    double y,
    double z,
    Float64List out,
  ) {
    out[0] = out[1] = out[2] = 0;
    final steps = (1 / floors.spacing + 0.5).floor();
    var n = 0;
    for (var k = 0; k <= steps; k++) {
      for (var i = 0; i <= steps; i++) {
        final c = floors.columnAt(
          x + (i + 0.0) * floors.spacing,
          z + (k + 0.0) * floors.spacing,
        );
        final p = c < 0 ? -1 : floors.below(c, y) * 3;
        if (p < 0 || bytes[p] + bytes[p + 1] + bytes[p + 2] == 0) continue;
        for (var a = 0; a < 3; a++) {
          final v = bytes[p + a] / 255;
          out[a] += v * v * most;
        }
        n++;
      }
    }
    if (n == 0) return false;
    for (var a = 0; a < 3; a++) {
      out[a] /= n + 0.0;
    }
    return true;
  }

  // alloc-cold: once per scene, off the frame.
  /// Reads the light on [floors] from the maps of [parts], whose files are in
  /// [folder]. Null without any.
  static SpaceLight? read(
    String folder,
    List<MeshPart> parts,
    SpaceFloors floors,
  ) {
    if (parts.isEmpty) return null;
    final maps = <String, _LightMap?>{};
    final bytes = Uint8List(floors.count * 3);
    final near = Float32List(floors.count)..fillRange(0, floors.count, _apart);
    for (final p in parts) {
      final name = p.lightMap!;
      final map = maps.putIfAbsent(name, () => _LightMap.of(folder, name));
      if (map != null && p.lightUvs != null) _lay(floors, p, map, bytes, near);
    }
    return bytes.any((v) => v > 0) ? SpaceLight(bytes) : null;
  }

  /// How far a surface can be from a place to be the floor there.
  static const _apart = 0.2;

  // alloc-cold: as above.
  /// Puts the light of the surfaces of [part] that look up on the places of
  /// [floors] on them. [near] has how far the surface of each place is from it.
  static void _lay(
    SpaceFloors floors,
    MeshPart part,
    _LightMap map,
    Uint8List bytes,
    Float32List near,
  ) {
    final p = part.positions, uvs = part.lightUvs!, at = part.indices;
    final s = floors.spacing, normals = part.normals;
    int from(double v, double zero) => math.max(0, ((v - zero) / s).ceil());
    int to(double v, double zero, int n) =>
        math.min(n - 1, ((v - zero) / s).floor());
    for (var t = 0; t + 2 < at.length; t += 3) {
      final a = at[t], b = at[t + 1], c = at[t + 2];
      if (normals != null && normals[a * 3 + 1] < 0.7) continue;
      final ax = p[a * 3], ay = p[a * 3 + 1], az = p[a * 3 + 2];
      final bx = p[b * 3], by = p[b * 3 + 1], bz = p[b * 3 + 2];
      final cx = p[c * 3], cy = p[c * 3 + 1], cz = p[c * 3 + 2];
      final area = (bx - ax) * (cz - az) - (bz - az) * (cx - ax);
      if (area.abs() < 1e-6) continue;
      final li = from(math.min(ax, math.min(bx, cx)), floors.x0);
      final hi = to(math.max(ax, math.max(bx, cx)), floors.x0, floors.nx);
      final lk = from(math.min(az, math.min(bz, cz)), floors.z0);
      final hk = to(math.max(az, math.max(bz, cz)), floors.z0, floors.nz);
      for (var k = lk; k <= hk; k++) {
        for (var i = li; i <= hi; i++) {
          final x = floors.x0 + i * s, z = floors.z0 + k * s;
          final v = ((x - ax) * (cz - az) - (z - az) * (cx - ax)) / area;
          final w = ((bx - ax) * (z - az) - (bz - az) * (x - ax)) / area;
          // A place on the edge of two triangles is in both of them.
          const reach = 1e-3;
          if (v < -reach || w < -reach || v + w > 1 + reach) continue;
          final y = ay + (by - ay) * v + (cy - ay) * w, u = 1 - v - w;
          final column = i + floors.nx * k;
          for (var q = floors.first[column]; q < floors.last[column]; q++) {
            final off = (floors.heights[q] - y).abs();
            if (off >= near[q]) continue;
            near[q] = off;
            map.put(
              uvs[a * 2] * u + uvs[b * 2] * v + uvs[c * 2] * w,
              uvs[a * 2 + 1] * u + uvs[b * 2 + 1] * v + uvs[c * 2 + 1] * w,
              bytes,
              q * 3,
            );
          }
        }
      }
    }
  }
}

/// A light map as the first season has one for each mesh.
final class _LightMap {
  _LightMap(this.width, this.height, this.texels, this.scale);
  final int width, height;
  final Uint8List texels;

  /// The factor of the texels.
  final double scale;

  // alloc-cold: once per scene, off the frame.
  /// Reads the map [name], or returns null without it or for another form.
  static _LightMap? of(String folder, String name) {
    final bytes = sliceGameFile(folder, texturePath(name))?.bytes();
    if (bytes == null) return null;
    final k = readKtx2(bytes), w = k.width, h = k.height;
    final texels = switch (k.format) {
      Ktx2Format.bc1 || Ktx2Format.bc1Srgb => decodeBc1(k.levels.first, w, h),
      Ktx2Format.bc3 || Ktx2Format.bc3Srgb => decodeBc3(k.levels.first, w, h),
      _ => null,
    };
    return texels == null ? null : _LightMap(w, h, texels, _scaleOf(bytes));
  }

  /// The factor in the key-value data of the KTX2 file [bytes], or 1.
  static double _scaleOf(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    var at = d.getUint32(56, Endian.little);
    final end = at + d.getUint32(60, Endian.little);
    while (at + 4 < end) {
      final n = d.getUint32(at, Endian.little);
      final text = latin1.decode(
        Uint8List.sublistView(bytes, at + 4, at + 4 + n),
      );
      final [key, value, ...] = [...text.split('\x00'), ''];
      if (key == _scaleKey) return double.tryParse(value) ?? 1;
      at += 4 + (n + 3) ~/ 4 * 4;
    }
    return 1;
  }

  static const _scaleKey = 'telltale.hdrLightmapScale';

  /// Writes the light at [u], [v] to [out] from [at] on. The first season draws
  /// the square of a texel with its factor and its alpha
  /// [docs/formats/telltale/visual/shading.md "Lightmapped sets"], and [out] has
  /// the root.
  void put(double u, double v, Uint8List out, int at) {
    final x = ((u - u.floorToDouble()) * width).floor() % width;
    final y = ((v - v.floorToDouble()) * height).floor() % height;
    final i = (y * width + x) * 4;
    final k = scale * texels[i + 3] / 255 / math.sqrt(SpaceLight.most);
    for (var a = 0; a < 3; a++) {
      out[at + a] = math.max(1, math.min(255, (texels[i + a] * k).round()));
    }
  }
}
