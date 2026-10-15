@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The converted Ep101 episode slice (dev data on the external drive).
final episodePath =
    Platform.environment['MCSM_EPISODE_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// A GLB's node names.
List<String> _glbNodes(String path) {
  final b = File(path).readAsBytesSync();
  final len = ByteData.sublistView(b).getUint32(12, Endian.little);
  final j = jsonDecode(utf8.decode(b.sublist(20, 20 + len))) as Map;
  return [for (final n in j['nodes'] as List) (n as Map)['name'] as String];
}

void main() {
  final skip = File('$episodePath/manifest.json').existsSync()
      ? false
      : 'no slice at $episodePath';

  // Dumps data/runs/20261015-013210/dumps/3 (the white books booth) and /4
  // (Jesse white): adv_townFair's Ep101 probe (PC_P_M101, T = 37,139).
  // Below y ≈ 0.2 west of x ≈ −30 the ground lies outside the probe hull,
  // whose sliver cells (probes 6040/6044/6050 collinear) give the walk
  // weights of 1e5.
  const booth = 'obj_boothTownFairBooks';
  final boothRoot = Vector3(-39.77081298828125, 0, 15.5);

  test('the booth\'s root samples sliver cell 21332 with the exe\'s float32 '
      'weights: unbounded, as GameApp.exe', () {
    final ps = ProbeSet.load(episodePath, 'adv_townFair.probe')!;
    final s = ps.sample(boothRoot);
    expect(s.cell, 21332);
    // A float32 replica of 0x6cc200 (scratch le/pr.py) gives exactly these.
    expect(s.weights, [292628.03125, -731573.5, 438945.40625, 1.0625]);
    expect(s.sh[0].x, greaterThan(1e4));
  }, skip: skip);

  test('the booth is lightmapped: it samples, but its BufferLights get no '
      'LightEnv, so its SH stays sane', () {
    final slice = SliceIndex(episodePath);
    const scene = 'adv_townFair.scene';
    final frame = LookFrame(
      slice,
      (n, k) => slice.agentValueOf(slice.agent(n, scene: scene)!, k),
      probes: ProbeSet.load(episodePath, 'adv_townFair.probe'),
      sceneName: scene,
    );
    expect(frame.scene.lightEnvEnabled, isTrue);
    expect(frame.agent(booth).lightEnv, isTrue);
    final o = LookObject(booth, 'b0a23079ec5911ad', lightmapped: true)
      ..center = boothRoot.clone()
      ..radius = 2;
    final l = frame.solve(o, lightEnvPoint: boothRoot);
    expect(o.probeCell, 21332); // sampled all the same (0x6a8570)
    for (final c in l.sh) {
      expect(c.length, lessThan(1), reason: '$c');
    }
  }, skip: skip);

  test('Jesse\'s head (rest height 1.542 over the dump positions) lands in '
      'one sane cell from ordinary earlier cells; from the hull\'s sliver '
      'region the walk stops short, as the exe\'s does', () {
    final ps = ProbeSet.load(episodePath, 'adv_townFair.probe')!;
    for (final (at, cell) in [
      (Vector3(-33.59, 1.542, -9.25), 18560),
      (Vector3(-39.77081298828125, 1.542, 15.5), 19681),
    ]) {
      // From the start, a spread of cells and 20747 (where dump 4's
      // ground-level replay ended).
      for (final start in [0, 20747, 5000, 12345, 30000, 37000]) {
        final s = ps.sample(at, start: start);
        expect(s.cell, cell, reason: '$at from $start');
        for (final c in s.sh) {
          expect(c.length, lessThan(1), reason: '$at from $start: $c');
        }
      }
    }
    // From 36677 (where dump 4's ground-level frame ended) the walk steps
    // into sliver 21273 and stops on the step back: history-dependent in
    // the exe too (the cell cache, 0x6cce1e).
    final s = ps.sample(Vector3(-33.59, 1.542, -9.25), start: 36677);
    expect(s.cell, 21273);
    expect(s.weights[0], lessThan(-20));
  }, skip: skip);

  test('the Jesse rigs\' head joint is the Symbol-named node the LightEnv '
      'lookup finds', () {
    for (final rig in ['skM1_jesse', 'skM1_jesseMale']) {
      final names = _glbNodes('$episodePath/rigs/$rig.glb');
      final hits = [
        for (final n in names)
          if (isLightEnvNode(n, 'head')) n,
      ];
      expect(hits, ['65d5ebe568bb61ab'], reason: rig);
    }
  }, skip: skip);
}
