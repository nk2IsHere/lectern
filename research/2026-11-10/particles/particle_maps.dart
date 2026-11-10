// Every S2 .particle copy: its embedded maps' formats and sizes, and
// whether each map texel is round(float × 255) of the baked samples, so the
// renderer can rebuild the maps the exe's vertex shader samples from the
// slice's floats.
//   dart --packages=.dart_tool/package_config.json \
//     research/2026-11-10/particles/particle_maps.dart <s2>
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final seen = <String>{};
  var files = 0, same = 0, differ = 0, maxOff = 0, byteOff = 0;
  final formats = <String, int>{};
  for (final copies in vfs.allCopies()) {
    for (final c in copies) {
      final n = c.name.toLowerCase();
      if (!n.endsWith('.particle') || !seen.add(n)) continue;
      final f = MetaFile.parse(c.open(), MetaTypeRegistry.s2);
      final root = f.root as MetaObject;
      final samples = (root.extra['samples'] as List).cast<Uint8List?>();
      final textures = (root.extra['textures'] as List? ?? const []);
      final present = [for (final t in textures) ?(t as MetaObject?)];
      final spans = TextureInfo.embeddedSpans(present, f.async);
      final infos = [
        for (var i = 0; i < present.length; i++)
          TextureInfo.fromObject(present[i], spans[i]),
      ];
      final key = [
        for (final t in infos) '${t.format}:${t.width}x${t.height}r${t.regions.length}',
      ].join(' ');
      formats[key] = (formats[key] ?? 0) + 1;
      files++;

      // The fourth map (Rotation 3D) is not in the floats: its texels.
      if (infos.length > 3) {
        final t = infos[3];
        final r = t.regions.firstWhere((r) => r.face == 0 && r.mip == 0);
        final distinct = <String>{};
        for (var a = 0; a < t.height; a++) {
          for (var k = 0; k < 1024; k++) {
            final p = r.offset + a * r.pitch + k * t.bytesPerTexel;
            distinct.add(spans[3].sublist(p, p + t.bytesPerTexel).join(','));
          }
        }
        if (distinct.length > 1 || !distinct.contains('127,127,127,255')) {
          stdout.writeln('$n map 3: ${distinct.length} texels ${distinct.take(3)}');
        }
      }
      for (var m = 0; m < infos.length && m < 3; m++) {
        final info = infos[m];
        if (info.format != 0x0a && info.format != 0x22) continue;
        final bd = ByteData.sublistView(spans[m]);
        final r = info.regions.firstWhere((r) => r.face == 0 && r.mip == 0);
        for (var a = 0; a < samples.length && a < info.height; a++) {
          final b = samples[a];
          if (b == null) continue;
          final fl = Float32List.sublistView(Uint8List.fromList(b));
          for (var k = 0; k < 1024; k++) {
            final half = info.format == 0x22;
            final p = r.offset + a * r.pitch + k * (half ? 8 : 4);
            for (var c2 = 0; c2 < 4; c2++) {
              final v = fl[k * 12 + m * 4 + c2];
              // R8G8B8A8 (0x0a) bytes R, G, B, A; RGBA16F (0x22) halves.
              final int off;
              if (half) {
                final h = halfToDouble(bd.getUint16(p + c2 * 2, Endian.little));
                off = (h - v).abs() <= v.abs() / 1024 + 1e-7 ? 0 : 1000;
              } else {
                off = (spans[m][p + c2] - (v.clamp(0.0, 1.0) * 255).round()).abs();
              }
              if (off != 0 && !half) byteOff++;
              if (off == 0) {
                same++;
              } else {
                differ++;
                if (off > maxOff) maxOff = off;
              }
            }
          }
        }
      }
    }
  }
  stdout.writeln('$files files; texel = round(f×255): $same, other: $differ '
      '(max off $maxOff; 8-bit texels off: $byteOff)');
  for (final e in formats.entries) {
    stdout.writeln('${e.value} ${e.key}');
  }
}
