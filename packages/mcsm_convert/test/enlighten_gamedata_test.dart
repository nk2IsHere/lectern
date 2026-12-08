@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

/// Every shipped `.enl` reads into its slice form with the counts the
/// research reader gives (formats/s2/enlighten.md "Per-scene notes"), and
/// the exe's copies of each direction basis agree.
void main() {
  final dir = gameDir('s2');
  final skip = dir == null ? 'no s2 install' : false;
  GameVfs? mounted;
  GameVfs vfs() => mounted ??= GameVfs.mount(
    GameInstall.open(dir!, seasons: baseProfiles()),
  );
  tearDownAll(() => mounted?.close());

  test('all 30 .enl files read', () {
    final names = [
      for (final c in vfs().allCopies())
        if (c.first.name.toLowerCase().endsWith('.enl')) c.first.name,
    ];
    expect(names, hasLength(30));
    var systems = 0, probes = 0, points = 0, clusters = 0, texels = 0;
    var bytes = 0;
    for (final n in names) {
      final f = MetaFile.parse(vfs().resolve(n)!.open(), MetaTypeRegistry.s2);
      final s = enlightenSlice(f.root as MetaObject);
      for (final sys in (s.manifest['systems'] as List).cast<Map>()) {
        systems++;
        points += sys['inputPoints'] as int;
        clusters += sys['clusters'] as int;
        texels += (sys['width'] as int) * (sys['height'] as int);
      }
      probes += (s.manifest['probeSets'] as List).length;
      for (final b in s.blobs) {
        bytes += b.bytes.length;
      }
    }
    expect(
      (systems, probes, points, clusters, texels),
      (91, 20, 2744196, 157376, 1891184),
    );
    expect(bytes, greaterThan(240000000));
  }, skip: skip);

  test('the exe holds each basis once', () {
    final exe = File('${dir!}/Minecraft2.exe').readAsBytesSync();
    final b = findEnlightenBasis(exe);
    expect(b.solve.length, 4096);
    expect(b.probe.length, 4096);
  }, skip: skip);
}
