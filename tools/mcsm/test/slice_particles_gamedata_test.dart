@Tags(['gamedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_tool/src/slice/slice_particles.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

String? _s1() {
  final path = Platform.environment['MCSM_S1'] ?? '../../s1';
  return Directory('$path/Archives').existsSync() ? path : null;
}

void main() {
  final dir = _s1();
  final skip = dir == null ? 'no s1 install' : false;

  test('every .particle copy: the textures hold its property samples', () {
    final vfs = GameVfs.mount(GameInstall.open(dir!, seasons: baseProfiles()));
    addTearDown(vfs.close);
    var compared = 0, textureOnly = 0;
    var worst = 0.0;
    for (final copies in vfs.allCopies()) {
      for (final c in copies) {
        if (!c.name.toLowerCase().endsWith('.particle')) continue;
        final f = MetaFile.parse(c.open(), MetaTypeRegistry.s1);
        final root = f.root as MetaObject;
        final samples = (root.extra['samples'] as List).cast<Uint8List?>();
        if (samples.isEmpty) continue;
        // Ep101-105's copies store the maps compressed (A8, DXT1/5); Ep106's
        // (no floats) and Ep107-108's store them as ARGB8 / A16B16G16R16F.
        final formats = [
          for (final t in (root.extra['textures'] as List).take(3))
            (t as MetaObject?)?['mSurfaceFormat'],
        ];
        if (!formats.every((x) => x == 0x00 || x == 0x22)) {
          expect(samples.every((s) => s != null), isTrue, reason: c.name);
          continue;
        }
        final fromTex = particleSamplesFromTextures(root, f.async);
        expect(fromTex, isNotNull, reason: '${c.name} (${c.mount.fileName})');
        for (var a = 0; a < samples.length; a++) {
          final t = fromTex![a];
          expect(t, isNotNull, reason: '${c.name} animation $a');
          final b = samples[a];
          if (b == null) {
            textureOnly++;
            continue;
          }
          final floats = Float32List.sublistView(Uint8List.fromList(b));
          // Floats 3 (unused) aside, the textures copy the floats to
          // within the 8-bit/half quantisation.
          for (var k = 0; k < floats.length; k++) {
            if (k % 12 == 3) continue;
            final e = (floats[k] - t![k]).abs();
            if (e > worst) worst = e;
          }
          compared++;
        }
      }
    }
    print(
      'compared $compared animations, worst ${worst.toStringAsFixed(5)}; '
      '$textureOnly from textures only',
    );
    expect(compared, greaterThan(100));
    expect(textureOnly, greaterThan(0));
    expect(worst, lessThan(0.0025));
  }, skip: skip);
}
