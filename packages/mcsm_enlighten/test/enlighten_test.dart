import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The first slice holding [scene]'s Enlighten data: $MCSM_ENL_SLICES
/// (':'-separated directories of slices), else the live S2 slices.
GameFile? sceneManifest(String scene) {
  final season = overlayGameFile(
    '${gameDir()}/s2',
    'enlighten/$scene/manifest.json',
  );
  if (season != null) return season;
  final roots =
      Platform.environment['MCSM_ENL_SLICES']?.split(':') ??
      [convertedSlicesDir('s2')];
  for (final r in roots) {
    final d = Directory(r);
    if (!d.existsSync()) continue;
    final slices = d.listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final s in slices) {
      final e = '${s.path}/enlighten/$scene';
      if (File('$e/manifest.json').existsSync()) {
        return GameFile.file('$e/manifest.json');
      }
    }
  }
  return null;
}

void sun(EnlightenScene s, [double scale = 1]) => s
  ..clearLights()
  ..addDirectional(
    -0.5143,
    -0.569,
    -0.6417,
    1.2 * scale,
    0.9747 * scale,
    0.6878 * scale,
    shadowed: true,
  )
  ..commitLights();

/// Needs a slice with adv_rivalTown's Enlighten data; skips without one.
void main() {
  final dir = sceneManifest('adv_rivalTown');
  final skip = dir == null ? 'needs a slice with adv_rivalTown' : false;

  test('rivalTown lights up from its slice', () {
    final s = EnlightenScene.open(dir!, threads: 2)!;
    expect(s.systems, hasLength(3));
    expect(s.systems[2].width, 392);
    expect(s.systems[2].name, 0x18ed7c11783b4e46);
    sun(s);
    for (var f = 0; f < 6; f++) {
      s.begin();
    }
    expect(s.wait(), 6);
    final out = s.output(2);
    var lit = 0;
    for (var i = 0; i < out.length ~/ 2; i += 4) {
      if (out[i] | out[i + 1] | out[i + 2] != 0) lit++;
    }
    expect(lit, greaterThan(50000));
    s.dispose();
  }, skip: skip);

  test('a restored state continues as the run it came from', () {
    final a = EnlightenScene.open(dir!, threads: 2)!;
    final b = EnlightenScene.open(dir, threads: 1)!;
    sun(a);
    for (var f = 0; f < 4; f++) {
      a.begin();
    }
    a.wait();
    expect(b.loadState(a.saveState()), isTrue);
    expect(b.frames, 4);
    // The light changes after the restore: both runs must follow it alike.
    sun(a, 0.5);
    sun(b, 0.5);
    for (var f = 0; f < 5; f++) {
      a
        ..begin()
        ..wait();
      b
        ..begin()
        ..wait();
      for (var i = 0; i < 3; i++) {
        expect(b.output(i), a.output(i), reason: 'frame $f system $i');
      }
    }
    a.dispose();
    b.dispose();
  }, skip: skip);

  final cave = sceneManifest('adv_caveWonders');
  test(
    'caveWonders locates a probe-lit mesh and interpolates its probes',
    () {
      final s = EnlightenScene.open(cave!, threads: 2)!;
      s
        ..clearLights()
        ..commitLights()
        ..begin()
        ..wait();
      expect(s.probeOutput(0), hasLength(12 * 16485));
      // An oracle draw's sample point (formats/s2/enlighten.md "Probe
      // consumers"): outside the mesh, so the first walk clamps.
      final l = EnlightenProbeLookup();
      expect(
        s.probeLocate(l, 304.471435546875, 151.60890197753906, 753.59326171875),
        isTrue,
      );
      expect(l.tetrahedron, 76485);
      expect(
        [for (var k = 0; k < 4; k++) l.corner(k)],
        [8721, 9654, 16259, 16019],
      );
      expect(s.probeSH(0, l), everyElement(0)); // no light reaches a probe
      l.dispose();
      s.dispose();
    },
    skip: cave == null || cave.sibling('probe_mesh.bin') == null
        ? 'needs a slice with adv_caveWonders and its probe mesh'
        : false,
  );

  test('caveWonders takes a shadowed point light\'s duster visibility', () {
    final s = EnlightenScene.open(cave!, threads: 2)!;
    // System 0 has 12,316 input points: 385 words.
    final pts = s.dusterPoints(0);
    expect(pts, hasLength(8 * 12316));
    expect(pts[3], 1);
    expect(s.setDust(0, 0, Uint8List(385 * 4)), isFalse); // no light yet
    s
      ..clearLights()
      ..addPoint(-12.73, 14.53, 132.2, 1.5, 1.2, 0.9, radius: 15)
      ..commitLights();
    expect(s.setDust(0, 0, Uint8List(384 * 4)), isFalse);
    // Every point hidden, then every point visible: the light adds to
    // system 0's irradiance only in the second.
    int energy(Uint8List o) {
      var e = 0;
      for (var i = 0; i < o.length ~/ 2; i += 4) {
        e += (o[i] + o[i + 1] + o[i + 2]) * o[i + 3];
      }
      return e;
    }

    expect(s.setDust(0, 0, Uint8List(385 * 4)), isTrue);
    s
      ..begin()
      ..wait();
    final dark = energy(s.output(0));
    expect(
      s.setDust(0, 0, Uint8List(385 * 4)..fillRange(0, 385 * 4, 255)),
      isTrue,
    );
    s
      ..begin()
      ..wait();
    expect(energy(s.output(0)), greaterThan(dark * 2));
    s.dispose();
  }, skip: cave == null ? 'needs a slice with adv_caveWonders' : false);

  test('a scene packed in an archive lights up as its folder', () {
    final tmp = Directory.systemTemp.createTempSync('enl_packed').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    final from = File(dir!.diskPath).parent.path;
    final to = '$tmp/ov/enlighten/adv_rivalTown';
    Directory(to).createSync(recursive: true);
    for (final f in diskFiles(from)) {
      File('$to/${f.baseName}').writeAsBytesSync(f.bytes());
    }
    for (final b in ['basis_solve.bin', 'basis_probe.bin']) {
      File(
        '$tmp/ov/enlighten/$b',
      ).writeAsBytesSync(dir.sibling('../$b')!.bytes());
    }
    packOverlay('$tmp/ov');
    final m = sliceGameFile(
      '$tmp/ov',
      'enlighten/adv_rivalTown/manifest.json',
    )!;
    expect(m.packed, isTrue);
    final a = EnlightenScene.open(dir, threads: 2)!;
    final b = EnlightenScene.open(m, threads: 2)!;
    sun(a);
    sun(b);
    for (var f = 0; f < 3; f++) {
      a
        ..begin()
        ..wait();
      b
        ..begin()
        ..wait();
    }
    for (var i = 0; i < 3; i++) {
      expect(b.output(i), a.output(i), reason: 'system $i');
    }
    a.dispose();
    b.dispose();
  }, skip: skip);
}
