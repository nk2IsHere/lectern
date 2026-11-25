// Which mesh UV set addresses a scene's Enlighten output: for every mesh
// agent with `Render Scene Enlighten Data`, each UV set's vertices moved by
// the agent's mUVTransform (uv · xy + zw, as the ENL_TEXTURE vertex shaders
// do; formats/s2/enlighten.md "Shader and Lua side") and looked up in its
// system's output after one solve: a texel the solve writes has alpha ≥ 1
// (black is (0, 0, 0, 1)), one it never writes stays 0. With the systems'
// stored pixel normals (examples/pixel_normals.rs) it also counts the
// vertices of unrotated agents whose normal agrees with the texel's
// (dot > 0.7), with the mesh's z as stored and mirrored.
//
// dart run tool/uv_check.dart <slice> <scene stem> [<normals dir>]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart' show readGlb;

void main(List<String> args) {
  if (args.length < 2) {
    stdout.writeln(
      'dart run tool/uv_check.dart <slice> <scene stem> [<normals dir>]',
    );
    return;
  }
  final slice = args[0], scene = args[1];
  final s =
      EnlightenScene.open(sliceFile(slice, 'enlighten/$scene'), threads: 2)!
        ..clearLights()
        ..addDirectional(0, -1, 0, 1, 1, 1)
        ..commitLights()
        ..begin()
        ..wait();
  final bySym = {for (final (i, sys) in s.systems.indexed) sys.name: i};
  final manifest =
      jsonDecode(File('$slice/manifest.json').readAsStringSync()) as Map;
  final normals = args.length > 2
      ? [
          for (var i = 0; i < s.systems.length; i++)
            File('${args[2]}/sys$i.normals').readAsBytesSync(),
        ]
      : null;
  // Per UV set: vertices on written texels, vertices in all.
  final hits = <String, (int, int)>{};
  // Per UV set: vertices on a texel with a normal, agreeing as stored,
  // agreeing mirrored.
  final agree = <String, (int, int, int)>{};
  var agents = 0;
  for (final a in (manifest['agents'] as List).cast<Map>()) {
    if ((a['scene'] as String? ?? '$scene.scene') != '$scene.scene') continue;
    final e = (a['keys'] as Map?)?['Render Scene Enlighten Data'] as Map?;
    if (e == null) continue;
    final sym = (e['mSystemName'] as Map)[r'$sym'] as String;
    final sys =
        bySym[int.parse(sym.substring(0, 8), radix: 16) << 32 |
            int.parse(sym.substring(8), radix: 16)];
    if (sys == null) continue; // probe-lit (no system)
    agents++;
    final t = (e['mUVTransform'] as List).cast<num>();
    final info = s.systems[sys];
    final out = s.output(sys);
    final rot = (a['rotation'] as List?)?.cast<num>();
    final unrotated =
        rot == null ||
        (rot[0].abs() < 1e-6 && rot[1].abs() < 1e-6 && rot[2].abs() < 1e-6);
    for (final m in ((a['outputs'] as Map?)?['meshes'] as List? ?? const [])) {
      final f = File(sliceFile(slice, m));
      if (!f.existsSync()) continue;
      final glb = readGlb(f.readAsBytesSync());
      for (final mesh in (glb.json['meshes'] as List).cast<Map>()) {
        final sets = ((mesh['extras'] as Map?)?['uvSets'] as Map?) ?? {};
        for (final p in (mesh['primitives'] as List).cast<Map>()) {
          final attrs = p['attributes'] as Map;
          for (final MapEntry(:key, :value) in sets.entries) {
            final acc = attrs['TEXCOORD_$value'];
            if (acc is! int) continue;
            final uv = _floats(glb.json, glb.bin, acc, 2);
            final nacc = attrs['NORMAL'];
            final nv = nacc is int && unrotated && normals != null
                ? _floats(glb.json, glb.bin, nacc, 3)
                : null;
            var on = 0, withN = 0, same = 0, mirrored = 0;
            for (var i = 0; i < uv.length ~/ 2; i++) {
              final u = uv[2 * i] * t[0] + t[2];
              final v = uv[2 * i + 1] * t[1] + t[3];
              final x = (u * info.width).floor(), y = (v * info.height).floor();
              if (x < 0 || y < 0 || x >= info.width || y >= info.height) {
                continue;
              }
              final o = 4 * (y * info.width + x);
              if (out[o + 3] != 0) on++;
              final pn = normals?[sys];
              if (nv == null || pn == null || pn[o + 3] == 0) continue;
              withN++;
              final px = pn[o] / 127.5 - 1, py = pn[o + 1] / 127.5 - 1;
              final pz = pn[o + 2] / 127.5 - 1;
              final mx = nv[3 * i], my = nv[3 * i + 1], mz = nv[3 * i + 2];
              if (px * mx + py * my + pz * mz > 0.7) same++;
              if (px * mx + py * my - pz * mz > 0.7) mirrored++;
            }
            final (h, n) = hits[key as String] ?? (0, 0);
            hits[key] = (h + on, n + uv.length ~/ 2);
            final (w0, s0, m0) = agree[key] ?? (0, 0, 0);
            agree[key] = (w0 + withN, s0 + same, m0 + mirrored);
          }
        }
      }
    }
  }
  stdout.writeln('$scene: $agents mesh agents with an Enlighten system');
  for (final MapEntry(:key, :value)
      in (hits.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
    final (h, n) = value;
    stdout.writeln(
      '  $key: $h of $n vertices on written texels '
      '(${(100 * h / n).toStringAsFixed(1)} %)',
    );
    if (agree[key] case (final w, final sm, final mi) when w > 0) {
      stdout.writeln(
        '    normals: $w on texels with a normal, '
        '${(100 * sm / w).toStringAsFixed(1)} % agree as stored, '
        '${(100 * mi / w).toStringAsFixed(1)} % mirrored',
      );
    }
  }
  s.dispose();
}

/// An accessor's [n]-component values as doubles (float, or normalised 8-
/// or 16-bit).
List<double> _floats(
  Map<String, Object?> json,
  Uint8List bin,
  int index,
  int n,
) {
  final a = (json['accessors'] as List)[index] as Map;
  final v = (json['bufferViews'] as List)[a['bufferView'] as int] as Map;
  final count = a['count'] as int;
  final ct = a['componentType'] as int;
  final size = switch (ct) {
    5126 => 4,
    5122 || 5123 => 2,
    _ => 1,
  };
  final stride = v['byteStride'] as int? ?? n * size;
  final base = (v['byteOffset'] as int? ?? 0) + (a['byteOffset'] as int? ?? 0);
  final bd = ByteData.sublistView(bin);
  final norm = a['normalized'] == true;
  double comp(int o) => switch (ct) {
    5126 => bd.getFloat32(o, Endian.little),
    5122 =>
      norm
          ? (bd.getInt16(o, Endian.little) / 32767).clamp(-1, 1).toDouble()
          : bd.getInt16(o, Endian.little).toDouble(),
    5123 =>
      norm
          ? bd.getUint16(o, Endian.little) / 65535
          : bd.getUint16(o, Endian.little).toDouble(),
    5120 => (bd.getInt8(o) / 127).clamp(-1, 1).toDouble(),
    5121 => bd.getUint8(o) / 255,
    _ => double.nan,
  };
  return [
    for (var i = 0; i < count; i++)
      for (var c = 0; c < n; c++) comp(base + i * stride + c * size),
  ];
}
