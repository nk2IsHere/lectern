@Tags(['gamedata'])
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

double median(List<double> v) => (v.toList()..sort())[v.length ~/ 2];

void main() {
  final dir = gameDir('s1');
  final reg = MetaTypeRegistry.s1;
  late GameVfs vfs;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });
  MetaFile load(String n) => MetaFile.parse(vfs.resolve(n)!.open(), reg);

  /// Per key time of animation [name]: (lowest, highest) joint y in agent space.
  /// [unscale] divides translations by boneScale (undoing S) to show the test sees S.
  List<(double, double)> heights(
    ({Map<String, Object?> json, Uint8List bin}) p,
    SkeletonInfo skl,
    String name, {
    bool unscale = false,
  }) {
    final accs = (p.json['accessors'] as List).cast<Map>();
    final views = (p.json['bufferViews'] as List).cast<Map>();
    Float32List data(int acc) {
      final v = views[accs[acc]['bufferView'] as int];
      final off = (v['byteOffset'] as int?) ?? 0;
      return Float32List.sublistView(
        p.bin,
        off,
        off + (v['byteLength'] as int),
      );
    }

    final a = (p.json['animations'] as List).cast<Map>().firstWhere(
      (a) => a['name'] == name,
    );
    final samplers = (a['samplers'] as List).cast<Map>();
    final scale = ((p.json['extras'] as Map)['boneScale'] as List).cast<num>();
    // node index == joint index (addSkeletonNodes adds joints first).
    final channels = <(int, String), (Float32List, Float32List)>{};
    for (final ch in (a['channels'] as List).cast<Map>()) {
      final s = samplers[ch['sampler'] as int];
      final t = ch['target'] as Map;
      channels[(t['node'] as int, t['path'] as String)] = (
        data(s['input'] as int),
        data(s['output'] as int),
      );
    }
    final times = {for (final c in channels.values) ...c.$1}.toList()..sort();
    List<double> at((Float32List, Float32List) c, double t, int n) {
      var k = 0;
      while (k + 1 < c.$1.length && c.$1[k + 1] <= t) {
        k++;
      }
      return [for (var i = 0; i < n; i++) c.$2[k * n + i].toDouble()];
    }

    return [
      for (final t in times)
        () {
          final globals = <Float64List>[];
          var lo = double.infinity, hi = -double.infinity;
          for (var j = 0; j < skl.joints.length; j++) {
            final joint = skl.joints[j];
            final tr = channels[(j, 'translation')];
            final rot = channels[(j, 'rotation')];
            var pos = tr == null ? joint.localPos : at(tr, t, 3);
            if (unscale && tr != null) {
              pos = [for (final c in pos) c / scale[j]];
            }
            final q = rot == null ? joint.localQuat : at(rot, t, 4);
            final local = mat4Compose(pos, q);
            final g = joint.parentIndex < 0
                ? local
                : mat4Mul(globals[joint.parentIndex], local);
            globals.add(g);
            lo = min(lo, g[13]);
            hi = max(hi, g[13]);
          }
          return (lo, hi);
        }(),
    ];
  }

  test(
    'Jesse clips: valid glTF, feet on the floor, plausible height (S applied)',
    () {
      final skl = SkeletonInfo.fromMeta(load('skM1_jesse.skl'));
      final names =
          [for (final c in vfs.allCopies()) c.first.name]
              .where(
                (n) =>
                    n.startsWith('skM1_jesse_') &&
                    n.endsWith('.anm') &&
                    !n.contains('_add'),
              )
              .toList()
            ..sort();
      var checked = 0;
      final lows = <double>[], spans = <double>[], unscaledSpans = <double>[];
      for (final n in names) {
        if (checked == 10) break;
        final stem = n.substring(0, n.length - 4);
        final c = convertAnimation(
          AnimationData.fromMeta(load(n)),
          skeleton: skl,
          name: stem,
        );
        final p = readGlb(c.glb);
        expect(validateGltf(p.json, p.bin), isEmpty, reason: n);
        final anims = (p.json['animations'] as List? ?? const []).cast<Map>();
        if (!anims.any((a) => a['name'] == stem)) continue;
        checked++;
        // Each clip counts once: long crouching or struggling clips mustn't dominate.
        final hs = heights(p, skl, stem);
        lows.add(median([for (final (lo, _) in hs) lo]));
        spans.add(median([for (final (lo, hi) in hs) hi - lo]));
        unscaledSpans.add(
          median([
            for (final (lo, hi) in heights(p, skl, stem, unscale: true))
              hi - lo,
          ]),
        );
      }
      expect(checked, 10);
      print(
        'clips ${lows.length}: median lowest y ${median(lows).toStringAsFixed(4)}, '
        'median span ${median(spans).toStringAsFixed(3)}, unscaled ${median(unscaledSpans).toStringAsFixed(2)}',
      );
      expect(median(lows), inInclusiveRange(-0.08, 0.08));
      expect(median(spans), inInclusiveRange(1.3, 2.0));
      expect(median(unscaledSpans), greaterThan(5), reason: 'test must see S');
    },
    skip: dir == null ? 'no s1 install' : false,
  );
}
