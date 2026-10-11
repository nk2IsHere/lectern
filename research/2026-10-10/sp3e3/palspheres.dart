// SP3e3: dump S1 D3DMesh bone-palette entries (mBoneName, mBoundingBox, mBoundingSphere, mNumVerts)
// and check them against the bind-pose vertices each entry actually skins, to settle the space
// of the per-bone spheres the exe's caster bounds use (0x69dac0).
// Usage (repo root): dart run --packages=.dart_tool/package_config.json \
//   research/2026-10-10/sp3e3/palspheres.dart s1 [--manifest <slice manifest.json>] <mesh.d3dmesh> [...]
// With --manifest, the install is mounted with the slice's episode profile (its enabledSets), as
// `mcsm slice` does; without it, the global mount is used.
// Output: TSV per palette entry: mesh, palette, entry, bone crc, nVerts(stored), nVerts(counted),
//   stored box, stored sphere, counted box, max |v - centre| over counted vertices;
//   plus one MESH line per mesh with the stored D3DMesh.mBoundingBox (the rigid-caster bounds source)
//   and one SET line per triangle set (mFlags, mAlphaMode; bit 0x100 gates the shadow-map batch).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  var names = args.skip(1).toList();
  GameVfs vfs;
  if (names.isNotEmpty && names.first == '--manifest') {
    final man = jsonDecode(File(names[1]).readAsStringSync()) as Map;
    final sets = ((man['profile'] as Map)['enabledSets'] as List).cast<String>().toSet();
    vfs = GameVfs.mount(inst, enabledSets: sets, tolerant: true, includeUnregistered: false);
    names = names.skip(2).toList();
  } else {
    vfs = GameVfs.mount(inst, tolerant: true);
  }
  final reg = MetaTypeRegistry.s1;
  stdout.writeln('mesh\tpal\tent\tbone\tnStored\tnCounted\tboxMin\tboxMax\tsphereC\tsphereR\tcntMin\tcntMax\tmaxDist');
  for (final n in names) {
    final c = vfs.resolve(n);
    if (c == null) {
      stdout.writeln('$n\tMISSING');
      continue;
    }
    final f = MetaFile.parse(c.open(), reg);
    final m = MeshS1.fromMeta(f);
    final pos = m.component(0) == null ? Float32List(0) : m.attribute(0);
    final hasIdx = m.component(4) != null;
    final hasW = m.component(3) != null;
    final idx = hasIdx && pos.isNotEmpty ? m.attributeBytes(4) : null;
    final w = hasW ? m.attribute(3) : null;
    final pals = (m.raw['mBonePalettes'] as List).cast<List>();
    {
      final mb = m.raw['mBoundingBox'] as MetaObject;
      String g(Object? x) => (x as List).take(3).map((k) => (k as num).toStringAsFixed(4)).join(',');
      stdout.writeln('MESH\t$n\tstoredBox\t${g(mb['mMin'])}\t${g(mb['mMax'])}\tpalettes=${pals.length}');
      for (var i = 0; i < m.sets.length; i++) {
        final s = m.sets[i];
        stdout.writeln('SET\t$n\t$i\tflags=0x${s.flags.toRadixString(16)}\talphaMode=${s.raw['mAlphaMode']}');
      }
    }
    // per palette/entry: list of vertex ids
    final members = [for (final p in pals) List.generate(p.length, (_) => <int>{})];
    for (final s in m.sets) {
      if (s.bonePalette < 0) continue;
      for (var k = s.startIndex; k < s.startIndex + 3 * s.numPrimitives; k++) {
        final v = m.indices[k];
        for (var j = 0; j < 4; j++) {
          if (idx == null) break;
          final wt = w == null ? (j == 0 ? 1.0 : 0.0) : w[v * 4 + j].abs();
          if (wt <= 0) continue;
          final e = idx[v * 4 + j] ~/ 3;
          if (e < members[s.bonePalette].length) members[s.bonePalette][e].add(v);
        }
      }
    }
    for (var p = 0; p < pals.length; p++) {
      for (var e = 0; e < pals[p].length; e++) {
        final o = pals[p][e] as MetaObject;
        final bb = o['mBoundingBox'] as MetaObject;
        final sp = o['mBoundingSphere'] as MetaObject;
        List<double> v3(Object? x) {
          if (x is List) return [for (final k in x.take(3)) (k as num).toDouble()];
          final mo = x as MetaObject;
          return [for (final k in ['x', 'y', 'z']) (mo[k] as num).toDouble()];
        }

        final bmin = v3(bb['mMin']), bmax = v3(bb['mMax']);
        final sc = v3(sp['mCenter']);
        final sr = (sp['mRadius'] as num).toDouble();
        final mem = members[p][e];
        final cmin = [double.infinity, double.infinity, double.infinity];
        final cmax = [-double.infinity, -double.infinity, -double.infinity];
        var md = 0.0;
        for (final v in mem) {
          for (var a = 0; a < 3; a++) {
            cmin[a] = math.min(cmin[a], pos[v * 3 + a]);
            cmax[a] = math.max(cmax[a], pos[v * 3 + a]);
          }
          final dx = pos[v * 3] - sc[0], dy = pos[v * 3 + 1] - sc[1], dz = pos[v * 3 + 2] - sc[2];
          md = math.max(md, math.sqrt(dx * dx + dy * dy + dz * dz));
        }
        String f3(List<double> a) => a.map((x) => x.isFinite ? x.toStringAsFixed(4) : 'na').join(',');
        final bone = (o['mBoneName'] as MetaSymbol).crc.toRadixString(16);
        stdout.writeln('$n\t$p\t$e\t$bone\t${o['mNumVerts']}\t${mem.length}\t${f3(bmin)}\t${f3(bmax)}\t'
            '${f3(sc)}\t${sr.toStringAsFixed(4)}\t${f3(cmin)}\t${f3(cmax)}\t${md.toStringAsFixed(4)}');
      }
    }
  }
  vfs.close();
}
